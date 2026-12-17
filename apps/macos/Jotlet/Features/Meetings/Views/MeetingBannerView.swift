import SwiftUI

struct MeetingBannerView: View {
    let meetingService: MeetingService
    let onStart: () -> Void
    let onStopAndSummarize: () -> Void
    let onCancel: () -> Void
    let onDismissDetected: () -> Void

    @Environment(\.themeAccent) private var accent
    @State private var pulse = false

    var body: some View {
        Group {
            switch meetingService.state {
            case .idle:
                if let appName = meetingService.detectedMeetingApp {
                    detectedBanner(appName: appName)
                }
            case .recording(_, let systemAudioActive):
                recordingBanner(systemAudioActive: systemAudioActive)
            case .summarizing(let provider):
                summarizingBanner(provider: provider)
            case .error(let message):
                errorBanner(message: message)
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

            Spacer(minLength: 4)

            Button("Record & Summarize") {
                onStart()
            }
            .buttonStyle(.borderedProminent)
            .tint(accent)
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
        .bannerSurface()
    }

    private func recordingBanner(systemAudioActive: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Circle()
                    .fill(.red)
                    .frame(width: 8, height: 8)
                    .opacity(pulse ? 0.35 : 1)
                    .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: pulse)
                    .onAppear { pulse = true }
                    .onDisappear { pulse = false }

                Text(meetingService.formattedElapsed)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .contentTransition(.numericText())

                Text(systemAudioActive ? "Mic + Audio" : "Mic only")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))

                Spacer(minLength: 4)

                Button("Stop & Summarize") {
                    onStopAndSummarize()
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .controlSize(.small)

                Button(action: onCancel) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(PointerButtonStyle())
                .help("Cancel recording")
            }

            if !meetingService.liveCaption.isEmpty {
                Text(meetingService.liveCaption)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .bannerSurface()
    }

    private func summarizingBanner(provider: AIProviderKind) -> some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)

            Text("Summarizing meeting with \(provider.displayName)…")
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
        .bannerSurface()
    }

    private func errorBanner(message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.orange)

            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.primary)
                .lineLimit(2)

            Spacer(minLength: 4)

            Button("Dismiss") {
                meetingService.clearError()
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .bannerSurface()
    }
}

private extension View {
    @ViewBuilder
    func bannerSurface() -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        if #available(macOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
                .overlay(shape.stroke(.separator, lineWidth: 0.5))
        }
    }
}
