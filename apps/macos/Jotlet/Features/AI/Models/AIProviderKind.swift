import SwiftUI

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

    var systemImage: String {
        switch self {
        case .claude: "sparkles"
        case .codex: "terminal.fill"
        case .gemini: "wand.and.stars"
        }
    }

    var tint: Color {
        switch self {
        case .claude: .orange
        case .codex: .indigo
        case .gemini: .blue
        }
    }

    var subscriptionHint: String {
        switch self {
        case .claude: String(localized: "Claude Pro / Max subscription")
        case .codex: String(localized: "ChatGPT Plus / Pro subscription")
        case .gemini: String(localized: "Google / Gemini account")
        }
    }

    var signInCommand: String {
        switch self {
        case .claude: "claude auth login"
        case .codex: "codex login"
        case .gemini: "gemini"
        }
    }

    var installCommand: String {
        switch self {
        case .claude: "npm install -g @anthropic-ai/claude-code"
        case .codex: "npm install -g @openai/codex"
        case .gemini: "npm install -g @google/gemini-cli"
        }
    }

    var supportsLogout: Bool {
        switch self {
        case .claude, .codex: true
        case .gemini: false
        }
    }

    var suggestedModels: [String] {
        switch self {
        case .claude: ["sonnet", "opus", "haiku"]
        case .codex: ["gpt-5.4", "gpt-5.4-mini", "o3"]
        case .gemini: ["gemini-2.5-pro", "gemini-2.5-flash"]
        }
    }

    var modelPlaceholder: String {
        suggestedModels.first ?? ""
    }

    var enabledKey: String { "ai.provider.\(rawValue).enabled" }
    var customPathKey: String { "ai.provider.\(rawValue).customPath" }
    var modelKey: String { "ai.provider.\(rawValue).model" }
}
