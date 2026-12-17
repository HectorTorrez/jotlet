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
        case running(label: String, provider: AIProviderKind)
        case result(AIResult)
        case error(String)
    }

    private(set) var statuses: [AIProviderKind: AIProviderStatus] = Dictionary(
        uniqueKeysWithValues: AIProviderKind.allCases.map { ($0, .checking) }
    )
    private(set) var isDetecting = false
    private(set) var state: State = .idle

    @ObservationIgnored private let runner: any CLIProcessRunning
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var searchPaths: [String] = []
    @ObservationIgnored private var activeTask: Task<Void, Never>?

    init(
        runner: any CLIProcessRunning = CLIProcessRunner(),
        defaults: UserDefaults = .standard
    ) {
        self.runner = runner
        self.defaults = defaults
    }

    var availableProviders: [AIProviderKind] {
        AIProviderKind.allCases.filter { statuses[$0]?.isAvailable == true }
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

    func detectProviders() async {
        guard !isDetecting else { return }
        isDetecting = true

        let customPaths = Dictionary(
            uniqueKeysWithValues: AIProviderKind.allCases.map {
                ($0, AISettings.customPath(for: $0, defaults: defaults))
            }
        )

        let (resolvedPaths, detected) = await Task.detached(priority: .userInitiated) {
            let paths = ShellPathResolver.resolveSearchPaths()
            var result: [AIProviderKind: AIProviderStatus] = [:]
            for provider in AIProviderKind.allCases {
                if let path = ShellPathResolver.findExecutable(
                    named: provider.binaryName,
                    customPath: customPaths[provider] ?? "",
                    searchPaths: paths
                ) {
                    result[provider] = .available(path: path)
                } else {
                    result[provider] = .notInstalled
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
        run(
            instruction: trimmed,
            label: trimmed,
            noteMarkdown: noteMarkdown,
            defaultApplyMode: isSelection ? .replace : .newNote,
            isSelection: isSelection
        )
    }

    func cancel() {
        activeTask?.cancel()
        activeTask = nil
        if case .running = state {
            state = .idle
        }
    }

    func reset() {
        activeTask?.cancel()
        activeTask = nil
        state = .idle
    }

    private func run(
        instruction: String,
        label: String,
        noteMarkdown: String,
        defaultApplyMode: AIApplyMode,
        isSelection: Bool
    ) {
        guard let provider = activeProvider,
              let executablePath = statuses[provider]?.resolvedPath else {
            state = .error(
                String(localized: "No AI CLI found. Install Claude Code, Codex, or Gemini CLI and configure it in Settings → AI.")
            )
            return
        }

        let trimmedInput = noteMarkdown.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedInput.isEmpty else {
            state = .error(String(localized: "Add some text to your note first."))
            return
        }

        activeTask?.cancel()
        state = .running(label: label, provider: provider)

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
                let output = try await runner.run(invocation, timeout: .seconds(180))
                guard !Task.isCancelled else { return }

                let cleaned = CLIProvider.cleanMarkdownOutput(output.preferredOutput)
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
                self?.state = .idle
            } catch CLIProcessError.cancelled {
                self?.state = .idle
            } catch {
                guard !Task.isCancelled else { return }
                self?.state = .error(CLIProvider.friendlyErrorMessage(for: error, provider: provider))
            }
        }
    }
}
