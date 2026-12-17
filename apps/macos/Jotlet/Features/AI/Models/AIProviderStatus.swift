import Foundation

enum AIProviderStatus: Equatable, Sendable {
    case checking
    case available(path: String)
    case notInstalled

    var isAvailable: Bool {
        if case .available = self { return true }
        return false
    }

    var resolvedPath: String? {
        if case .available(let path) = self { return path }
        return nil
    }
}
