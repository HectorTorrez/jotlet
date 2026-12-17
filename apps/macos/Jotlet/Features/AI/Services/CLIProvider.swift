import Foundation

/// Builds safe, non-interactive CLI invocations for each supported local subscription CLI
/// and normalizes their Markdown output and error messages.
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
        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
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
            let outputURL = tempOutputURL ?? FileManager.default.temporaryDirectory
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
            var args = ["-p", ""]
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
                        localized: "\(provider.displayName) isn’t signed in. Run `\(provider.signInCommand)` in Terminal to connect your subscription."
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
