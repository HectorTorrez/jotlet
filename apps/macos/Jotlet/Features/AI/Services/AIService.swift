import AppKit
import Foundation
import Observation

struct AIResult: Equatable, Sendable {
    let markdown: String
    let label: String
    let provider: AIProviderKind
    let defaultApplyMode: AIApplyMode
    let isSelection: Bool
}

@MainActor
@Observable
final class AIService {
    enum State: Equatable {
        case idle
        case running(label: String, provider: AIProviderKind, startedAt: Date)
        case result(AIResult)
        case error(String)
    }

    private struct LastRequest {
        let instruction: String
        let label: String
        let noteMarkdown: String
        let defaultApplyMode: AIApplyMode
        let isSelection: Bool
        let allowEmptyNote: Bool
    }

    private(set) var statuses: [AIProviderKind: AIProviderStatus] = Dictionary(
        uniqueKeysWithValues: AIProviderKind.allCases.map { ($0, .checking) }
    )
    private(set) var isDetecting = false
    private(set) var busyAuthProvider: AIProviderKind?
    private(set) var state: State = .idle
    private(set) var streamingOutput = ""

    @ObservationIgnored private let runner: any CLIProcessRunning
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var searchPaths: [String] = []
    @ObservationIgnored private var activeTask: Task<Void, Never>?
    @ObservationIgnored private var lastRequest: LastRequest?
    @ObservationIgnored private var awaitingSignInRefresh = false
    @ObservationIgnored nonisolated(unsafe) private var activeObserver: NSObjectProtocol?

