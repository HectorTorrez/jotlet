import Foundation
import Testing

@testable import Jotlet

struct CLIProviderTests {
    @Test
    func buildsSafeClaudeInvocation() {
        let invocation = CLIProvider.buildInvocation(
            provider: .claude,
            executablePath: "/usr/local/bin/claude",
            instruction: "Summarize",
            noteMarkdown: "Hello world",
            model: "sonnet"
        )

        #expect(invocation.executablePath == "/usr/local/bin/claude")
        #expect(invocation.arguments.contains("-p"))
        #expect(invocation.arguments.contains("--no-session-persistence"))
        #expect(invocation.arguments.contains("--tools"))
        #expect(invocation.arguments.contains("--model"))
        #expect(invocation.arguments.contains("sonnet"))
        #expect(invocation.stdin.contains("Summarize"))
        #expect(invocation.stdin.contains("Hello world"))
        #expect(invocation.outputFileURL == nil)
    }

    @Test
    func buildsSafeCodexInvocationWithOutputFile() {
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("codex-test-output.md")
        let invocation = CLIProvider.buildInvocation(
            provider: .codex,
            executablePath: "/opt/homebrew/bin/codex",
            instruction: "Organize meeting",
            noteMarkdown: "Speaker 1: Ship on Friday",
            model: "gpt-5.4",
            tempOutputURL: outputURL
        )

        #expect(invocation.arguments.first == "exec")
        #expect(invocation.arguments.contains("--sandbox"))
        #expect(invocation.arguments.contains("read-only"))
        #expect(invocation.arguments.contains("--skip-git-repo-check"))
        #expect(invocation.arguments.contains("--ephemeral"))
        #expect(invocation.arguments.contains("-o"))
        #expect(invocation.arguments.contains(outputURL.path))
        #expect(invocation.arguments.contains("-m"))
        #expect(invocation.arguments.contains("gpt-5.4"))
        #expect(invocation.arguments.last == "-")
        #expect(invocation.outputFileURL == outputURL)
        #expect(invocation.stdin.contains("Speaker 1: Ship on Friday"))
    }

    @Test
    func stripsOuterMarkdownCodeFencesOnlyWhenWrappingWholeResponse() {
        let fenced = """
        ```markdown
        # Meeting Notes
        - [ ] Ship v1
        ```
        """
        #expect(CLIProvider.cleanMarkdownOutput(fenced) == "# Meeting Notes\n- [ ] Ship v1")

        let plain = "# Meeting Notes\n\n```swift\nlet x = 1\n```"
        #expect(CLIProvider.cleanMarkdownOutput(plain) == plain)
    }

    @Test
    func translatesAuthErrorsIntoFriendlyGuidance() {
        let error = CLIProcessError.nonZeroExit(code: 1, stderr: "Error: Not logged in. Please authenticate.")
        let message = CLIProvider.friendlyErrorMessage(for: error, provider: .claude)

        #expect(message.contains("Claude Code"))
        #expect(message.contains("Settings"))
    }

    @Test
    func parsesClaudeAndCodexAuthStatus() {
        let claudeJSON = """
        {"loggedIn":true,"email":"user@example.com","planTier":"pro"}
        """
        let claudeParsed = CLIProvider.parseAuthStatus(
            provider: .claude,
            stdout: claudeJSON,
            stderr: "",
            exitCode: 0
        )
        #expect(claudeParsed.signedIn)
        #expect(claudeParsed.account?.plan == "Pro")
        #expect(claudeParsed.account?.email == "user@example.com")

        let codexParsed = CLIProvider.parseAuthStatus(
            provider: .codex,
            stdout: "Logged in using ChatGPT",
            stderr: "",
            exitCode: 0
        )
        #expect(codexParsed.signedIn)
        #expect(codexParsed.account?.plan == "ChatGPT")

        let codexLoggedOut = CLIProvider.parseAuthStatus(
            provider: .codex,
            stdout: "Not logged in",
            stderr: "",
            exitCode: 1
        )
        #expect(!codexLoggedOut.signedIn)
    }

    @Test
    func validatesModelAndExecutablePathsAgainstInjection() {
        #expect(CLIProvider.sanitizedModel("claude-sonnet-4-5") == "claude-sonnet-4-5")
        #expect(CLIProvider.sanitizedModel("--malicious-flag") == "")
        #expect(CLIProvider.sanitizedModel("model\n--evil") == "")

        #expect(CLIProvider.isSafeExecutablePath("/usr/local/bin/claude"))
        #expect(!CLIProvider.isSafeExecutablePath("relative/path"))
        #expect(!CLIProvider.isSafeExecutablePath("/tmp/bad\npath"))

        let geminiInvocation = CLIProvider.buildInvocation(
            provider: .gemini,
            executablePath: "/opt/homebrew/bin/gemini",
            instruction: "Summarize",
            noteMarkdown: "Hello"
        )
        #expect(geminiInvocation.arguments.contains("--sandbox"))
    }
}

struct CLIProcessRunnerTests {
    @Test
    func pipesLargeStdinAndCapturesStdout() async throws {
        let runner = CLIProcessRunner()
        let largeInput = String(repeating: "Speaker 1: Let's review the roadmap.\n", count: 2_000)
        let invocation = CLIInvocation(
            executablePath: "/bin/cat",
            arguments: [],
            stdin: largeInput
        )

        let result = try await runner.run(invocation, timeout: .seconds(10))
        #expect(result.exitCode == 0)
        #expect(result.stdout == largeInput)
        #expect(result.preferredOutput == largeInput)
    }

