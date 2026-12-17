import SwiftUI

struct AIPanel: View {
    let service: AIService
    let noteMarkdown: String
    let isSelection: Bool
    let onApply: (AIResult, AIApplyMode) -> Void
    let onCopy: (String) -> Void
    let onClose: () -> Void

    @AppStorage(AISettings.selectedProviderKey) private var selectedProviderRaw = ""
    @Environment(\.themeAccent) private var accent
    @Environment(\.openSettings) private var openSettings
    @State private var customPrompt = ""
    @State private var hoveredPreset: AIPreset?
    @FocusState private var isPromptFocused: Bool

    private var hasContent: Bool {
        !noteMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            switch service.state {
            case .idle:
                idleView
            case .running(let label, let provider):
                runningView(label: label, provider: provider)
            case .result(let result):
                resultView(result)
            case .error(let message):
                errorView(message)
            }
        }
        .frame(width: 380)
        .task {
            if service.statuses.values.allSatisfy({ $0 == .checking }) {
                await service.detectProviders()
            }
        }
    }

    // MARK: - Idle

    @ViewBuilder
    private var idleView: some View {
        promptField

        if service.isDetecting && service.availableProviders.isEmpty {
            Divider()
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("Detecting local AI subscriptions…")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        } else if service.availableProviders.isEmpty {
            Divider()
            noProviderView
        } else {
            SectionCaption(text: isSelection ? "Selection Actions" : "Note Actions")
            Divider()
            presetList
            Divider()
            footerBar
        }
    }

    private var promptField: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isPromptFocused ? accent : .secondary)

            TextField(
                isSelection ? "Ask AI about selection…" : "Ask AI about this note…",
                text: $customPrompt
            )
            .textFieldStyle(.plain)
            .focused($isPromptFocused)
            .disabled(!hasContent || service.availableProviders.isEmpty)
            .onSubmit(submitCustomPrompt)

            if !customPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button(action: submitCustomPrompt) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(accent)
                }
                .buttonStyle(PointerButtonStyle())
                .disabled(!hasContent || service.availableProviders.isEmpty)
                .accessibilityLabel("Run prompt")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .onAppear { isPromptFocused = true }
    }

    private var presetList: some View {
        VStack(spacing: Theme.rowSpacing) {
            ForEach(AIPreset.allCases) { preset in
                let isHovered = hoveredPreset == preset
                Button {
                    service.run(preset: preset, noteMarkdown: noteMarkdown, isSelection: isSelection)
                } label: {
                    HStack(spacing: 10) {
                        IconTile(systemName: preset.systemImage, tint: preset.tint)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(preset.title)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(hasContent ? .primary : .tertiary)
                            Text(preset.subtitle)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background {
                        RoundedRectangle(cornerRadius: Theme.rowCornerRadius, style: .continuous)
                            .fill(isHovered && hasContent ? accent.opacity(0.14) : .clear)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PointerButtonStyle())
                .disabled(!hasContent)
                .onHover { hovering in
                    hoveredPreset = hovering ? preset : (hoveredPreset == preset ? nil : hoveredPreset)
                }
            }
        }
        .padding(Theme.listPadding)
    }

    private var footerBar: some View {
        HStack(spacing: 8) {
            if let active = service.activeProvider {
                if service.availableProviders.count > 1 {
                    Menu {
                        ForEach(service.availableProviders) { provider in
                            Button {
                                selectedProviderRaw = provider.rawValue
                            } label: {
                                if provider == active {
                                    Label(provider.displayName, systemImage: "checkmark")
                                } else {
                                    Text(provider.displayName)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(.green)
                                .frame(width: 6, height: 6)
                            Text(active.shortName)
                                .font(.system(size: 11, weight: .medium))
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 8, weight: .semibold))
                        }
                        .foregroundStyle(.secondary)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                } else {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(.green)
                            .frame(width: 6, height: 6)
                        Text(active.displayName)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer()

            if !hasContent {
                Text("Write something first")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            } else {
                Text(isSelection ? "Using selection" : "Full note")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var noProviderView: some View {
        VStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 22))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.secondary)

            Text("No local AI CLI detected")
                .font(.system(size: 13, weight: .semibold))

            Text("Install Claude Code, Codex, or Gemini CLI and sign in with your subscription — no API keys needed.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)

            HStack(spacing: 8) {
                Button("AI Settings…") {
                    onClose()
                    openSettings()
                }
                .controlSize(.small)

                Button("Re-scan") {
                    Task { await service.detectProviders() }
                }
                .controlSize(.small)
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
    }

    // MARK: - Running

    private func runningView(label: String, provider: AIProviderKind) -> some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.regular)

            VStack(spacing: 3) {
                Text(label)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                Text("Running with \(provider.displayName)…")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Button("Cancel") {
                service.cancel()
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
    }

    // MARK: - Result

    private func resultView(_ result: AIResult) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    service.reset()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(PointerButtonStyle())
                .help("Back")

                Text(result.label)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer()

                Text(result.provider.shortName)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)

            Divider()

            ScrollView {
                Text(result.markdown)
                    .font(.system(size: 12))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(12)
            }
            .frame(maxHeight: 280)

            Divider()

            HStack(spacing: 6) {
                applyButton(
                    title: primaryTitle(for: result),
                    mode: result.defaultApplyMode,
                    result: result,
                    isPrimary: true
                )

                if result.defaultApplyMode != .newNote {
                    applyButton(
                        title: "New Note",
                        mode: .newNote,
                        result: result,
                        isPrimary: false
                    )
                }

                if result.defaultApplyMode != .replace {
                    applyButton(
                        title: result.isSelection ? "Replace Selection" : "Replace",
                        mode: .replace,
                        result: result,
                        isPrimary: false
                    )
                }

                Spacer(minLength: 4)

                Button {
                    onCopy(result.markdown)
                    service.reset()
                    onClose()
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 11, weight: .medium))
                }
                .controlSize(.small)
                .help("Copy Markdown")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
    }

    private func primaryTitle(for result: AIResult) -> String {
        switch result.defaultApplyMode {
        case .newNote: String(localized: "New Note")
        case .replace: result.isSelection ? String(localized: "Replace Selection") : String(localized: "Replace")
        case .insertTop: String(localized: "Insert at Top")
        case .insertBottom: String(localized: "Insert at Bottom")
        }
    }

    @ViewBuilder
    private func applyButton(
        title: String,
        mode: AIApplyMode,
        result: AIResult,
        isPrimary: Bool
    ) -> some View {
        if isPrimary {
            Button(title) {
                onApply(result, mode)
                service.reset()
                onClose()
            }
            .buttonStyle(.borderedProminent)
            .tint(accent)
            .controlSize(.small)
        } else {
            Button(title) {
                onApply(result, mode)
                service.reset()
                onClose()
            }
            .controlSize(.small)
        }
    }

    // MARK: - Error

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 20))
                .foregroundStyle(.orange)

            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .textSelection(.enabled)
                .padding(.horizontal, 12)

            HStack(spacing: 8) {
                Button("Back") {
                    service.reset()
                }
                .controlSize(.small)

                Button("AI Settings…") {
                    service.reset()
                    onClose()
                    openSettings()
                }
                .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(20)
    }

    private func submitCustomPrompt() {
        let trimmed = customPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, hasContent else { return }
        customPrompt = ""
        service.runCustom(prompt: trimmed, noteMarkdown: noteMarkdown, isSelection: isSelection)
    }
}
