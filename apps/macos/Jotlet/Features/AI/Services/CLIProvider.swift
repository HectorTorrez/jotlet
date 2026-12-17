import AppKit
import Foundation

/// Builds safe, non-interactive CLI invocations for each supported local subscription CLI,
/// probes live authentication state, and normalizes Markdown output and error messages.
enum CLIProvider {
    static let systemPrompt = """
    You are a concise writing and note-organization assistant inside Jotlet, a macOS notes app.
    Always reply in the same language as the user's note (unless the user explicitly asks to translate).
    Output clean GitHub-flavored Markdown only (# headings, ## subheadings, - bullet lists, - [ ] task lists, **bold**, *italic*, `code`).
    Do not include conversational preamble, sign-offs, or outer ```markdown code fences.
    Never invent facts, names, dates, or decisions that are not present in the note.
    """

    static func isolatedWorkingDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("jotlet-ai-sandbox", isDirectory: true)
    }

    static func sanitizedModel(_ model: String) -> String {
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 128 else { return "" }
        guard let first = trimmed.first, first.isASCII, (first.isLetter || first.isNumber) else {
            return ""
        }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._:/-")
        guard trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            return ""
        }
        return trimmed
    }

    static func isSafeExecutablePath(_ path: String) -> Bool {
        guard !path.isEmpty, path.hasPrefix("/") else { return false }
        return !path.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }

    static func buildInvocation(
        provider: AIProviderKind,
        executablePath: String,
        instruction: String,
        noteMarkdown: String,
        model: String = "",
        environment: [String: String] = ProcessInfo.processInfo.environment,
        workingDirectory: URL = isolatedWorkingDirectory(),
        tempOutputURL: URL? = nil
    ) -> CLIInvocation {
        let trimmedModel = sanitizedModel(model)
        let userPayload = composeUserPayload(instruction: instruction, noteMarkdown: noteMarkdown)

        switch provider {
        case .claude:
            var args = [
                "-p",
                "--tools", "",
                "--no-session-persistence",
                "--output-format", "text",
                "--system-prompt", systemPrompt
            ]
            if !trimmedModel.isEmpty {
                args.append(contentsOf: ["--model", trimmedModel])
            }
            return CLIInvocation(
                executablePath: executablePath,
                arguments: args,
                stdin: userPayload,
                workingDirectory: workingDirectory,
                environment: environment
            )

        case .codex:
            let outputURL = tempOutputURL ?? workingDirectory
                .appendingPathComponent("jotlet-codex-\(UUID().uuidString).md")
            var args = [
                "exec",
                "--sandbox", "read-only",
                "--skip-git-repo-check",
                "--ephemeral",
                "-o", outputURL.path
            ]
            if !trimmedModel.isEmpty {
                args.append(contentsOf: ["-m", trimmedModel])
            }
            args.append("-")

            let fullPrompt = "\(systemPrompt)\n\n\(userPayload)"
            return CLIInvocation(
                executablePath: executablePath,
                arguments: args,
                stdin: fullPrompt,
                workingDirectory: workingDirectory,
                environment: environment,
                outputFileURL: outputURL
            )

        case .gemini:
            var args = ["-p", "", "--sandbox"]
            if !trimmedModel.isEmpty {
                args.append(contentsOf: ["-m", trimmedModel])
            }
            let fullPrompt = "\(systemPrompt)\n\n\(userPayload)"
            return CLIInvocation(
                executablePath: executablePath,
                arguments: args,
                stdin: fullPrompt,
                workingDirectory: workingDirectory,
                environment: environment
            )
        }
    }

    // MARK: - Auth Status, Login & Logout

    static func authStatusInvocation(
        provider: AIProviderKind,
        executablePath: String,
        environment: [String: String]
    ) -> CLIInvocation? {
        switch provider {
        case .claude:
            CLIInvocation(
                executablePath: executablePath,
                arguments: ["auth", "status"],
                workingDirectory: isolatedWorkingDirectory(),
                environment: environment
            )
        case .codex:
            CLIInvocation(
                executablePath: executablePath,
                arguments: ["login", "status"],
                workingDirectory: isolatedWorkingDirectory(),
                environment: environment
            )
        case .gemini:
            nil
        }
    }

    static func logoutInvocation(
        provider: AIProviderKind,
        executablePath: String,
        environment: [String: String]
    ) -> CLIInvocation? {
        switch provider {
        case .claude:
            CLIInvocation(
                executablePath: executablePath,
                arguments: ["auth", "logout"],
                workingDirectory: isolatedWorkingDirectory(),
                environment: environment
            )
        case .codex:
            CLIInvocation(
                executablePath: executablePath,
                arguments: ["logout"],
                workingDirectory: isolatedWorkingDirectory(),
                environment: environment
            )
        case .gemini:
            nil
        }
    }

    /// Parses the output of `claude auth status` or `codex login status`.
    /// Returns `(signedIn, accountInfo)`.
    static func parseAuthStatus(
        provider: AIProviderKind,
        stdout: String,
        stderr: String,
        exitCode: Int32
    ) -> (signedIn: Bool, account: AIAccountInfo?) {
        let combined = [stdout, stderr]
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        switch provider {
        case .claude:
            if let data = stdout.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let loggedIn = json["loggedIn"] as? Bool {
                guard loggedIn else { return (false, nil) }
                let rawPlan = (json["planTier"] as? String) ?? (json["subscriptionType"] as? String)
                let plan = rawPlan.map { $0.prefix(1).uppercased() + $0.dropFirst() }
                let email = json["email"] as? String
                return (true, AIAccountInfo(plan: plan, email: email))
            }
            return (exitCode == 0 && !combined.lowercased().contains("not logged in"), nil)

        case .codex:
            let lower = combined.lowercased()
            if lower.contains("not logged in") || lower.contains("logged out") || exitCode != 0 {
                return (false, nil)
            }
            let plan = lower.contains("chatgpt") ? "ChatGPT" : (lower.contains("api") ? "API Key" : nil)
            return (true, AIAccountInfo(plan: plan, email: nil))

        case .gemini:
            return (hasLocalGeminiCredentials(), AIAccountInfo(plan: "Google", email: nil))
        }
    }

    static func hasLocalGeminiCredentials(
        home: String = NSHomeDirectory(),
        fileManager: FileManager = .default
    ) -> Bool {
        let candidates = [
            "\(home)/.gemini/oauth_creds.json",
            "\(home)/.gemini/google_accounts.json"
        ]
        return candidates.contains { fileManager.fileExists(atPath: $0) }
    }

    /// Launches the provider's official interactive sign-in flow in Terminal.
    @MainActor
    @discardableResult
    static func launchSignInInTerminal(provider: AIProviderKind, executablePath: String?) -> Bool {
        let command: String
        if let executablePath, isSafeExecutablePath(executablePath) {
            let escaped = executablePath.replacingOccurrences(of: "'", with: "'\\''")
            switch provider {
            case .claude: command = "'\(escaped)' auth login"
            case .codex: command = "'\(escaped)' login"
            case .gemini: command = "'\(escaped)'"
            }
        } else {
            command = provider.signInCommand
        }

        let appleScriptCommand = command
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
        let source = """
        tell application "Terminal"
            activate
            do script "\(appleScriptCommand)"
        end tell
        """
        if let script = NSAppleScript(source: source) {
            var errorInfo: NSDictionary?
            script.executeAndReturnError(&errorInfo)
            if errorInfo == nil {
                return true
            }
        }

        // Fallback: open Terminal without silently clobbering the user's clipboard.
        if let terminalURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") {
            NSWorkspace.shared.openApplication(at: terminalURL, configuration: .init())
        }
        return false
    }

    static func composeUserPayload(instruction: String, noteMarkdown: String) -> String {
        """
        Task:
        \(instruction.trimmingCharacters(in: .whitespacesAndNewlines))

        Note content:
        <note>
        \(noteMarkdown)
        </note>
        """
    }

    /// Strips accidental outer ```markdown ... ``` fences and trims surrounding whitespace.
    static func cleanMarkdownOutput(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("```") else { return text }

        var lines = text.components(separatedBy: "\n")
        guard lines.count >= 2,
              lines.last?.trimmingCharacters(in: .whitespaces) == "```" else {
            return text
        }
        lines.removeFirst()
        lines.removeLast()
        text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return text
    }

    static func friendlyErrorMessage(for error: Error, provider: AIProviderKind) -> String {
        if let cliError = error as? CLIProcessError {
            switch cliError {
            case .nonZeroExit(_, let stderr):
                let lower = stderr.lowercased()
                let authSignals = [
                    "not logged in", "login", "authenticate", "authentication",
                    "unauthorized", "invalid api key", "sign in", "credentials"
                ]
                if authSignals.contains(where: { lower.contains($0) }) {
                    return String(
                        localized: "\(provider.displayName) isn’t signed in. Open Settings → AI to sign in with your subscription."
                    )
                }
                let firstLines = stderr
                    .split(separator: "\n", omittingEmptySubsequences: true)
                    .prefix(3)
                    .joined(separator: "\n")
                return firstLines.isEmpty
                    ? (cliError.errorDescription ?? String(localized: "AI request failed."))
                    : firstLines
            default:
                return cliError.errorDescription ?? String(localized: "AI request failed.")
            }
        }
        return error.localizedDescription
    }
}
