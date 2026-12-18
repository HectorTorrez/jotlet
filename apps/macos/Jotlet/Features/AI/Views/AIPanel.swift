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
            if customPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                SectionCaption(text: isSelection ? "Selection Actions" : "Note Actions")
                Divider()
                presetList
            }
            Divider()
            footerBar
        }
    }

    private var promptPlaceholder: String {
        if isSelection { return String(localized: "Ask AI about selection…") }
        return hasContent
            ? String(localized: "Ask AI about this note…")
            : String(localized: "Draft a new note with AI…")
    }

    private var promptField: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isPromptFocused ? accent : .secondary)

            TextField(promptPlaceholder, text: $customPrompt)
                .textFieldStyle(.plain)
                .focused($isPromptFocused)
                .disabled(service.availableProviders.isEmpty)
                .onSubmit(handleSubmit)
                .onKeyPress(.downArrow) {
                    guard customPrompt.isEmpty, hasContent else { return .ignored }
                    moveHighlight(by: 1)
                    return .handled
                }
                .onKeyPress(.upArrow) {
                    guard customPrompt.isEmpty, hasContent else { return .ignored }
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
                .disabled(service.availableProviders.isEmpty)
                .accessibilityLabel("Run prompt")
            } else {
                Text(isSelection ? "Selection" : (hasContent ? "Note" : "Draft"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background {
            RoundedRectangle(cornerRadius: Theme.fieldCornerRadius, style: .continuous)
                .fill(Color.primary.opacity(0.055))
        }
        .overlay {
            RoundedRectangle(cornerRadius: Theme.fieldCornerRadius, style: .continuous)
                .strokeBorder(accent.opacity(isPromptFocused ? 0.5 : 0), lineWidth: 1)
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, customPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 6 : 10)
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
                        IconTile(
                            systemName: preset.systemImage,
                            tint: (hasContent && (isSelected || isHovered)) ? accent : .secondary
                        )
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
                                    ? (isSelected ? accent.opacity(0.15) : (isHovered ? Color.primary.opacity(0.05) : .clear))
                                    : .clear
                            )
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PointerButtonStyle())
                .disabled(!hasContent)
                .onHover { hovering in
                    hoveredPreset = hovering ? preset : (hoveredPreset == preset ? nil : hoveredPreset)
                    if hovering && hasContent {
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

            if !customPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                KeyHintItem(keys: ["↵"], label: String(localized: "Run"))
            } else if !hasContent {
                Text("Type a prompt above to draft")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            } else {
                HStack(spacing: 10) {
                    KeyHintItem(keys: ["↑", "↓"], label: String(localized: "Select"))
                    KeyHintItem(keys: ["↵"], label: String(localized: "Run"))
                }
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
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(service.streamingOutput)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Color.clear
                                .frame(height: 1)
                                .id("streamBottom")
                        }
                    }
                    .frame(maxHeight: 160)
                    .onChange(of: service.streamingOutput) {
                        proxy.scrollTo("streamBottom", anchor: .bottom)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 160)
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
                        try? await Task.sleep(for: .seconds(1.4))
                        copiedResult = false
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
        guard !trimmed.isEmpty, !service.availableProviders.isEmpty else { return }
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
