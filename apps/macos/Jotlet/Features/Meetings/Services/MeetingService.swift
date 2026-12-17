import AppKit
import Foundation
import Observation

/// Coordinates live meeting recording, automatic meeting detection, and
/// automatic post-meeting summarization using the user's local AI CLI subscription.
@MainActor
@Observable
final class MeetingService {
    enum State: Equatable {
        case idle
        case recording(startedAt: Date, systemAudioActive: Bool)
        case summarizing(provider: AIProviderKind)
        case error(String)
    }

    enum ErrorKind: Equatable, Sendable {
        case microphonePermission
        case speechPermission
        case onDeviceModelMissing
        case aiUnavailable
        case generic
    }

    private(set) var state: State = .idle
    private(set) var lastErrorKind: ErrorKind? = nil
    private(set) var elapsedSeconds: TimeInterval = 0
    private(set) var transcript = MeetingTranscript()
    private(set) var liveCaption = ""
    private(set) var detectedMeetingApp: String?

    @ObservationIgnored private let transcriber: any MeetingTranscribing
    @ObservationIgnored private let aiService: AIService
    @ObservationIgnored private let runner: any CLIProcessRunning
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let detector = MeetingDetector()
    @ObservationIgnored private var timerTask: Task<Void, Never>?
    @ObservationIgnored private var summarizeTask: Task<Void, Never>?

    init(
        aiService: AIService,
        transcriber: any MeetingTranscribing = MeetingAudioTranscriber(),
        runner: any CLIProcessRunning = CLIProcessRunner(),
        defaults: UserDefaults = .standard
    ) {
        self.aiService = aiService
        self.transcriber = transcriber
        self.runner = runner
        self.defaults = defaults
    }

    var isRecording: Bool {
        if case .recording = state { return true }
        return false
    }

    var isSummarizing: Bool {
        if case .summarizing = state { return true }
        return false
    }

    var isActive: Bool {
        isRecording || isSummarizing
    }

    var formattedElapsed: String {
        MeetingTranscript.formatTimestamp(elapsedSeconds)
    }

    func startMonitoring() {
        detector.start(
            isEnabled: { [weak self] in
                guard let self else { return false }
                return MeetingSettings.autoDetect(defaults: self.defaults)
            },
            isRecording: { [weak self] in
                self?.isActive ?? false
            },
            onChange: { [weak self] signal in
                self?.detectedMeetingApp = signal?.appName
            }
        )
    }

    func stopMonitoring() {
        detector.stop()
        detectedMeetingApp = nil
    }

    func dismissDetectedMeeting() {
        detector.dismissCurrentSession()
        detectedMeetingApp = nil
    }

    func startMeeting() {
        guard !isActive else { return }
        detectedMeetingApp = nil
        transcript = MeetingTranscript()
        liveCaption = ""
        elapsedSeconds = 0

        let locale = MeetingSettings.localeIdentifier(defaults: defaults)
        let captureSystem = MeetingSettings.captureSystemAudio(defaults: defaults)

        Task { [weak self] in
            guard let self else { return }
            do {
                let systemActive = try await transcriber.start(
                    localeIdentifier: locale,
                    captureSystemAudio: captureSystem
                ) { [weak self] updatedTranscript, caption in
                    self?.transcript = updatedTranscript
                    self?.liveCaption = caption
                }
                let start = Date()
                self.lastErrorKind = nil
                self.state = .recording(startedAt: start, systemAudioActive: systemActive)
                self.startTimer(from: start)
            } catch let transcriberError as MeetingTranscriberError {
                switch transcriberError {
                case .microphonePermissionDenied:
                    self.lastErrorKind = .microphonePermission
                case .speechPermissionDenied:
                    self.lastErrorKind = .speechPermission
                case .onDeviceRecognitionUnavailable, .recognizerUnavailable:
                    self.lastErrorKind = .onDeviceModelMissing
                case .audioEngineFailed:
                    self.lastErrorKind = .generic
                }
                self.state = .error(transcriberError.localizedDescription)
            } catch {
                self.lastErrorKind = .generic
                self.state = .error(error.localizedDescription)
            }
        }
    }

