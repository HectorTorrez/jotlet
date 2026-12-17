import SwiftUI

struct AISettingsView: View {
    @AppStorage(AISettings.selectedProviderKey) private var selectedProviderRaw = ""
    @AppStorage(MeetingSettings.autoDetectKey) private var autoDetectMeetings = MeetingSettings.autoDetectDefault
    @AppStorage(MeetingSettings.captureSystemAudioKey) private var captureSystemAudio = MeetingSettings.captureSystemAudioDefault
    @AppStorage(MeetingSettings.localeIdentifierKey) private var meetingLocale = ""
    @AppStorage(MeetingSettings.includeTranscriptKey) private var includeTranscript = MeetingSettings.includeTranscriptDefault
    @State private var service = AIService()

    var body: some View {
        Form {
            Section {
                Picker("Default provider", selection: $selectedProviderRaw) {
                    Text("Automatic (first available)").tag("")
                    ForEach(AIProviderKind.allCases) { provider in
                        let available = service.statuses[provider]?.isAvailable == true
                        Text(available ? provider.displayName : "\(provider.displayName) (Not installed)")
                            .tag(provider.rawValue)
                    }
                }
                .pickerStyle(.menu)

                HStack {
                    Text("Uses your existing local CLI subscriptions — no API keys required.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        Task { await service.detectProviders() }
                    } label: {
                        if service.isDetecting {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Text("Re-scan")
                        }
                    }
                    .controlSize(.small)
                    .disabled(service.isDetecting)
                }
            } header: {
                Text("Provider")
            }

            Section("Local Subscription CLIs") {
                ForEach(AIProviderKind.allCases) { provider in
                    ProviderRow(
                        provider: provider,
                        status: service.statuses[provider] ?? .checking,
                        onPathChanged: {
                            Task { await service.detectProviders() }
                        }
                    )
                }
            }

            Section("Meeting Summaries") {
                Toggle("Detect active calls automatically", isOn: $autoDetectMeetings)
                Toggle("Capture system audio (other participants)", isOn: $captureSystemAudio)
                Picker("Transcription language", selection: $meetingLocale) {
                    ForEach(MeetingLocaleOption.allCases) { option in
                        Text(option.title).tag(option.rawValue)
                    }
                }
                .pickerStyle(.menu)
                Toggle("Append raw transcript below summary", isOn: $includeTranscript)
            }
        }
        .formStyle(.grouped)
        .task {
            await service.detectProviders()
        }
    }
}

private struct ProviderRow: View {
    let provider: AIProviderKind
    let status: AIProviderStatus
    let onPathChanged: () -> Void

    @State private var isExpanded = false
    @AppStorage private var customPath: String
    @AppStorage private var model: String

    init(
        provider: AIProviderKind,
        status: AIProviderStatus,
        onPathChanged: @escaping () -> Void
    ) {
        self.provider = provider
        self.status = status
        self.onPathChanged = onPathChanged
        self._customPath = AppStorage(wrappedValue: "", provider.customPathKey)
        self._model = AppStorage(wrappedValue: "", provider.modelKey)
    }

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 8) {
                LabeledContent("Model") {
                    TextField("Default (\(provider.modelPlaceholder))", text: $model)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 200)
                }
                LabeledContent("CLI Path") {
                    TextField("Auto-detect (\(provider.binaryName))", text: $customPath)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 200)
                        .onSubmit(onPathChanged)
                }
                if case .available(let resolved) = status {
                    Text(resolved)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                } else if case .notInstalled = status {
                    Text("Sign in via Terminal with `\(provider.signInCommand)` after installing.")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.top, 4)
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(provider.displayName)
                        .font(.system(size: 13, weight: .medium))
                    Text(provider.subscriptionHint)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                statusBadge
            }
        }
    }

    @ViewBuilder
    private var statusBadge: some View {
        switch status {
        case .checking:
            ProgressView()
                .controlSize(.small)
        case .available:
            Label("Ready", systemImage: "checkmark.circle.fill")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.green)
        case .notInstalled:
            Text("Not found")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        }
    }
}
