import AVFoundation
import Foundation
import Speech

/// Captures microphone audio (and optionally system audio via Core Audio Process Tap)
/// and transcribes it locally on-device using Apple's Speech framework, automatically
/// rotating recognition sessions so long meetings are never cut off at 60 seconds.
@MainActor
final class MeetingAudioTranscriber: MeetingTranscribing {
    private var audioEngine: AVAudioEngine?
    private var systemTap: SystemAudioTap?
    private var micChannel: SpeechChannel?
    private var systemChannel: SpeechChannel?
    private var startDate = Date()
    private var transcript = MeetingTranscript()
    private var livePartials: [TranscriptSegment.Speaker: String] = [:]
    private var onUpdate: (@MainActor (MeetingTranscript, String) -> Void)?

    /// Returns `true` if system audio capture also started, `false` if running mic-only.
    func start(
        localeIdentifier: String?,
        captureSystemAudio: Bool,
        onUpdate: @escaping @MainActor (MeetingTranscript, String) -> Void
    ) async throws -> Bool {
        cancel()

        let micGranted = await Self.requestMicrophoneAccess()
        guard micGranted else {
            throw MeetingTranscriberError.microphonePermissionDenied
        }

        let speechGranted = await Self.requestSpeechAccess()
        guard speechGranted else {
            throw MeetingTranscriberError.speechPermissionDenied
        }

        let locale = localeIdentifier.map(Locale.init(identifier:)) ?? Locale.autoupdatingCurrent
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            throw MeetingTranscriberError.recognizerUnavailable(locale.identifier)
        }
        guard recognizer.supportsOnDeviceRecognition else {
            throw MeetingTranscriberError.onDeviceRecognitionUnavailable(locale.identifier)
        }

        self.startDate = Date()
        self.transcript = MeetingTranscript()
        self.livePartials = [:]
        self.onUpdate = onUpdate

        let micChannel = SpeechChannel(
            speaker: .you,
            locale: locale,
            startDate: startDate,
            onPartial: { [weak self] text in
                self?.handlePartial(text, speaker: .you)
            },
            onCommit: { [weak self] segment in
                self?.handleCommit(segment)
            }
        )
        self.micChannel = micChannel
        micChannel.startRotation()

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        Self.installMicTap(on: inputNode, format: inputFormat, channel: micChannel)
        engine.prepare()
        do {
            try engine.start()
        } catch {
            cancel()
            throw MeetingTranscriberError.audioEngineFailed(error.localizedDescription)
        }
        self.audioEngine = engine

        var systemAudioActive = false
        if captureSystemAudio {
            let sysChannel = SpeechChannel(
                speaker: .meeting,
                locale: locale,
                startDate: startDate,
                onPartial: { [weak self] text in
                    self?.handlePartial(text, speaker: .meeting)
                },
                onCommit: { [weak self] segment in
                    self?.handleCommit(segment)
                }
            )
            let tap = SystemAudioTap()
            do {
                sysChannel.startRotation()
                try Self.startSystemTap(tap, channel: sysChannel)
                self.systemChannel = sysChannel
                self.systemTap = tap
                systemAudioActive = true
            } catch {
                // Gracefully continue with microphone-only capture if System Audio permission is unavailable.
                sysChannel.cancel()
            }
        }

        return systemAudioActive
    }

    func stop() async -> MeetingTranscript {
        if let engine = audioEngine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            audioEngine = nil
        }
        systemTap?.stop()
        systemTap = nil

        if let segment = micChannel?.finishAndCommit() {
            transcript.segments.append(segment)
        }
        if let segment = systemChannel?.finishAndCommit() {
            transcript.segments.append(segment)
        }

        micChannel = nil
        systemChannel = nil
        livePartials = [:]
        onUpdate = nil

        return transcript
    }

    func cancel() {
        if let engine = audioEngine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            audioEngine = nil
        }
        systemTap?.stop()
        systemTap = nil
        micChannel?.cancel()
        systemChannel?.cancel()
        micChannel = nil
        systemChannel = nil
        livePartials = [:]
        onUpdate = nil
    }

    private func handlePartial(_ text: String, speaker: TranscriptSegment.Speaker) {
        livePartials[speaker] = text
        let combinedLive = [livePartials[.meeting], livePartials[.you]]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        onUpdate?(transcript, combinedLive)
    }

    private func handleCommit(_ segment: TranscriptSegment) {
        transcript.segments.append(segment)
        livePartials[segment.speaker] = nil
        let combinedLive = [livePartials[.meeting], livePartials[.you]]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        onUpdate?(transcript, combinedLive)
    }

    /// Installed from a `nonisolated` context so Swift 6 does not assert `@MainActor`
    /// isolation when CoreAudio invokes the tap callback on its real-time audio queue.
    nonisolated private static func installMicTap(
        on inputNode: AVAudioInputNode,
        format: AVAudioFormat,
        channel: SpeechChannel
    ) {
        inputNode.installTap(onBus: 0, bufferSize: 2048, format: format) { buffer, _ in
            channel.append(buffer)
        }
    }

    nonisolated private static func startSystemTap(
        _ tap: SystemAudioTap,
        channel: SpeechChannel
    ) throws {
        try tap.start { buffer in
            channel.append(buffer)
        }
    }

    /// Runs from a `nonisolated` context so Swift 6 does not assert `@MainActor`
    /// isolation when TCC invokes the authorization callback on a background queue.
    nonisolated private static func requestMicrophoneAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .audio)
        default:
            return false
        }
    }

    /// Runs from a `nonisolated` context so Swift 6 does not assert `@MainActor`
    /// isolation when TCC invokes `SFSpeechRecognizer.requestAuthorization` on a background queue.
    nonisolated private static func requestSpeechAccess() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized:
            return true
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { status in
                    continuation.resume(returning: status == .authorized)
                }
            }
        default:
            return false
        }
    }
}

