import Foundation

/// Local CLI tools backed by the user's existing AI subscriptions (no API keys).
enum AIProviderKind: String, CaseIterable, Identifiable, Sendable, Codable {
    case claude
    case codex
    case gemini

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .gemini: "Gemini CLI"
        }
    }

    var shortName: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        case .gemini: "Gemini"
        }
    }

    var binaryName: String {
        switch self {
        case .claude: "claude"
        case .codex: "codex"
        case .gemini: "gemini"
        }
    }

    var subscriptionHint: String {
        switch self {
        case .claude: String(localized: "Uses your Claude Pro / Max subscription")
        case .codex: String(localized: "Uses your ChatGPT Plus / Pro subscription")
        case .gemini: String(localized: "Uses your Google / Gemini account")
        }
    }

    var signInCommand: String {
        switch self {
        case .claude: "claude"
        case .codex: "codex login"
        case .gemini: "gemini"
        }
    }

    var modelPlaceholder: String {
        switch self {
        case .claude: "sonnet"
        case .codex: "gpt-5.4"
        case .gemini: "gemini-2.5-pro"
        }
    }

    var customPathKey: String { "ai.provider.\(rawValue).customPath" }
    var modelKey: String { "ai.provider.\(rawValue).model" }
}
