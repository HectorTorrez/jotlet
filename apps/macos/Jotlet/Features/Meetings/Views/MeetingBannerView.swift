import AppKit
import SwiftUI

struct MeetingBannerView: View {
    let meetingService: MeetingService
    let onStart: () -> Void
    let onStopAndSummarize: () -> Void
    let onCancel: () -> Void
    let onDismissDetected: () -> Void

    @AppStorage(Theme.accentPaletteKey) private var accentPalette: AccentPalette = Theme.defaultAccentPalette
    @Environment(\.themeAccent) private var accent
    @Environment(\.openSettings) private var openSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var pulse = false
    @State private var confirmingDiscard = false
    @State private var showsTranscriptDrawer = false
    @State private var isErrorExpanded = false

    private var prominentTint: Color {
        accentPalette.prominentTint
    }

    private var stateTransition: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98))
    }

    var body: some View {
        Group {
            switch meetingService.state {
            case .idle:
                if let appName = meetingService.detectedMeetingApp {
                    detectedBanner(appName: appName)
                        .transition(stateTransition)
                }
            case .recording(_, let systemAudioActive):
                recordingBanner(systemAudioActive: systemAudioActive)
                    .transition(stateTransition)
            case .summarizing(let provider):
                summarizingBanner(provider: provider)
                    .transition(stateTransition)
            case .error(let message):
                errorBanner(message: message)
                    .transition(stateTransition)
            }
        }
        .animation(Theme.Motion.chrome(reduceMotion: reduceMotion), value: meetingService.state)
        .onChange(of: meetingService.state) { _, newState in
            if !newState.isRecordingState {
                confirmingDiscard = false
                showsTranscriptDrawer = false
            }
        }
    }

    private func detectedBanner(appName: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "waveform.circle.fill")
                .font(.system(size: 14))
                .foregroundStyle(accent)

            Text("\(appName) call detected")
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 4)

            Button("Record") {
                onStart()
            }
            .buttonStyle(.borderedProminent)
            .tint(prominentTint)
            .controlSize(.small)

            Button(action: onDismissDetected) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(PointerButtonStyle())
            .help("Dismiss")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .glassSurface(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func recordingBanner(systemAudioActive: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if confirmingDiscard {
                HStack(spacing: 8) {
                    Image(systemName: "trash")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.red)
                    Text("Discard this recording?")
                        .font(.system(size: 12, weight: .medium))
                    Spacer(minLength: 4)
                    Button("Keep") {
                        confirmingDiscard = false
                    }
                    .controlSize(.small)
                    Button("Discard", role: .destructive) {
                        confirmingDiscard = false
                        onCancel()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .controlSize(.small)
                }
                .transition(.opacity)
            } else {
                HStack(spacing: 8) {
                    Circle()
                        .fill(.red)
                        .frame(width: 8, height: 8)
                        .opacity(reduceMotion ? 1 : (pulse ? 0.35 : 1))
                        .animation(
                            reduceMotion
                                ? nil
                                : .easeInOut(duration: 0.9).repeatForever(autoreverses: true),
                            value: pulse
                        )
                        .onAppear { pulse = true }
                        .onDisappear { pulse = false }

                    Text(meetingService.formattedElapsed)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .contentTransition(.numericText())

                    Text(systemAudioActive ? "Mic + Audio" : "Mic")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))

                    Spacer(minLength: 4)

                    ViewThatFits(in: .horizontal) {
                        Button("Stop & Summarize") {
                            onStopAndSummarize()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .controlSize(.small)

                        Button("Finish") {
                            onStopAndSummarize()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .controlSize(.small)
                    }

                    Button {
                        if meetingService.elapsedSeconds >= 10 || !meetingService.transcript.isEmpty {
                            confirmingDiscard = true
                        } else {
                            onCancel()
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(PointerButtonStyle())
                    .help("Discard recording")
                }

                if !meetingService.liveCaption.isEmpty || !meetingService.transcript.isEmpty {
                    Button {
                        withAnimation(Theme.Motion.chrome(reduceMotion: reduceMotion)) {
                            showsTranscriptDrawer.toggle()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: showsTranscriptDrawer ? "chevron.down" : "chevron.right")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.tertiary)
                            Text(
                                meetingService.liveCaption.isEmpty
                                    ? String(localized: "Transcript (\(meetingService.transcript.segments.count) segments)")
                                    : meetingService.liveCaption
                            )
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.head)
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PointerButtonStyle())

                    if showsTranscriptDrawer {
                        Divider()
                        ScrollViewReader { proxy in
                            ScrollView {
                                let full = [meetingService.transcript.formattedText, meetingService.liveCaption]
                                    .filter { !$0.isEmpty }
                                    .joined(separator: "\n")
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(full)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .textSelection(.enabled)
                                    Color.clear
                                        .frame(height: 1)
                                        .id("transcriptBottom")
                                }
                            }
                            .frame(maxHeight: 96)
                            .onChange(of: meetingService.liveCaption) {
                                proxy.scrollTo("transcriptBottom", anchor: .bottom)
                            }
                            .onChange(of: meetingService.transcript.segments.count) {
                                proxy.scrollTo("transcriptBottom", anchor: .bottom)
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .glassSurface(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .animation(Theme.Motion.chrome(reduceMotion: reduceMotion), value: confirmingDiscard)
    }

    private func summarizingBanner(provider: AIProviderKind) -> some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)

            Text("Summarizing with \(provider.displayName)…")
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)

            Spacer(minLength: 4)

            Button("Cancel") {
                onCancel()
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .glassSurface(in: RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))
    }

    private func errorBanner(message: String) -> some View {
        HStack(alignment: isErrorExpanded ? .top : .center, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.orange)

            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.primary)
                .lineLimit(isErrorExpanded ? nil : 2)
                .textSelection(.enabled)
                .onTapGesture {
                    withAnimation(Theme.Motion.chrome(reduceMotion: reduceMotion)) {
                        isErrorExpanded.toggle()
                    }
                }

            Spacer(minLength: 4)

            switch meetingService.lastErrorKind {
            case .microphonePermission:
                Button("Microphone…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .controlSize(.small)
            case .speechPermission:
                Button("Speech…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .controlSize(.small)
            case .onDeviceModelMissing:
                Button("Dictation…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .controlSize(.small)
            case .aiUnavailable:
                Button("AI Settings…") {
                    SettingsNavigation.shared.selectedTab = .ai
                    meetingService.clearError()
                    openSettings()
                }
                .controlSize(.small)
            case .generic, nil:
                EmptyView()
            }

            Button("Dismiss") {
                meetingService.clearError()
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .glassSurface(in: RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))
    }
}

private extension MeetingService.State {
    var isRecordingState: Bool {
        if case .recording = self { return true }
        return false
    }
}