    @Test
    func prefersDedicatedOutputFileWhenPresent() async throws {
        let runner = CLIProcessRunner()
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("jotlet-runner-test-\(UUID().uuidString).md")
        let invocation = CLIInvocation(
            executablePath: "/bin/sh",
            arguments: ["-c", "echo 'noisy stdout'; printf '# Clean Output' > \"$1\"", "_", outputURL.path],
            outputFileURL: outputURL
        )

        let result = try await runner.run(invocation, timeout: .seconds(10))
        #expect(result.preferredOutput == "# Clean Output")
        #expect(!FileManager.default.fileExists(atPath: outputURL.path))
    }

    @Test
    func throwsNonZeroExitWithStderr() async {
        let runner = CLIProcessRunner()
        let invocation = CLIInvocation(
            executablePath: "/bin/sh",
            arguments: ["-c", "echo 'boom failure' >&2; exit 2"]
        )

        await #expect(throws: CLIProcessError.nonZeroExit(code: 2, stderr: "boom failure")) {
            _ = try await runner.run(invocation, timeout: .seconds(10))
        }
    }

    @Test
    func respectsTimeout() async {
        let runner = CLIProcessRunner()
        let invocation = CLIInvocation(
            executablePath: "/bin/sleep",
            arguments: ["5"]
        )

        await #expect(throws: CLIProcessError.timedOut) {
            _ = try await runner.run(invocation, timeout: .milliseconds(150))
        }
    }
}

@MainActor
struct AIServiceTests {
    private struct MockRunner: CLIProcessRunning {
        let handler: @Sendable (CLIInvocation) async throws -> CLIProcessResult

        func run(_ invocation: CLIInvocation, timeout: Duration) async throws -> CLIProcessResult {
            try await handler(invocation)
        }
    }

    private func makeDefaults() -> UserDefaults {
        let suite = "com.hectortorrez.jotlet.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test
    func runsPresetAndPublishesCleanedResult() async throws {
        let defaults = makeDefaults()
        let runner = MockRunner { invocation in
            #expect(invocation.executablePath == "/fake/claude")
            return CLIProcessResult(
                stdout: "```markdown\n# Standup\n- [ ] Deploy fix\n```",
                stderr: "",
                exitCode: 0,
                outputFileText: nil
            )
        }
        let service = AIService(runner: runner, defaults: defaults)
        service.setDetectedStatuses([
            .claude: .available(path: "/fake/claude"),
            .codex: .notInstalled,
            .gemini: .notInstalled
        ])

        service.run(preset: .organizeMeeting, noteMarkdown: "raw transcript", isSelection: false)

        for _ in 0..<50 {
            if case .result = service.state { break }
            try await Task.sleep(for: .milliseconds(10))
        }

        guard case .result(let result) = service.state else {
            Issue.record("Expected .result state, got \(service.state)")
            return
        }
        #expect(result.markdown == "# Standup\n- [ ] Deploy fix")
        #expect(result.provider == .claude)
        #expect(result.defaultApplyMode == .newNote)
    }

    @Test
    func fallsBackToFirstAvailableProviderWhenPreferredIsUnavailable() {
        let defaults = makeDefaults()
        defaults.set(AIProviderKind.gemini.rawValue, forKey: AISettings.selectedProviderKey)

        let service = AIService(
            runner: MockRunner { _ in
                CLIProcessResult(stdout: "ok", stderr: "", exitCode: 0, outputFileText: nil)
            },
            defaults: defaults
        )
        service.setDetectedStatuses([
            .claude: .notInstalled,
            .codex: .available(path: "/fake/codex"),
            .gemini: .notInstalled
        ])

        #expect(service.activeProvider == .codex)
    }

    @Test
    func disablingAnAgentExcludesItFromAvailableProviders() {
        let defaults = makeDefaults()
        let service = AIService(
            runner: MockRunner { _ in
                CLIProcessResult(stdout: "ok", stderr: "", exitCode: 0, outputFileText: nil)
            },
            defaults: defaults
        )
        service.setDetectedStatuses([
            .claude: .ready(path: "/fake/claude", account: AIAccountInfo(plan: "Pro", email: nil)),
            .codex: .ready(path: "/fake/codex", account: AIAccountInfo(plan: "ChatGPT", email: nil)),
            .gemini: .notInstalled
        ])

        #expect(service.availableProviders == [.claude, .codex])
        service.setProviderEnabled(false, for: .claude)

        #expect(service.statuses[.claude] == .disabled(path: "/fake/claude"))
        #expect(service.availableProviders == [.codex])
        #expect(service.activeProvider == .codex)
    }

    @Test
    func createsPopulatedNoteInNotesStore() {
        let store = NotesStore()
        store.updateSelectedContent("Original transcript", richTextData: nil)

        let newID = store.createNote(content: "# Summary\n- Done", richTextData: nil)
        #expect(store.notes.count == 2)
        #expect(store.selectedID == newID)
        #expect(store.selectedNote.content == "# Summary\n- Done")
    }
}
