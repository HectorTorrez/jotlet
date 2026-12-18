import SwiftUI

struct NotesView: View {
    let store: NotesStore
    let aiService: AIService
    let meetingService: MeetingService

    init(
        store: NotesStore,
        aiService: AIService? = nil,
        meetingService: MeetingService? = nil
    ) {
        let resolvedAI = aiService ?? AIService()
        self.store = store
        self.aiService = resolvedAI
        self.meetingService = meetingService ?? MeetingService(aiService: resolvedAI)
    }

    private enum ToastFeedback: Equatable {
        case message(String, icon: String)
        case trashedNote
        case movedNote(noteID: Note.ID, workspaceID: Workspace.ID, workspaceName: String)

        var isInteractive: Bool {
            switch self {
            case .trashedNote, .movedNote: true
            case .message: false
            }
        }
    }

    @State private var panel: NotesPanel?
    @State private var notesListedAt = Date()
    @State private var toast: ToastFeedback?
    @State private var toastTask: Task<Void, Never>?
    @State private var isHovering = false
    @State private var isWorkspaceHovering = false
    @State private var isFormatBarPinned = false
    @State private var isFormatBarDismissedForSelection = false
    @State private var titleBarHeight: CGFloat = 40
    @State private var footerHeight: CGFloat = 52
    @State private var editorWidth: CGFloat = WindowSize.defaultWidth
    @State private var isScrolled = false
    @State private var showsScrolledTitle = false
    @State private var cachedWordCount = 0
    @State private var formatController = RichTextController()
    @AppStorage("hasSeenAIReadyHint") private var hasSeenAIReadyHint = false
    @State private var aiReadyHintProvider: AIProviderKind?
    @AppStorage("fontSize") private var fontSize: Double = 14
    @AppStorage("backgroundOpacity") private var backgroundOpacity: Double = 0.75
    @AppStorage("alwaysOnTop") private var alwaysOnTop = true
    @AppStorage(Theme.accentPaletteKey) private var accentPalette: AccentPalette = Theme.defaultAccentPalette
    @AppStorage(EditorSettings.fontFamilyKey) private var fontFamily: EditorFontFamily = .inter
    @AppStorage(EditorSettings.spellCheckingKey)
    private var checksSpelling = EditorSettings.checksSpellingDefault
    @AppStorage(EditorSettings.spellingCorrectionKey)
    private var correctsSpelling = EditorSettings.correctsSpellingDefault
    @AppStorage(EditorSettings.smartQuotesKey)
    private var usesSmartQuotes = EditorSettings.smartQuotesDefault
    @AppStorage(EditorSettings.smartDashesKey)
    private var usesSmartDashes = EditorSettings.smartDashesDefault
    @AppStorage(EditorSettings.textReplacementKey)
    private var usesTextReplacement = EditorSettings.textReplacementDefault
    @AppStorage(EditorSettings.linkDetectionKey)
    private var detectsLinks = EditorSettings.detectsLinksDefault
    @AppStorage(EditorSettings.formatBarOnSelectionKey)
    private var showsFormatBarOnSelection = EditorSettings.showsFormatBarOnSelectionDefault
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.controlActiveState) private var controlActiveState
    @State private var showsAppearancePopover = false

    /// Clears the traffic lights on the leading edge of the title bar.
    private static let trafficLightsWidth: CGFloat = 86

    private var note: Note { store.selectedNote }

    private var accent: Color { accentPalette.color }

    /// Full contrast on hover or while a popover is open; calm resting state
    /// when the window is active so keyboard users never feel lost.
    private var showsControls: Bool {
        isHovering || panel != nil || showsAppearancePopover || meetingService.isRecording
    }

    private var chromeOpacity: Double {
        if showsControls { return 1.0 }
        return controlActiveState == .key ? 0.58 : 0.28
    }

    /// The formatting bar shows while text is selected (when enabled) or when
    /// pinned open from the letter button.
    private var showsFormatBar: Bool {
        isFormatBarPinned
            || (formatController.hasSelection
                && showsFormatBarOnSelection
                && !isFormatBarDismissedForSelection)
    }

    private var editorPreferences: EditorPreferences {
        EditorPreferences(
            fontFamily: fontFamily,
            checksSpelling: checksSpelling,
            correctsSpelling: correctsSpelling,
            usesSmartQuotes: usesSmartQuotes,
            usesSmartDashes: usesSmartDashes,
            usesTextReplacement: usesTextReplacement,
            detectsLinks: detectsLinks,
            showsFormatBarOnSelection: showsFormatBarOnSelection
        )
    }

    var body: some View {
        ZStack(alignment: .top) {
            NotesTextEditor(
                noteID: note.id,
                text: note.content,
                richTextData: note.richTextData,
                fontSize: fontSize,
                preferences: editorPreferences,
                accessibilityLabel: editorAccessibilityLabel,
                caretColor: accent,
                bottomInset: max(56, footerHeight + 16),
                controller: formatController,
                onTextChange: { noteID, text in
                    store.updateText(for: noteID, content: text)
                },
                onRichTextChange: { noteID, text, data in
                    store.updateRichText(for: noteID, content: text, richTextData: data)
                },
                onEscape: dismissFormatBarIfNeeded,
                onScrollOffsetChange: { offset in
                    let nextScrolled = offset > 4
                    if isScrolled != nextScrolled { isScrolled = nextScrolled }
                    let nextTitle = offset > 28
                    if showsScrolledTitle != nextTitle { showsScrolledTitle = nextTitle }
                }
            )
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(
                        colors: [isScrolled ? .clear : .black, .black],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 14)

                    Color.black

                    LinearGradient(
                        colors: [.black, .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: max(20, min(42, footerHeight * 0.55)))
                }
            }
            .overlay(alignment: .topLeading) { placeholder }
            .overlay(alignment: .bottom) { footer }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { newWidth in
                if abs(editorWidth - newWidth) > 1 {
                    editorWidth = newWidth
                }
            }
            .padding(.top, titleBarHeight)

            header
                .frame(height: titleBarHeight)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(Color.primary.opacity(isScrolled ? 0.06 : 0))
                        .frame(height: 0.5)
                        .animation(Theme.Motion.chrome(reduceMotion: reduceMotion), value: isScrolled)
                }
        }
        .ignoresSafeArea()
        .frame(minWidth: 400, minHeight: 200)
        .background {
            GlassWindowBackground(tintOpacity: reduceTransparency ? 1 : backgroundOpacity)
                .ignoresSafeArea()
        }
        .background {
            WindowChrome(
                alwaysOnTop: alwaysOnTop,
                onTitleBarHeightChange: { titleBarHeight = $0 },
                onHoverChange: { isHovering = $0 }
            )
            .ignoresSafeArea()
        }
        .onChange(of: formatController.selectionRevision) {
            isFormatBarDismissedForSelection = false
        }
        .navigationTitle(note.title)
        .focusedSceneValue(\.notesCommandHandler, NotesCommandHandler(
            perform: perform,
            showActions: { panel = .actions }
        ))
        .focusedSceneValue(\.richTextController, formatController)
        .environment(\.themeAccent, accent)
        .task {
            cachedWordCount = note.content.split(whereSeparator: \.isWhitespace).count
            await aiService.detectProviders()
            if !hasSeenAIReadyHint, let active = aiService.activeProvider {
                withAnimation(Theme.Motion.banner(reduceMotion: reduceMotion)) {
                    aiReadyHintProvider = active
                }
            }
        }
        .onChange(of: note.content) { _, newContent in
            cachedWordCount = newContent.split(whereSeparator: \.isWhitespace).count
        }
        .onChange(of: note.id) {
            cachedWordCount = note.content.split(whereSeparator: \.isWhitespace).count
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            workspaceSwitcher

            if note.isPinned {
                Button {
                    store.togglePin(note.id)
                } label: {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(accent)
                        .frame(width: 22, height: 22)
                        .background {
                            Circle()
                                .fill(accent.opacity(0.14))
                        }
                        .contentShape(Circle())
                }
                .buttonStyle(PointerButtonStyle())
                .help("Unpin Note (⌥⌘P)")
                .accessibilityLabel("Pinned note. Click to unpin")
                .transition(.opacity)
            }

            if showsScrolledTitle {
                Text(note.title)
                    .font(BundledFonts.swiftUIInter(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            Spacer(minLength: 8)

            if store.hasStorageIssue {
                Button {
                    panel = .storage
                } label: {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.orange)
                        .frame(width: 24, height: 24)
                        .contentShape(Circle())
                }
                .buttonStyle(PointerButtonStyle())
                .help("Notes storage issue")
                .accessibilityLabel("Notes storage issue")
                .popover(isPresented: isPresented(.storage), arrowEdge: .bottom) {
                    StorageIssuePanel(store: store) {
                        panel = nil
                    }
                }
            }

            actionBar
                .opacity(chromeOpacity)
                .animation(Theme.Motion.chrome(reduceMotion: reduceMotion), value: chromeOpacity)
        }
        .padding(.leading, Self.trafficLightsWidth)
        .padding(.trailing, 10)
        .animation(Theme.Motion.chrome(reduceMotion: reduceMotion), value: showsScrolledTitle)
        .animation(Theme.Motion.chrome(reduceMotion: reduceMotion), value: note.isPinned)
    }

    private var workspaceSwitcher: some View {
        Button {
            panel = .workspaces
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(accent)
                Text(store.activeWorkspace.name)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(panel == .workspaces ? -180 : 0))
                    .animation(reduceMotion ? nil : Theme.Motion.chrome, value: panel == .workspaces)
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.primary)
            .padding(.horizontal, 9)
            .frame(height: 24)
            .frame(maxWidth: 170)
            .background {
                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(isWorkspaceHovering ? 0.12 : 0.07))
            }
            .contentShape(Capsule())
        }
        .buttonStyle(PointerButtonStyle())
        .onHover { isWorkspaceHovering = $0 }
        .animation(Theme.Motion.hover, value: isWorkspaceHovering)
        .help("Workspaces (⇧⌘O)")
        .accessibilityLabel("Workspaces, \(store.activeWorkspace.name)")
        .popover(isPresented: isPresented(.workspaces), arrowEdge: .bottom) {
            WorkspacesPanel(store: store) {
                panel = nil
            }
        }
        .background {
            Color.clear
                .popover(isPresented: isPresented(.moveNote), arrowEdge: .bottom) {
                    let movingNoteID = store.selectedID
                    MoveToWorkspacePanel(
                        store: store,
                        noteID: movingNoteID,
                        sourceWorkspaceID: store.selectedWorkspaceID
                    ) { workspace in
                        panel = nil
                        confirmMoved(noteID: movingNoteID, to: workspace)
                    }
                }
        }
    }

    private var actionBar: some View {
        GlassGroup {
            HStack(spacing: 0) {
                ChromeButton(
                    systemImage: meetingService.isRecording ? "stop.circle.fill" : "waveform",
                    help: meetingService.isRecording
                        ? "Stop & Summarize Meeting (⇧⌘R)"
                        : "Record & Summarize Meeting (⇧⌘R)",
                    activeTint: meetingService.isRecording ? .red : nil
                ) {
                    toggleMeeting()
                }
                .disabled(meetingService.isSummarizing)

                ChromeButton(systemImage: "sparkles", help: "AI Assistant (⌘J)") {
                    panel = .ai
                }
                .popover(isPresented: isPresented(.ai), arrowEdge: .bottom) {
                    let selectedMarkdown = formatController.selectedMarkdown()
                    AIPanel(
                        service: aiService,
                        noteMarkdown: selectedMarkdown ?? note.markdown,
                        isSelection: selectedMarkdown != nil,
                        onApply: applyAIResult,
                        onCopy: { markdown in
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(markdown, forType: .string)
                            confirmCopy("AI output copied")
                        },
                        onClose: { panel = nil }
                    )
                }

                ChromeButton(systemImage: "command", help: "Actions (⌘K)") {
                    panel = .actions
                }
                .popover(isPresented: isPresented(.actions), arrowEdge: .bottom) {
                    ActionPanel(store: store, perform: perform)
                }

                ChromeButton(systemImage: "rectangle.stack", help: "Browse Notes (⌘P)") {
                    showNotes()
                }
                .popover(isPresented: isPresented(.notes), arrowEdge: .bottom) {
                    NotesBrowser(
                        store: store,
                        listedAt: notesListedAt,
                        onSelect: { id in
                            panel = nil
                            store.select(id)
                        },
                        onMove: { noteID, workspace in
                            confirmMoved(noteID: noteID, to: workspace)
                        },
                        onOpenTrash: {
                            openPanel(.trash, hadOpenPanel: true)
                        }
                    )
                }
                .background {
                    Color.clear
                        .popover(isPresented: isPresented(.trash), arrowEdge: .bottom) {
                            TrashPanel(store: store) {
                                panel = nil
                            }
                        }
                }

                ChromeButton(systemImage: "plus", help: "New Note (⌘N)") {
                    perform(.newNote)
                }
            }
            .padding(3)
            .glassSurface(in: Capsule())
        }
        .fixedSize()
    }

    @ViewBuilder
    private var placeholder: some View {
        if note.isEmpty {
            Text("Start writing…")
                .font(placeholderFont)
                .foregroundStyle(.secondary)
                .padding(.leading, NotesTextEditor.effectiveHorizontalInset(for: editorWidth))
                .padding(.top, NotesTextEditor.topInset)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var placeholderFont: Font {
        switch fontFamily {
        case .inter: BundledFonts.swiftUIInter(size: fontSize)
        case .system: .system(size: fontSize)
        case .serif: .system(size: fontSize, design: .serif)
        case .rounded: .system(size: fontSize, design: .rounded)
        case .monospaced: .system(size: fontSize, design: .monospaced)
        }
    }

    private var showsMeetingBanner: Bool {
        meetingService.state != .idle || meetingService.detectedMeetingApp != nil
    }

    private var footer: some View {
        VStack(spacing: 8) {
            if showsMeetingBanner {
                MeetingBannerView(
                    meetingService: meetingService,
                    onStart: { meetingService.startMeeting() },
                    onStopAndSummarize: stopAndSummarizeMeeting,
                    onCancel: { meetingService.cancelMeeting() },
                    onDismissDetected: { meetingService.dismissDetectedMeeting() }
                )
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }

            GlassGroup {
                ZStack {
                    if showsFormatBar {
                        FormatToolbar(
                            controller: formatController,
                            backgroundOpacity: $backgroundOpacity,
                            fontSize: $fontSize,
                            onDismiss: dismissFormatBar
                        )
                        .transition(.opacity)
                    } else {
                        statusPill
                            .opacity(toast != nil || aiReadyHintProvider != nil ? 1 : chromeOpacity)
                            .transition(.opacity)

                        HStack(spacing: 8) {
                            appearanceButton
                            Spacer()
                            textOptionsButton
                        }
                        .opacity(chromeOpacity)
                        .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 32)
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { newHeight in
            if abs(footerHeight - newHeight) > 1 {
                footerHeight = newHeight
            }
        }
        .animation(Theme.Motion.banner(reduceMotion: reduceMotion), value: showsMeetingBanner)
        .animation(Theme.Motion.chrome(reduceMotion: reduceMotion), value: showsFormatBar)
        .animation(Theme.Motion.chrome(reduceMotion: reduceMotion), value: chromeOpacity)
        .animation(Theme.Motion.chrome(reduceMotion: reduceMotion), value: toast)
        .animation(Theme.Motion.chrome(reduceMotion: reduceMotion), value: aiReadyHintProvider)
    }

    private var statusPill: some View {
        HStack(spacing: 6) {
            if let toast {
                switch toast {
                case .message(let text, let icon):
                    Image(systemName: icon)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(accent)
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.92).combined(with: .opacity))
                    Text(text)
                case .trashedNote:
                    Image(systemName: "trash.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    Text("Moved to Trash")
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Button("Undo") {
                        toastTask?.cancel()
                        self.toast = nil
                        store.restoreLastDeleted()
                        AccessibilityAnnouncement.post("Note restored")
                    }
                    .buttonStyle(PointerButtonStyle())
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)
                case .movedNote(let noteID, let workspaceID, let workspaceName):
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(accent)
                    Text("Moved to \(workspaceName)")
                        .lineLimit(1)
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Button("Open") {
                        toastTask?.cancel()
                        self.toast = nil
                        store.selectWorkspace(workspaceID)
                        store.select(noteID)
                        AccessibilityAnnouncement.post("Opened \(workspaceName)")
                    }
                    .buttonStyle(PointerButtonStyle())
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)
                }
            } else if let provider = aiReadyHintProvider, !showsMeetingBanner {
                Image(systemName: "sparkles")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(accent)
                Text("\(provider.shortName) ready")
                    .foregroundStyle(.primary)
                Text("·")
                    .foregroundStyle(.tertiary)
                Button("Try ⌘J") {
                    hasSeenAIReadyHint = true
                    aiReadyHintProvider = nil
                    panel = .ai
                }
                .buttonStyle(PointerButtonStyle())
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(accent)
                Button {
                    hasSeenAIReadyHint = true
                    withAnimation(Theme.Motion.chrome(reduceMotion: reduceMotion)) {
                        aiReadyHintProvider = nil
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(PointerButtonStyle())
                .accessibilityLabel("Dismiss hint")
            } else {
                if let position = notePositionLabel {
                    Text(position)
                        .foregroundStyle(.tertiary)
                    Text("·")
                        .foregroundStyle(.quaternary)
                }
                Text(wordCountLabel)
            }
        }
        .font(.system(size: 11.5, weight: .medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 11)
        .frame(height: 28)
        .glassSurface(in: Capsule())
        .allowsHitTesting(toast?.isInteractive == true || (toast == nil && aiReadyHintProvider != nil && !showsMeetingBanner))
    }

    private var notePositionLabel: String? {
        let notes = store.notesByRecency
        guard notes.count > 1,
              let index = notes.firstIndex(where: { $0.id == note.id }) else {
            return nil
        }
        return "\(index + 1)/\(notes.count)"
    }

    private var appearanceButton: some View {
        Button {
            showsAppearancePopover.toggle()
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(showsAppearancePopover ? accent : .secondary)
                .frame(width: 30, height: 30)
                .glassSurface(in: Circle(), interactive: true)
        }
        .buttonStyle(PointerButtonStyle())
        .popover(isPresented: $showsAppearancePopover, arrowEdge: .top) {
            AppearancePanel(backgroundOpacity: $backgroundOpacity, fontSize: $fontSize)
        }
        .help("Appearance")
        .accessibilityLabel("Appearance")
    }

    private var textOptionsButton: some View {
        Button {
            isFormatBarPinned = true
            isFormatBarDismissedForSelection = false
        } label: {
            Text("T")
                .font(.system(size: 13.5, weight: .medium, design: .serif))
                .foregroundStyle(.secondary)
                .frame(width: 30, height: 30)
                .glassSurface(in: Circle(), interactive: true)
        }
        .buttonStyle(PointerButtonStyle())
        .help("Format Text")
        .accessibilityLabel("Format Text")
    }

    private func dismissFormatBar() {
        isFormatBarPinned = false
        isFormatBarDismissedForSelection = true
    }

    /// Escape clears the selection and unpins the bar, but only while it is shown
    /// so the text view keeps its default Escape behavior otherwise.
    private func dismissFormatBarIfNeeded() -> Bool {
        guard showsFormatBar else { return false }
        dismissFormatBar()
        return true
    }

    private var editorAccessibilityLabel: String {
        let noteLabel = String(localized: "Note")
        return note.isEmpty ? noteLabel : "\(noteLabel), \(note.title)"
    }

    private var wordCountLabel: String {
        LocalizedCount.words(cachedWordCount)
    }

    private func showNotes() {
        notesListedAt = Date()
        panel = .notes
    }

    private func openPanel(_ target: NotesPanel, hadOpenPanel: Bool) {
        if hadOpenPanel {
            DispatchQueue.main.async {
                if target == .notes {
                    showNotes()
                } else {
                    panel = target
                }
            }
        } else if target == .notes {
            showNotes()
        } else {
            panel = target
        }
    }

    private func isPresented(_ target: NotesPanel) -> Binding<Bool> {
        Binding(
            get: { panel == target },
            set: { isShown in
                if !isShown, panel == target { panel = nil }
            }
        )
    }

    private func perform(_ action: NoteAction) {
        let hadOpenPanel = panel != nil
        panel = nil
        switch action {
        case .aiAssistant:
            hasSeenAIReadyHint = true
            aiReadyHintProvider = nil
            openPanel(.ai, hadOpenPanel: hadOpenPanel)
        case .toggleMeeting:
            toggleMeeting()
        case .newNote:
            store.createNote()
        case .duplicateNote:
            store.duplicateSelectedNote()
            showToast(.message(String(localized: "Duplicated"), icon: "doc.on.doc.fill"), announcement: "Note duplicated")
        case .moveToWorkspace:
            openPanel(.moveNote, hadOpenPanel: hadOpenPanel)
        case .switchWorkspace:
            openPanel(.workspaces, hadOpenPanel: hadOpenPanel)
        case .browseNotes:
            openPanel(.notes, hadOpenPanel: hadOpenPanel)
        case .copyNote:
            note.copyToPasteboard()
            confirmCopy("Note copied")
        case .copyAsMarkdown:
            note.copyMarkdownToPasteboard()
            showToast(.message(String(localized: "Copied Markdown"), icon: "checkmark.circle.fill"), announcement: "Note copied as Markdown")
        case .deleteNote:
            store.deleteNote(note.id)
            showToast(.trashedNote, announcement: "Note moved to trash", duration: 4.0)
        case .restoreLastDeleted:
            store.restoreLastDeleted()
            showToast(.message(String(localized: "Restored"), icon: "arrow.uturn.backward.circle.fill"), announcement: "Note restored")
        case .trash:
            openPanel(.trash, hadOpenPanel: hadOpenPanel)
        }
    }

    private func toggleMeeting() {
        if meetingService.isRecording {
            stopAndSummarizeMeeting()
        } else if !meetingService.isSummarizing {
            meetingService.startMeeting()
        }
    }

    private func stopAndSummarizeMeeting() {
        meetingService.stopAndSummarize(
            userNotes: note.markdown,
            store: store,
            fontSize: fontSize,
            fontFamily: fontFamily
        )
    }

    private func applyAIResult(_ result: AIResult, mode: AIApplyMode) {
        let attributed = MarkdownImporter.attributedString(
            from: result.markdown,
            fontSize: fontSize,
            family: fontFamily
        )

        switch mode {
        case .newNote:
            let richTextData = RichTextCoding.data(from: attributed)
            store.createNote(content: attributed.string, richTextData: richTextData)
            AccessibilityAnnouncement.post("Created note from AI result")
        case .replace:
            if result.isSelection {
                formatController.replaceSelection(with: attributed, actionName: result.label)
            } else {
                formatController.replaceContent(with: attributed, actionName: result.label)
            }
            AccessibilityAnnouncement.post("Note updated with AI result")
        case .insertTop:
            formatController.insertAtTop(attributed, actionName: result.label)
            AccessibilityAnnouncement.post("Inserted AI result at top")
        case .insertBottom:
            formatController.insertAtBottom(attributed, actionName: result.label)
            AccessibilityAnnouncement.post("Inserted AI result at bottom")
        }
    }

    private func confirmCopy(_ announcement: String) {
        showToast(.message(String(localized: "Copied"), icon: "checkmark.circle.fill"), announcement: announcement)
    }

    private func confirmMoved(noteID: Note.ID, to workspace: Workspace) {
        showToast(
            .movedNote(noteID: noteID, workspaceID: workspace.id, workspaceName: workspace.name),
            announcement: "Note moved to \(workspace.name)",
            duration: 3.5
        )
    }

    private func showToast(
        _ feedback: ToastFeedback,
        announcement: String,
        duration: TimeInterval = 1.4
    ) {
        AccessibilityAnnouncement.post(announcement)
        toastTask?.cancel()
        toast = feedback
        toastTask = Task {
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            toast = nil
        }
    }
}

private struct ChromeButton: View {
    let systemImage: String
    let help: String
    var activeTint: Color? = nil
    let action: () -> Void

    @Environment(\.themeAccent) private var accent
    @State private var isHovering = false

    private var foregroundColor: Color {
        if let activeTint { return activeTint }
        return isHovering ? .primary : .secondary
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(foregroundColor)
                .frame(width: 28, height: 24)
                .background {
                    Capsule(style: .continuous)
                        .fill(
                            activeTint != nil
                                ? activeTint!.opacity(isHovering ? 0.22 : 0.14)
                                : (isHovering ? Color.primary.opacity(0.09) : .clear)
                        )
                }
                .contentShape(Capsule())
        }
        .buttonStyle(PointerButtonStyle())
        .onHover { isHovering = $0 }
        .animation(Theme.Motion.hover, value: isHovering)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Lets neighbouring glass shapes blend into each other on macOS 26+.
private struct GlassGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: 12) { content }
        } else {
            content
        }
    }
}

#Preview {
    NotesView(store: NotesStore())
        .frame(width: 420, height: 480)
}