    func stopAndSummarize(
        userNotes: String,
        store: NotesStore,
        fontSize: CGFloat,
        fontFamily: EditorFontFamily
    ) {
        guard isRecording else { return }
        timerTask?.cancel()
        timerTask = nil

        summarizeTask?.cancel()
        summarizeTask = Task { [weak self] in
            guard let self else { return }
            let finalTranscript = await transcriber.stop()
            self.transcript = finalTranscript
            self.liveCaption = ""

            let trimmedNotes = userNotes.trimmingCharacters(in: .whitespacesAndNewlines)
            let formattedTranscript = finalTranscript.formattedText

            guard !formattedTranscript.isEmpty || !trimmedNotes.isEmpty else {
                self.state = .error(
                    String(localized: "No speech was captured during the meeting.")
                )
                return
            }

            if !MeetingSettings.autoSummarize(defaults: defaults) {
                let rawMarkdown = Self.fallbackNoteMarkdown(
                    userNotes: trimmedNotes,
                    transcript: formattedTranscript
                )
                self.saveResultNote(
                    markdown: rawMarkdown,
                    store: store,
                    fontSize: fontSize,
                    fontFamily: fontFamily
                )
                self.lastErrorKind = nil
                self.state = .idle
                AccessibilityAnnouncement.post("Meeting transcript saved")
                return
            }

            if aiService.availableProviders.isEmpty {
                await aiService.detectProviders()
            }

            guard let provider = aiService.activeProvider,
                  let executablePath = aiService.statuses[provider]?.resolvedPath else {
                // No AI CLI installed — still save the captured transcript so nothing is lost.
                let fallbackMarkdown = Self.fallbackNoteMarkdown(
                    userNotes: trimmedNotes,
                    transcript: formattedTranscript
                )
                self.saveResultNote(
                    markdown: fallbackMarkdown,
                    store: store,
                    fontSize: fontSize,
                    fontFamily: fontFamily
                )
                self.lastErrorKind = .aiUnavailable
                self.state = .error(
                    String(localized: "Saved the raw transcript, but no local AI CLI was found to summarize it. Configure one in Settings → AI.")
                )
                return
            }

            self.state = .summarizing(provider: provider)

            let combinedInput = Self.composeMeetingInput(
                userNotes: trimmedNotes,
                transcript: formattedTranscript
            )
            let model = AISettings.model(for: provider, defaults: defaults)
            let searchPaths = ShellPathResolver.resolveSearchPaths()
            let environment = ShellPathResolver.mergedEnvironment(searchPaths: searchPaths)
            let invocation = CLIProvider.buildInvocation(
                provider: provider,
                executablePath: executablePath,
                instruction: Self.meetingSummaryInstruction,
                noteMarkdown: combinedInput,
                model: model,
                environment: environment
            )

            do {
                let output = try await runner.run(invocation, timeout: .seconds(180))
                guard !Task.isCancelled else { return }

                var markdown = CLIProvider.cleanMarkdownOutput(output.preferredOutput)
                if markdown.isEmpty {
                    markdown = Self.fallbackNoteMarkdown(
                        userNotes: trimmedNotes,
                        transcript: formattedTranscript
                    )
                } else if MeetingSettings.includeTranscript(defaults: defaults), !formattedTranscript.isEmpty {
                    markdown += "\n\n---\n\n## Transcript\n\(formattedTranscript)"
                }

                self.saveResultNote(
                    markdown: markdown,
                    store: store,
                    fontSize: fontSize,
                    fontFamily: fontFamily
                )
                self.state = .idle
                AccessibilityAnnouncement.post("Meeting summary created")
            } catch is CancellationError {
                self.state = .idle
            } catch CLIProcessError.cancelled {
                self.state = .idle
            } catch {
                guard !Task.isCancelled else { return }
                // Preserve the transcript in a note even if AI summarization fails.
                if !formattedTranscript.isEmpty {
                    let fallback = Self.fallbackNoteMarkdown(
                        userNotes: trimmedNotes,
                        transcript: formattedTranscript
                    )
                    self.saveResultNote(
                        markdown: fallback,
                        store: store,
                        fontSize: fontSize,
                        fontFamily: fontFamily
                    )
                }
                self.lastErrorKind = .aiUnavailable
                self.state = .error(CLIProvider.friendlyErrorMessage(for: error, provider: provider))
            }
        }
    }

    func cancelMeeting() {
        timerTask?.cancel()
        timerTask = nil
        summarizeTask?.cancel()
        summarizeTask = nil
        transcriber.cancel()
        liveCaption = ""
        state = .idle
    }

    func clearError() {
        if case .error = state {
            lastErrorKind = nil
            state = .idle
        }
    }

    // MARK: - Prompt & Formatting Helpers

    static let meetingSummaryInstruction = """
    Create clean, structured meeting notes from the meeting transcript (and any manual notes the user jotted down during the call).
    Prioritize points the user explicitly wrote in their manual notes, enriched with details from the transcript.
    Use these sections (omit any section with no relevant content):
    # <Short descriptive meeting title>
    ## Summary
    3 to 5 concise sentences covering purpose, key discussion, and outcome.
    ## Decisions
    - Clear bullet points for every decision agreed upon.
    ## Action Items
    - [ ] Task description — Owner (if mentioned), Due date (if mentioned)
    ## Key Topics
    - Grouped bullet points of main discussions and context.
    ## Open Questions & Follow-Ups
    - Unresolved questions, blockers, or items to revisit.
    """

    static func composeMeetingInput(userNotes: String, transcript: String) -> String {
        var sections: [String] = []
        if !userNotes.isEmpty {
            sections.append("User's manual notes during the meeting:\n\(userNotes)")
        }
        if !transcript.isEmpty {
            sections.append("Live meeting transcript:\n\(transcript)")
        }
        return sections.joined(separator: "\n\n---\n\n")
    }

    static func fallbackNoteMarkdown(userNotes: String, transcript: String) -> String {
        var parts: [String] = ["# Meeting Notes"]
        if !userNotes.isEmpty {
            parts.append("## Notes\n\(userNotes)")
        }
        if !transcript.isEmpty {
            parts.append("## Transcript\n\(transcript)")
        }
        return parts.joined(separator: "\n\n")
    }

    private func saveResultNote(
        markdown: String,
        store: NotesStore,
        fontSize: CGFloat,
        fontFamily: EditorFontFamily
    ) {
        let attributed = MarkdownImporter.attributedString(
            from: markdown,
            fontSize: fontSize,
            family: fontFamily
        )
        let richTextData = RichTextCoding.data(from: attributed)
        store.createNote(content: attributed.string, richTextData: richTextData)
    }

    private func startTimer(from startDate: Date) {
        timerTask?.cancel()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { break }
                self.elapsedSeconds = Date().timeIntervalSince(startDate)
            }
        }
    }
}
