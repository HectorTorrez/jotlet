import SwiftUI

struct AIPanel: View {
    let service: AIService
    let noteMarkdown: String
    let isSelection: Bool
    let onApply: (AIResult, AIApplyMode) -> Void
    let onCopy: (String) -> Void
    let onClose: () -> Void

    @AppStorage(AISettings.selectedProviderKey) private var selectedProviderRaw = ""
    @AppStorage(Theme.accentPaletteKey) private var accentPalette: AccentPalette = Theme.defaultAccentPalette
    @Environment(\.themeAccent) private var accent
    @Environment(\.openSettings) private var openSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var customPrompt = ""
    @State private var highlightedPreset: AIPreset? = AIPreset.allCases.first
    @State private var hoveredPreset: AIPreset?
    @State private var showsRawMarkdown = false
    @State private var copiedResult = false
    @FocusState private var isPromptFocused: Bool

    private var hasContent: Bool {
        !noteMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var prominentTint: Color {
        accentPalette.prominentTint
    }

    var body: some View {
        VStack(spacing: 0) {
            switch service.state {
            case .idle:
                idleView
            case .running(let label, let provider, let startedAt):
                runningView(label: label, provider: provider, startedAt: startedAt)
            case .result(let result):
                resultView(result)
            case .error(let message):
                errorView(message)
            }
        }
        .frame(width: 400)
        .animation(Theme.Motion.chrome(reduceMotion: reduceMotion), value: service.state)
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
                Text("Checking local AI subscriptions…")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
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
            .onSubmit(handleSubmit)
            .onKeyPress(.downArrow) {
                guard customPrompt.isEmpty else { return .ignored }
                moveHighlight(by: 1)
                return .handled
            }
            .onKeyPress(.upArrow) {
                guard customPrompt.isEmpty else { return .ignored }
                moveHighlight(by: -1)
                return .handled
            }

            if !customPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button {
                    customPrompt = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(PointerButtonStyle())
                .accessibilityLabel("Clear prompt")

                Button(action: submitCustomPrompt) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(prominentTint)
                }
                .buttonStyle(PointerButtonStyle())
                .disabled(!hasContent || service.availableProviders.isEmpty)
                .accessibilityLabel("Run prompt")
            } else {
                Text(isSelection ? "Selection" : "Note")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background {
            RoundedRectangle(cornerRadius: Theme.fieldCornerRadius, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        }
        .overlay {
            RoundedRectangle(cornerRadius: Theme.fieldCornerRadius, style: .continuous)
                .strokeBorder(
                    isPromptFocused ? accent.opacity(0.55) : Color.primary.opacity(0.06),
                    lineWidth: isPromptFocused ? 1.25 : 0.5
                )
        }
        .padding(10)
        .onAppear {
            isPromptFocused = true
            if highlightedPreset == nil {
                highlightedPreset = AIPreset.allCases.first
            }
        }
    }

    private var presetList: some View {
        VStack(spacing: Theme.rowSpacing) {
            ForEach(AIPreset.allCases) { preset in
                let isSelected = customPrompt.isEmpty && highlightedPreset == preset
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
                            .fill(
                                hasContent
                                    ? (isSelected ? accent.opacity(0.18) : (isHovered ? accent.opacity(0.09) : .clear))
                                    : .clear
                            )
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PointerButtonStyle())
                .disabled(!hasContent)
                .onHover { hovering in
                    hoveredPreset = hovering ? preset : (hoveredPreset == preset ? nil : hoveredPreset)
                    if hovering {
                        highlightedPreset = preset
                    }
                }
            }
        }
        .padding(Theme.listPadding)
    }

    private var footerBar: some View {
        HStack(spacing: 10) {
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
                        Divider()
                        Button("Manage Agents…") {
                            openAISettings()
                        }
                    } label: {
                        HStack(spacing: 5) {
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
                    Button(action: openAISettings) {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(.green)
                                .frame(width: 6, height: 6)
                            Text(active.displayName)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(PointerButtonStyle())
                    .help("Configure AI agents")
                }
            }

            Spacer()

            if !hasContent {
                Text("Write something first")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            } else {
                HStack(spacing: 8) {
                    keyHint("↑↓", "Select")
                    keyHint("↵", "Run")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func keyHint(_ keys: String, _ label: String) -> some View {
        HStack(spacing: 4) {
            Text(keys)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.primary.opacity(0.07)))
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        }
    }

    private var noProviderView: some View {
        VStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 22))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.secondary)

            if let signedOut = service.signedOutProviders.first {
                Text("\(signedOut.displayName) isn’t signed in")
                    .font(.system(size: 13, weight: .semibold))

                Text("Sign in with your subscription to use AI actions right inside Jotlet.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)

                HStack(spacing: 8) {
                    Button("Sign In to \(signedOut.shortName)") {
                        service.signIn(provider: signedOut)
                        onClose()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(prominentTint)
                    .controlSize(.small)

                    Button("AI Settings…", action: openAISettings)
                        .controlSize(.small)
                }
            } else {
                Text("No active AI agent")
                    .font(.system(size: 13, weight: .semibold))

                Text("Enable or install Claude Code, Codex, or Gemini CLI in Settings — no API keys needed.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)

                HStack(spacing: 8) {
                    Button("AI Settings…", action: openAISettings)
                        .buttonStyle(.borderedProminent)
                        .tint(prominentTint)
                        .controlSize(.small)

                    Button("Re-scan") {
                        Task { await service.detectProviders() }
                    }
                    .controlSize(.small)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }

    // MARK: - Running

    private func runningView(label: String, provider: AIProviderKind, startedAt: Date) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)

                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)

                    TimelineView(.periodic(from: startedAt, by: 1)) { context in
                        let seconds = max(0, Int(context.date.timeIntervalSince(startedAt)))
                        Text("Running with \(provider.displayName) · \(seconds)s")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .contentTransition(.numericText())
                    }
                }

                Spacer(minLength: 4)

                Button("Cancel") {
                    service.cancel()
                }
                .controlSize(.small)
            }

            if !service.streamingOutput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Divider()
                ScrollView {
                    Text(service.streamingOutput)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 160)
            }
        }
        .frame(maxWidth: .infinity, minHeight: service.streamingOutput.isEmpty ? 120 : 220)
        .padding(16)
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

                Spacer(minLength: 4)

                Button {
                    showsRawMarkdown.toggle()
                } label: {
                    Text(showsRawMarkdown ? "Preview" : "Raw")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))
                }
                .buttonStyle(PointerButtonStyle())
                .help(showsRawMarkdown ? "Show formatted preview" : "Show raw Markdown")

                if service.canRetry {
                    Button {
                        service.retryLastRequest()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(PointerButtonStyle())
                    .help("Regenerate")
                }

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
                Group {
                    if showsRawMarkdown {
                        Text(result.markdown)
                            .font(.system(size: 11.5, design: .monospaced))
                    } else {
                        Text(renderedMarkdown(result.markdown))
                            .font(.system(size: 12.5))
                            .lineSpacing(3)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .padding(12)
            }
            .frame(minHeight: 140, maxHeight: 290)

            Divider()

            HStack(spacing: 8) {
                Button(primaryTitle(for: result)) {
                    apply(result, mode: result.defaultApplyMode)
                }
                .buttonStyle(.borderedProminent)
                .tint(prominentTint)
                .controlSize(.small)
                .keyboardShortcut(.defaultAction)

                Menu {
                    Button("New Note") { apply(result, mode: .newNote) }
                    Button(result.isSelection ? "Replace Selection" : "Replace Note") {
                        apply(result, mode: .replace)
                    }
                    Divider()
                    Button("Insert at Top") { apply(result, mode: .insertTop) }
                    Button("Insert at Bottom") { apply(result, mode: .insertBottom) }
                } label: {
                    Text("More")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .controlSize(.small)
                .fixedSize()

                Spacer(minLength: 4)

                Button {
                    onCopy(result.markdown)
                    copiedResult = true
                    Task {
                        try? await Task.sleep(for: .milliseconds(900))
                        copiedResult = false
                        service.reset()
                        onClose()
                    }
                } label: {
                    Label(
                        copiedResult ? "Copied" : "Copy",
                        systemImage: copiedResult ? "checkmark" : "doc.on.doc"
                    )
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                }
                .animation(Theme.Motion.chrome(reduceMotion: reduceMotion), value: copiedResult)
                .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
    }

    private func renderedMarkdown(_ source: String) -> AttributedString {
        let nsAttributed = MarkdownImporter.attributedString(
            from: source,
            fontSize: 12.5,
            family: .system
        )
        return (try? AttributedString(nsAttributed, including: \.appKit)) ?? AttributedString(source)
    }

    private func primaryTitle(for result: AIResult) -> String {
        switch result.defaultApplyMode {
        case .newNote: String(localized: "Create Note")
        case .replace: result.isSelection ? String(localized: "Replace Selection") : String(localized: "Replace Note")
        case .insertTop: String(localized: "Insert at Top")
        case .insertBottom: String(localized: "Insert at Bottom")
        }
    }

    private func apply(_ result: AIResult, mode: AIApplyMode) {
        customPrompt = ""
        onApply(result, mode)
        service.reset()
        onClose()
    }

    // MARK: - Error

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 22))
                .foregroundStyle(.orange)

            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .textSelection(.enabled)
                .padding(.horizontal, 16)

            HStack(spacing: 8) {
                Button("Back") {
                    service.reset()
                }
                .controlSize(.small)

                if service.canRetry {
                    Button("Try Again") {
                        service.retryLastRequest()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(prominentTint)
                    .controlSize(.small)
                }

                Button("AI Settings…", action: openAISettings)
                    .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 170)
        .padding(20)
    }

    // MARK: - Actions

    private func handleSubmit() {
        let trimmed = customPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            submitCustomPrompt()
        } else if let preset = highlightedPreset, hasContent {
            service.run(preset: preset, noteMarkdown: noteMarkdown, isSelection: isSelection)
        }
    }

    private func submitCustomPrompt() {
        let trimmed = customPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, hasContent else { return }
        service.runCustom(prompt: trimmed, noteMarkdown: noteMarkdown, isSelection: isSelection)
    }

    private func moveHighlight(by delta: Int) {
        let presets = AIPreset.allCases
        guard !presets.isEmpty else { return }
        guard let current = highlightedPreset, let index = presets.firstIndex(of: current) else {
            highlightedPreset = presets.first
            return
        }
        highlightedPreset = presets[(index + delta + presets.count) % presets.count]
    }

    private func openAISettings() {
        SettingsNavigation.shared.selectedTab = .ai
        onClose()
        openSettings()
    }
}
