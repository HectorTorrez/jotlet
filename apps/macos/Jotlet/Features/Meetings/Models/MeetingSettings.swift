import Foundation

enum MeetingSettings {
    static let autoDetectKey = "meetings.autoDetect"
    static let localeIdentifierKey = "meetings.localeIdentifier"
    static let includeTranscriptKey = "meetings.includeTranscript"
    static let captureSystemAudioKey = "meetings.captureSystemAudio"
    static let autoSummarizeKey = "meetings.autoSummarizeWithAI"

    static let autoDetectDefault = true
    static let includeTranscriptDefault = false
    static let captureSystemAudioDefault = true
    static let autoSummarizeDefault = true

    static func autoDetect(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: autoDetectKey) as? Bool ?? autoDetectDefault
    }

    static func localeIdentifier(defaults: UserDefaults = .standard) -> String? {
        let value = defaults.string(forKey: localeIdentifierKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? nil : value
    }

    static func includeTranscript(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: includeTranscriptKey) as? Bool ?? includeTranscriptDefault
    }

    static func captureSystemAudio(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: captureSystemAudioKey) as? Bool ?? captureSystemAudioDefault
    }

    static func autoSummarize(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: autoSummarizeKey) as? Bool ?? autoSummarizeDefault
    }
}

enum MeetingLocaleOption: String, CaseIterable, Identifiable {
    case system = ""
    case spanish = "es-ES"
    case spanishLatAm = "es-419"
    case englishUS = "en-US"
    case englishUK = "en-GB"
    case portugueseBR = "pt-BR"
    case french = "fr-FR"
    case german = "de-DE"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: String(localized: "System Language")
        case .spanish: "Español (España)"
        case .spanishLatAm: "Español (Latinoamérica)"
        case .englishUS: "English (US)"
        case .englishUK: "English (UK)"
        case .portugueseBR: "Português (Brasil)"
        case .french: "Français"
        case .german: "Deutsch"
        }
    }
}