/// Manages a single continuous audio-to-text stream with automatic 50-second rotation
/// to avoid Apple's 60-second recognition task limit.
private final class SpeechChannel: @unchecked Sendable {
    private let speaker: TranscriptSegment.Speaker
    private let locale: Locale
    private let startDate: Date
    private let onPartial: @MainActor (String) -> Void
    private let onCommit: @MainActor (TranscriptSegment) -> Void

    private let lock = NSLock()
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var latestText = ""
    private var segmentStart: TimeInterval = 0
    private var rotationTask: Task<Void, Never>?
    private var isStopped = false

    init(
        speaker: TranscriptSegment.Speaker,
        locale: Locale,
        startDate: Date,
        onPartial: @escaping @MainActor (String) -> Void,
        onCommit: @escaping @MainActor (TranscriptSegment) -> Void
    ) {
        self.speaker = speaker
        self.locale = locale
        self.startDate = startDate
        self.onPartial = onPartial
        self.onCommit = onCommit
        self.recognizer = SFSpeechRecognizer(locale: locale)
    }

    func startRotation() {
        beginSession()
        rotationTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(50))
                guard !Task.isCancelled else { break }
                self?.rotateSession()
            }
        }
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        let currentRequest: SFSpeechAudioBufferRecognitionRequest? = lock.withLock {
            isStopped ? nil : request
        }
        currentRequest?.append(buffer)
    }

    func finishAndCommit() -> TranscriptSegment? {
        rotationTask?.cancel()
        rotationTask = nil

        let (committedText, timestamp): (String, TimeInterval) = lock.withLock {
            isStopped = true
            request?.endAudio()
            task?.finish()
            request = nil
            task = nil
            let text = latestText.trimmingCharacters(in: .whitespacesAndNewlines)
            latestText = ""
            return (text, segmentStart)
        }

        guard !committedText.isEmpty else { return nil }
        return TranscriptSegment(timestamp: timestamp, speaker: speaker, text: committedText)
    }

    func cancel() {
        rotationTask?.cancel()
        rotationTask = nil
        lock.withLock {
            isStopped = true
            request?.endAudio()
            task?.cancel()
            request = nil
            task = nil
            latestText = ""
        }
    }

    private func rotateSession() {
        let committed: TranscriptSegment? = lock.withLock {
            guard !isStopped else { return nil }
            request?.endAudio()
            task?.finish()
            request = nil
            task = nil
            let text = latestText.trimmingCharacters(in: .whitespacesAndNewlines)
            latestText = ""
            guard !text.isEmpty else { return nil }
            return TranscriptSegment(timestamp: segmentStart, speaker: speaker, text: text)
        }

        if let committed {
            Task { @MainActor [onCommit] in
                onCommit(committed)
            }
        }
        beginSession()
    }

    private func beginSession() {
        guard let recognizer, recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else { return }

        let newRequest = SFSpeechAudioBufferRecognitionRequest()
        newRequest.shouldReportPartialResults = true
        newRequest.requiresOnDeviceRecognition = true
        newRequest.addsPunctuation = true

        lock.withLock {
            guard !isStopped else { return }
            self.request = newRequest
            self.segmentStart = Date().timeIntervalSince(startDate)
            self.latestText = ""
        }

        let newTask = recognizer.recognitionTask(with: newRequest) { [weak self] result, _ in
            guard let self, let result else { return }
            let text = result.bestTranscription.formattedString
            let isFinal = result.isFinal

            let committed: TranscriptSegment? = self.lock.withLock {
                guard !self.isStopped else { return nil }
                self.latestText = text
                if isFinal {
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    self.latestText = ""
                    return trimmed.isEmpty
                        ? nil
                        : TranscriptSegment(timestamp: self.segmentStart, speaker: self.speaker, text: trimmed)
                }
                return nil
            }

            if let committed {
                Task { @MainActor [onCommit = self.onCommit] in
                    onCommit(committed)
                }
            } else {
                Task { @MainActor [onPartial = self.onPartial] in
                    onPartial(text)
                }
            }
        }

        lock.withLock {
            if isStopped {
                newTask.cancel()
            } else {
                self.task = newTask
            }
        }
    }
}
