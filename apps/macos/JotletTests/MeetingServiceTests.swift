import Foundation
import Testing

@testable import Jotlet

struct MeetingTranscriptTests {
    @Test
    func formatsChronologicalSegmentsWithTimestamps() {
        let transcript = MeetingTranscript(segments: [
            TranscriptSegment(timestamp: 75, speaker: .meeting, text: "Let's launch on Tuesday."),
            TranscriptSegment(timestamp: 12, speaker: .you, text: "Welcome everyone.")
        ])

        let formatted = transcript.formattedText
        #expect(formatted.contains("[00:12]"))
        #expect(formatted.contains("Welcome everyone."))
        #expect(formatted.contains("[01:15]"))
        #expect(formatted.contains("Let's launch on Tuesday."))
        #expect(formatted.range(of: "00:12")!.lowerBound < formatted.range(of: "01:15")!.lowerBound)
    }

    @Test
    func formatsHoursWhenOverSixtyMinutes() {
        #expect(MeetingTranscript.formatTimestamp(3665) == "1:01:05")
    }
}

@MainActor
struct MeetingDetectorTests {
    @Test
    func identifiesKnownMeetingAppsAndBrowsers() {
        #expect(
            MeetingDetector.identifyMeetingApp(
                frontmostBundleID: "us.zoom.xos",
                frontmostName: "zoom.us",
                runningBundleIDs: ["us.zoom.xos"]
            ) == "Zoom"
        )
        #expect(
            MeetingDetector.identifyMeetingApp(
                frontmostBundleID: "com.google.Chrome",
                frontmostName: "Google Chrome",
                runningBundleIDs: ["com.google.Chrome"]
            ) == "Google Chrome"
        )
        #expect(
            MeetingDetector.identifyMeetingApp(
                frontmostBundleID: "com.apple.finder",
                frontmostName: "Finder",
                runningBundleIDs: ["com.tinyspeck.slackmacgap"]
            ) == "Slack"
        )
    }
}

@MainActor
struct MeetingServiceTests {
    private final class MockTranscriber: MeetingTranscribing, @unchecked Sendable {
        let transcriptToReturn: MeetingTranscript
        let systemAudioActive: Bool

        init(transcript: MeetingTranscript, systemAudioActive: Bool = true) {
            self.transcriptToReturn = transcript
            self.systemAudioActive = systemAudioActive
        }

        func start(
            localeIdentifier: String?,
            captureSystemAudio: Bool,
            onUpdate: @escaping @MainActor (MeetingTranscript, String) -> Void
        ) async throws -> Bool {
            onUpdate(transcriptToReturn, "Live caption sample")
            return systemAudioActive
        }

        func stop() async -> MeetingTranscript {
            transcriptToReturn
        }

        func cancel() {}
    }

    private struct MockRunner: CLIProcessRunning {
        let handler: @Sendable (CLIInvocation) async throws -> CLIProcessResult

        func run(_ invocation: CLIInvocation, timeout: Duration) async throws -> CLIProcessResult {
            try await handler(invocation)
        }
    }

