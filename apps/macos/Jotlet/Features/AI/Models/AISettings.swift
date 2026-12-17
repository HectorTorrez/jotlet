import Foundation

enum AISettings {
    static let selectedProviderKey = "ai.selectedProvider"

    static func selectedProvider(defaults: UserDefaults = .standard) -> AIProviderKind? {
        guard let raw = defaults.string(forKey: selectedProviderKey), !raw.isEmpty else {
            return nil
        }
        return AIProviderKind(rawValue: raw)
    }

    static func customPath(for provider: AIProviderKind, defaults: UserDefaults = .standard) -> String {
        defaults.string(forKey: provider.customPathKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    static func model(for provider: AIProviderKind, defaults: UserDefaults = .standard) -> String {
        defaults.string(forKey: provider.modelKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}