    init(
        runner: any CLIProcessRunning = CLIProcessRunner(),
        defaults: UserDefaults = .standard
    ) {
        self.runner = runner
        self.defaults = defaults

        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.awaitingSignInRefresh else { return }
                self.awaitingSignInRefresh = false
                Task { await self.detectProviders() }
            }
        }
    }

    deinit {
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
        }
    }

    var availableProviders: [AIProviderKind] {
        AIProviderKind.allCases.filter { statuses[$0]?.isAvailable == true }
    }

    var signedOutProviders: [AIProviderKind] {
        AIProviderKind.allCases.filter {
            if case .signedOut = statuses[$0] { return true }
            return false
        }
    }

    var activeProvider: AIProviderKind? {
        if let preferred = AISettings.selectedProvider(defaults: defaults),
           statuses[preferred]?.isAvailable == true {
            return preferred
        }
        return availableProviders.first
    }

    var isRunning: Bool {
        if case .running = state { return true }
        return false
    }

    var canRetry: Bool {
        lastRequest != nil
    }

    func isProviderEnabled(_ provider: AIProviderKind) -> Bool {
        AISettings.isEnabled(for: provider, defaults: defaults)
    }

    func setProviderEnabled(_ enabled: Bool, for provider: AIProviderKind) {
        AISettings.setEnabled(enabled, for: provider, defaults: defaults)
        if !enabled, let path = statuses[provider]?.resolvedPath {
            statuses[provider] = .disabled(path: path)
        } else {
            Task { await detectProviders() }
        }
    }

    func signIn(provider: AIProviderKind) {
        awaitingSignInRefresh = true
        CLIProvider.launchSignInInTerminal(
            provider: provider,
            executablePath: statuses[provider]?.resolvedPath
        )
    }

    func signOut(provider: AIProviderKind) async {
        guard let path = statuses[provider]?.resolvedPath else { return }
        let env = searchPaths.isEmpty
            ? ProcessInfo.processInfo.environment
            : ShellPathResolver.mergedEnvironment(searchPaths: searchPaths)
        guard let invocation = CLIProvider.logoutInvocation(
            provider: provider,
            executablePath: path,
            environment: env
        ) else { return }

        busyAuthProvider = provider
        _ = try? await runner.run(invocation, timeout: .seconds(15))
        busyAuthProvider = nil
        await detectProviders()
    }

    func detectProviders() async {
        guard !isDetecting else { return }
        isDetecting = true

        let customPaths = Dictionary(
            uniqueKeysWithValues: AIProviderKind.allCases.map {
                ($0, AISettings.customPath(for: $0, defaults: defaults))
            }
        )
        let enabledFlags = Dictionary(
            uniqueKeysWithValues: AIProviderKind.allCases.map {
                ($0, AISettings.isEnabled(for: $0, defaults: defaults))
            }
        )
        let runner = self.runner

        let (resolvedPaths, detected) = await Task.detached(priority: .userInitiated) {
            let paths = ShellPathResolver.resolveSearchPaths()
            let env = ShellPathResolver.mergedEnvironment(searchPaths: paths)
            var result: [AIProviderKind: AIProviderStatus] = [:]

            for provider in AIProviderKind.allCases {
                guard let path = ShellPathResolver.findExecutable(
                    named: provider.binaryName,
                    customPath: customPaths[provider] ?? "",
                    searchPaths: paths
                ) else {
                    result[provider] = .notInstalled
                    continue
                }

                if enabledFlags[provider] == false {
                    result[provider] = .disabled(path: path)
                    continue
                }

                if let authInvocation = CLIProvider.authStatusInvocation(
                    provider: provider,
                    executablePath: path,
                    environment: env
                ) {
                    do {
                        let output = try await runner.run(authInvocation, timeout: .seconds(5))
                        let parsed = CLIProvider.parseAuthStatus(
                            provider: provider,
                            stdout: output.stdout,
                            stderr: output.stderr,
                            exitCode: output.exitCode
                        )
                        result[provider] = parsed.signedIn
                            ? .ready(path: path, account: parsed.account)
                            : .signedOut(path: path)
                    } catch CLIProcessError.nonZeroExit(let code, let stderr) {
                        let parsed = CLIProvider.parseAuthStatus(
                            provider: provider,
                            stdout: "",
                            stderr: stderr,
                            exitCode: code
                        )
                        result[provider] = parsed.signedIn
                            ? .ready(path: path, account: parsed.account)
                            : .signedOut(path: path)
                    } catch {
                        // Timed out or transient error: keep usable rather than falsely blocking.
                        result[provider] = .ready(path: path, account: nil)
                    }
                } else {
                    let parsed = CLIProvider.parseAuthStatus(
                        provider: provider,
                        stdout: "",
                        stderr: "",
                        exitCode: 0
                    )
                    result[provider] = parsed.signedIn
                        ? .ready(path: path, account: parsed.account)
                        : .signedOut(path: path)
                }
            }

            return (paths, result)
        }.value

        searchPaths = resolvedPaths
        statuses = detected
        isDetecting = false
    }

    /// Injects pre-resolved statuses (used by tests and previews).
    func setDetectedStatuses(
        _ statuses: [AIProviderKind: AIProviderStatus],
        searchPaths: [String] = []
    ) {
        self.statuses = statuses
        self.searchPaths = searchPaths
    }

    func run(preset: AIPreset, noteMarkdown: String, isSelection: Bool) {
        run(
            instruction: preset.instruction,
            label: preset.title,
            noteMarkdown: noteMarkdown,
            defaultApplyMode: isSelection ? .replace : preset.defaultApplyMode,
            isSelection: isSelection
        )
    }

    func runCustom(prompt: String, noteMarkdown: String, isSelection: Bool) {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let isEmptyNote = noteMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        run(
            instruction: trimmed,
            label: trimmed,
            noteMarkdown: noteMarkdown,
            defaultApplyMode: (isSelection || isEmptyNote) ? .replace : .newNote,
            isSelection: isSelection,
            allowEmptyNote: true
        )
    }

    func retryLastRequest() {
        guard let lastRequest else { return }
        run(
            instruction: lastRequest.instruction,
            label: lastRequest.label,
            noteMarkdown: lastRequest.noteMarkdown,
            defaultApplyMode: lastRequest.defaultApplyMode,
            isSelection: lastRequest.isSelection,
            allowEmptyNote: lastRequest.allowEmptyNote
        )
    }

    func cancel() {
        activeTask?.cancel()
        activeTask = nil
        streamingOutput = ""
        if case .running = state {
            state = .idle
        }
    }

    func reset() {
        activeTask?.cancel()
        activeTask = nil
        streamingOutput = ""
        state = .idle
    }

    private func run(
        instruction: String,
        label: String,
        noteMarkdown: String,
        defaultApplyMode: AIApplyMode,
        isSelection: Bool,
        allowEmptyNote: Bool = false
    ) {
        lastRequest = LastRequest(
            instruction: instruction,
            label: label,
            noteMarkdown: noteMarkdown,
            defaultApplyMode: defaultApplyMode,
            isSelection: isSelection,
            allowEmptyNote: allowEmptyNote
        )

        guard let provider = activeProvider,
              let executablePath = statuses[provider]?.resolvedPath else {
            if let signedOut = signedOutProviders.first {
                state = .error(
                    String(localized: "\(signedOut.displayName) is installed but not signed in. Open Settings → AI to sign in.")
                )
            } else {
                state = .error(
                    String(localized: "No active AI agent. Enable or sign in to Claude Code, Codex, or Gemini CLI in Settings → AI.")
                )
            }
            return
        }

        let trimmedInput = noteMarkdown.trimmingCharacters(in: .whitespacesAndNewlines)
        guard allowEmptyNote || !trimmedInput.isEmpty else {
            state = .error(String(localized: "Add some text to your note first."))
            return
        }

        activeTask?.cancel()
        streamingOutput = ""
        state = .running(label: label, provider: provider, startedAt: Date())

        let model = AISettings.model(for: provider, defaults: defaults)
        let environment = searchPaths.isEmpty
            ? ProcessInfo.processInfo.environment
            : ShellPathResolver.mergedEnvironment(searchPaths: searchPaths)
        let invocation = CLIProvider.buildInvocation(
            provider: provider,
            executablePath: executablePath,
            instruction: instruction,
            noteMarkdown: trimmedInput,
            model: model,
            environment: environment
        )
        let runner = self.runner

        activeTask = Task { [weak self] in
            do {
                let output = try await runner.run(
                    invocation,
                    timeout: .seconds(180),
                    onStdoutChunk: { [weak self] chunk in
                        Task { @MainActor [weak self] in
                            guard let self, self.isRunning else { return }
                            self.streamingOutput += chunk
                        }
                    }
                )
                guard !Task.isCancelled else { return }

                let cleaned = CLIProvider.cleanMarkdownOutput(output.preferredOutput)
                self?.streamingOutput = ""
                guard !cleaned.isEmpty else {
                    self?.state = .error(
                        CLIProcessError.emptyOutput.errorDescription
                            ?? String(localized: "Empty AI response.")
                    )
                    return
                }

                self?.state = .result(
                    AIResult(
                        markdown: cleaned,
                        label: label,
                        provider: provider,
                        defaultApplyMode: defaultApplyMode,
                        isSelection: isSelection
                    )
                )
            } catch is CancellationError {
                self?.streamingOutput = ""
                self?.state = .idle
            } catch CLIProcessError.cancelled {
                self?.streamingOutput = ""
                self?.state = .idle
            } catch {
                guard !Task.isCancelled else { return }
                self?.streamingOutput = ""
                self?.state = .error(CLIProvider.friendlyErrorMessage(for: error, provider: provider))
            }
        }
    }
}
