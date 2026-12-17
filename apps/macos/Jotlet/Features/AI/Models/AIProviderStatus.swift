import Foundation

struct AIAccountInfo: Equatable, Sendable {
    let plan: String?
    let email: String?

    var summary: String? {
        let parts = [plan, email].compactMap { value -> String? in
            guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !trimmed.isEmpty else { return nil }
            return trimmed
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

enum AIProviderStatus: Equatable, Sendable {
    case checking
    case ready(path: String, account: AIAccountInfo? = nil)
    case signedOut(path: String)
    case disabled(path: String)
    case notInstalled

    /// Backwards-compatible helper for ready state with no account detail.
    static func available(path: String) -> AIProviderStatus {
        .ready(path: path, account: nil)
    }

    var isAvailable: Bool {
        if case .ready = self { return true }
        return false
    }

    var isInstalled: Bool {
        switch self {
        case .ready, .signedOut, .disabled: true
        case .checking, .notInstalled: false
        }
    }

    var resolvedPath: String? {
        switch self {
        case .ready(let path, _), .signedOut(let path), .disabled(let path):
            path
        case .checking, .notInstalled:
            nil
        }
    }

    var account: AIAccountInfo? {
        if case .ready(_, let account) = self { return account }
        return nil
    }
}