    private func makeDefaults() -> UserDefaults {
        let suite = "com.hectortorrez.jotlet.meetingtests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test
    func recordsStopsAndAutomaticallyCreatesSummaryNote() async throws {
        let defaults = makeDefaults()
        defaults.set(true, forKey: MeetingSettings.includeTranscriptKey)

        let aiService = AIService(defaults: defaults)
        aiService.setDetectedStatuses([
            .claude: .available(path: "/fake/claude"),
            .codex: .notInstalled,
            .gemini: .notInstalled
        ])

        let transcript = MeetingTranscript(segments: [
            TranscriptSegment(timestamp: 5, speaker: .meeting, text: "We decided to ship v1 next Monday.")
        ])
        let transcriber = MockTranscriber(transcript: transcript)
        let runner = MockRunner { invocation in
            #expect(invocation.stdin.contains("Check pricing"))
            #expect(invocation.stdin.contains("We decided to ship v1 next Monday."))
            return CLIProcessResult(
                stdout: "# Product Sync\n## Decisions\n- Ship v1 next Monday",
                stderr: "",
                exitCode: 0,
                outputFileText: nil
            )
        }

        let meetingService = MeetingService(
            aiService: aiService,
            transcriber: transcriber,
            runner: runner,
            defaults: defaults
        )
        let store = NotesStore()

        meetingService.startMeeting()
        for _ in 0..<50 {
            if meetingService.isRecording { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(meetingService.isRecording)

        meetingService.stopAndSummarize(
            userNotes: "- Check pricing",
            store: store,
            fontSize: 16,
            fontFamily: .system
        )

        for _ in 0..<100 {
            if meetingService.state == .idle { break }
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(meetingService.state == .idle)
        #expect(store.notes.count == 2)
        #expect(store.selectedNote.content.contains("Product Sync"))
        #expect(store.selectedNote.content.contains("Ship v1 next Monday"))
        #expect(store.selectedNote.content.contains("We decided to ship v1 next Monday."))
    }

    @Test
    func preservesRawTranscriptWhenAISummarizationFails() async throws {
        let defaults = makeDefaults()
        let aiService = AIService(defaults: defaults)
        aiService.setDetectedStatuses([
            .claude: .available(path: "/fake/claude"),
            .codex: .notInstalled,
            .gemini: .notInstalled
        ])

        let transcript = MeetingTranscript(segments: [
            TranscriptSegment(timestamp: 10, speaker: .you, text: "Important client requirement.")
        ])
        let transcriber = MockTranscriber(transcript: transcript)
        let runner = MockRunner { _ in
            throw CLIProcessError.nonZeroExit(code: 1, stderr: "Not logged in")
        }

        let meetingService = MeetingService(
            aiService: aiService,
            transcriber: transcriber,
            runner: runner,
            defaults: defaults
        )
        let store = NotesStore()

        meetingService.startMeeting()
        for _ in 0..<50 {
            if meetingService.isRecording { break }
            try await Task.sleep(for: .milliseconds(10))
        }

        meetingService.stopAndSummarize(
            userNotes: "",
            store: store,
            fontSize: 16,
            fontFamily: .system
        )

        for _ in 0..<100 {
            if case .error = meetingService.state { break }
            try await Task.sleep(for: .milliseconds(10))
        }

        guard case .error(let message) = meetingService.state else {
            Issue.record("Expected error state, got \(meetingService.state)")
            return
        }
        #expect(message.contains("Claude Code"))
        #expect(store.notes.count == 2)
        #expect(store.selectedNote.content.contains("Important client requirement."))
    }

    @Test
    func skipsCloudAIWhenAutoSummarizeIsDisabled() async throws {
        let defaults = makeDefaults()
        defaults.set(false, forKey: MeetingSettings.autoSummarizeKey)

        let aiService = AIService(defaults: defaults)
        aiService.setDetectedStatuses([
            .claude: .available(path: "/fake/claude"),
            .codex: .notInstalled,
            .gemini: .notInstalled
        ])

        let transcript = MeetingTranscript(segments: [
            TranscriptSegment(timestamp: 4, speaker: .you, text: "Strictly offline discussion.")
        ])
        let transcriber = MockTranscriber(transcript: transcript)
        let runner = MockRunner { _ in
            Issue.record("AI runner should not be called when autoSummarize is disabled")
            return CLIProcessResult(stdout: "", stderr: "", exitCode: 0, outputFileText: nil)
        }

        let meetingService = MeetingService(
            aiService: aiService,
            transcriber: transcriber,
            runner: runner,
            defaults: defaults
        )
        let store = NotesStore()

        meetingService.startMeeting()
        for _ in 0..<50 {
            if meetingService.isRecording { break }
            try await Task.sleep(for: .milliseconds(10))
        }

        meetingService.stopAndSummarize(
            userNotes: "Local notes",
            store: store,
            fontSize: 16,
            fontFamily: .system
        )

        for _ in 0..<100 {
            if meetingService.state == .idle { break }
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(meetingService.state == .idle)
        #expect(store.notes.count == 2)
        #expect(store.selectedNote.content.contains("Strictly offline discussion."))
        #expect(store.selectedNote.content.contains("Local notes"))
    }
}
