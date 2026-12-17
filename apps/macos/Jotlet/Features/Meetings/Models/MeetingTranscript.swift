import Foundation

struct TranscriptSegment: Identifiable, Equatable, Sendable {
    enum Speaker: String, Sendable {
        case you
        case meeting

        var label: String {
            switch self {
            case .you: String(localized: "You")
            case .meeting: String(localized: "Meeting")
            }
        }
    }

    let id: UUID
    let timestamp: TimeInterval
    let speaker: Speaker
    let text: String

    init(
        id: UUID = UUID(),
        timestamp: TimeInterval,
        speaker: Speaker,
        text: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.speaker = speaker
        self.text = text
    }
}

struct MeetingTranscript: Equatable, Sendable {
    var segments: [TranscriptSegment] = []

    var isEmpty: Bool {
        segments.allSatisfy { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    var formattedText: String {
        let nonEmpty = segments
            .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { $0.timestamp < $1.timestamp }

        guard !nonEmpty.isEmpty else { return "" }

        var lines: [String] = []
        for segment in nonEmpty {
            let trimmed = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let time = Self.formatTimestamp(segment.timestamp)
            lines.append("[\(time)] \(segment.speaker.label): \(trimmed)")
        }
        return lines.joined(separator: "\n")
    }

    static func formatTimestamp(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }
}

enum MeetingTranscriberError: LocalizedError, Sendable {
    case microphonePermissionDenied
    case speechPermissionDenied
    case recognizerUnavailable(String)
    case onDeviceRecognitionUnavailable(String)
    case audioEngineFailed(String)

    var errorDescription: String? {
        switch self {
        case .microphonePermissionDenied:
            String(localized: "Microphone permission is required. Enable it in System Settings → Privacy & Security → Microphone.")
        case .speechPermissionDenied:
            String(localized: "Speech Recognition permission is required. Enable it in System Settings → Privacy & Security → Speech Recognition.")
        case .recognizerUnavailable(let locale):
            String(localized: "Speech recognition isn’t available for \(locale).")
        case .onDeviceRecognitionUnavailable(let locale):
            String(localized: "On-device speech recognition isn’t available for \(locale). Download the offline dictation model in System Settings → Keyboard → Dictation so audio never leaves your Mac.")
        case .audioEngineFailed(let reason):
            String(localized: "Couldn’t start audio capture: \(reason)")
        }
    }
}

protocol MeetingTranscribing: Sendable {
    @MainActor
    func start(
        localeIdentifier: String?,
        captureSystemAudio: Bool,
        onUpdate: @escaping @MainActor (MeetingTranscript, String) -> Void
    ) async throws -> Bool

    @MainActor
    func stop() async -> MeetingTranscript

    @MainActor
    func cancel()
}
