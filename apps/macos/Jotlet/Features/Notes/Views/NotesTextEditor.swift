import AppKit
import SwiftUI

struct NotesTextEditor: NSViewRepresentable {
    var noteID: Note.ID
    var text: String
    var richTextData: Data?
    var fontSize: CGFloat
    var preferences: EditorPreferences
    var accessibilityLabel: String
    var caretColor: Color
    var bottomInset: CGFloat = 52
    var controller: RichTextController
    var onTextChange: (Note.ID, String) -> Void
    var onRichTextChange: (Note.ID, String, Data?) -> Void
    /// Handles Escape while the editor is focused. Return `true` to consume the
    /// key, or `false` to let the text view's default behavior run.
    var onEscape: () -> Bool
    var onScrollOffsetChange: ((CGFloat) -> Void)? = nil

    nonisolated static let horizontalInset: CGFloat = 24
    nonisolated static let maxReadingWidth: CGFloat = 680
    nonisolated static let topInset: CGFloat = 8
    nonisolated static let lineSpacing: CGFloat = 5.5

    nonisolated static func effectiveHorizontalInset(for containerWidth: CGFloat) -> CGFloat {
        max(horizontalInset, floor((containerWidth - maxReadingWidth) / 2))
    }

    nonisolated static func baseAttributes(
        fontSize: CGFloat,
        family: EditorFontFamily = .inter
    ) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = lineSpacing
        return [
            .font: family.font(size: fontSize, bold: false),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: style,
        ]
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: bottomInset, right: 0)
        scrollView.contentView.postsBoundsChangedNotifications = true
        context.coordinator.observeScroll(of: scrollView.contentView)

        let textView = NotesTextView(frame: .zero)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        scrollView.documentView = textView

        textView.delegate = context.coordinator
        textView.isRichText = true
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.drawsBackground = false
        textView.focusRingType = .none
        textView.textContainerInset = NSSize(width: Self.horizontalInset, height: Self.topInset)
        textView.textContainer?.lineFragmentPadding = 0
        textView.isAutomaticDataDetectionEnabled = false
        let nsAccent = NSColor(caretColor)
        textView.insertionPointColor = nsAccent
        textView.linkTextAttributes = [
            .foregroundColor: nsAccent,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .underlineColor: nsAccent.withAlphaComponent(0.55),
            .cursor: NSCursor.pointingHand,
        ]
        textView.setAccessibilityLabel(accessibilityLabel)

        textView.onCancel = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onEscape() ?? false
        }

        textView.baseFontSize = fontSize
        textView.fontFamily = preferences.fontFamily
        textView.richTextController = controller
        context.coordinator.textView = textView
        applyPreferences(to: textView)
        context.coordinator.noteID = noteID
        textView.activeUndoManager = context.coordinator.noteUndoManager(for: noteID)
        context.coordinator.appliedFontSize = fontSize
        context.coordinator.appliedFontFamily = preferences.fontFamily
        controller.baseFontSize = fontSize
        controller.fontFamily = preferences.fontFamily
        controller.attach(textView)
        context.coordinator.loadContent(into: textView)
        controller.restyleFonts()
        controller.refresh()

        DispatchQueue.main.async {
            textView.window?.makeFirstResponder(textView)
        }

        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NotesTextView else { return }
        let coordinator = context.coordinator
        coordinator.parent = self

        if abs(scrollView.contentInsets.bottom - bottomInset) > 0.5 {
            scrollView.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: bottomInset, right: 0)
        }

        if coordinator.appliedCaretColor != caretColor {
            coordinator.appliedCaretColor = caretColor
            let nsAccent = NSColor(caretColor)
            textView.insertionPointColor = nsAccent
            textView.linkTextAttributes = [
                .foregroundColor: nsAccent,
                .underlineStyle: NSUnderlineStyle.single.rawValue,
                .underlineColor: nsAccent.withAlphaComponent(0.55),
                .cursor: NSCursor.pointingHand,
            ]
        }
        if coordinator.appliedAccessibilityLabel != accessibilityLabel {
            coordinator.appliedAccessibilityLabel = accessibilityLabel
            textView.setAccessibilityLabel(accessibilityLabel)
        }
        if coordinator.appliedPreferences != preferences {
            coordinator.appliedPreferences = preferences
            applyPreferences(to: textView)
        }
        textView.baseFontSize = fontSize
        textView.fontFamily = preferences.fontFamily
        textView.richTextController = controller
        controller.baseFontSize = fontSize
        controller.fontFamily = preferences.fontFamily

        if coordinator.noteID != noteID {
            if let previousID = coordinator.noteID {
                coordinator.saveViewState(
                    for: previousID,
                    selection: textView.selectedRange(),
                    scrollY: max(0, scrollView.contentView.bounds.origin.y)
                )
            }
            coordinator.flushArchiveNow(deferringStoreUpdate: true)
            coordinator.noteID = noteID
            coordinator.appliedFontSize = fontSize
            coordinator.appliedFontFamily = preferences.fontFamily
            textView.pendingParagraphStyle = nil
            textView.activeUndoManager = coordinator.noteUndoManager(for: noteID)
            coordinator.loadContent(into: textView)
            controller.restyleFonts()

            let length = (textView.string as NSString).length
            if let saved = coordinator.viewState(for: noteID) {
                let loc = min(saved.selection.location, length)
                let len = min(saved.selection.length, max(0, length - loc))
                textView.setSelectedRange(NSRange(location: loc, length: len))
                scrollView.contentView.scroll(to: NSPoint(x: 0, y: saved.scrollY))
                scrollView.reflectScrolledClipView(scrollView.contentView)
                onScrollOffsetChange?(saved.scrollY)
            } else {
                textView.setSelectedRange(NSRange(location: 0, length: 0))
                textView.scrollToBeginningOfDocument(nil)
                onScrollOffsetChange?(0)
            }
            textView.window?.makeFirstResponder(textView)
            controller.selectionDidChange()
        } else if coordinator.appliedFontSize != fontSize
            || coordinator.appliedFontFamily != preferences.fontFamily {
            coordinator.appliedFontSize = fontSize
            coordinator.appliedFontFamily = preferences.fontFamily
            controller.restyleFonts()
        }
    }

    private func applyPreferences(to textView: NSTextView) {
        textView.isContinuousSpellCheckingEnabled = preferences.checksSpelling
        textView.isAutomaticSpellingCorrectionEnabled = preferences.correctsSpelling
        textView.isAutomaticQuoteSubstitutionEnabled = preferences.usesSmartQuotes
        textView.isAutomaticDashSubstitutionEnabled = preferences.usesSmartDashes
        textView.isAutomaticTextReplacementEnabled = preferences.usesTextReplacement
        textView.isAutomaticLinkDetectionEnabled = preferences.detectsLinks
    }

    static func dismantleNSView(_ scrollView: NSScrollView, coordinator: Coordinator) {
        coordinator.flushArchiveNow()
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NotesTextEditor
        var noteID: Note.ID?
        var appliedFontSize: CGFloat = 0
        var appliedFontFamily: EditorFontFamily = .inter
        var appliedCaretColor: Color?
        var appliedAccessibilityLabel: String?
        var appliedPreferences: EditorPreferences?
        weak var textView: NSTextView?

        private var archiveTask: Task<Void, Never>?
        private var undoManagers: [Note.ID: UndoManager] = [:]
        private var undoManagerOrder: [Note.ID] = []
        private let maxUndoManagers = 10
        private var viewStates: [Note.ID: (selection: NSRange, scrollY: CGFloat)] = [:]
        nonisolated(unsafe) private var terminationObserver: NSObjectProtocol?
        nonisolated(unsafe) private var scrollObserver: NSObjectProtocol?

        func saveViewState(for id: Note.ID, selection: NSRange, scrollY: CGFloat) {
            viewStates[id] = (selection, scrollY)
        }

        func viewState(for id: Note.ID) -> (selection: NSRange, scrollY: CGFloat)? {
            viewStates[id]
        }

        func noteUndoManager(for id: Note.ID) -> UndoManager {
            if let existing = undoManagers[id] {
                undoManagerOrder.removeAll { $0 == id }
                undoManagerOrder.append(id)
                return existing
            }
            let manager = UndoManager()
            undoManagers[id] = manager
            undoManagerOrder.append(id)
            while undoManagerOrder.count > maxUndoManagers {
                let evicted = undoManagerOrder.removeFirst()
                undoManagers.removeValue(forKey: evicted)
            }
            return manager
        }

        func observeScroll(of clipView: NSClipView) {
            if let scrollObserver {
                NotificationCenter.default.removeObserver(scrollObserver)
            }
            scrollObserver = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification,
                object: clipView,
                queue: .main
            ) { [weak self, weak clipView] _ in
                MainActor.assumeIsolated {
                    guard let self, let clipView else { return }
                    self.parent.onScrollOffsetChange?(max(0, clipView.bounds.origin.y))
                }
            }
        }

        init(_ parent: NotesTextEditor) {
            self.parent = parent
            super.init()

            terminationObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.willTerminateNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.flushArchiveNow()
                }
            }
        }

        deinit {
            archiveTask?.cancel()
            if let terminationObserver {
                NotificationCenter.default.removeObserver(terminationObserver)
            }
            if let scrollObserver {
                NotificationCenter.default.removeObserver(scrollObserver)
            }
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.controller.refresh()
            if let noteID {
                parent.onTextChange(noteID, textView.string)
            }
            scheduleArchive(from: textView)
        }

        /// Rich text is archived after a short pause instead of on every
        /// keystroke. The plain text is still saved immediately.
        private func scheduleArchive(from textView: NSTextView) {
            archiveTask?.cancel()
            archiveTask = Task { [weak self, weak textView] in
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled, let self, let textView else { return }
                self.archiveNow(textView)
            }
        }

        private func archiveNow(_ textView: NSTextView) {
            archiveTask?.cancel()
            archiveTask = nil
            guard let noteID,
                  let data = RichTextCoding.data(from: textView.attributedString()) else {
                return
            }
            parent.onRichTextChange(noteID, textView.string, data)
        }

        func flushArchiveNow(deferringStoreUpdate: Bool = false) {
            guard let textView, let noteID,
                  let data = RichTextCoding.data(from: textView.attributedString()) else {
                return
            }

            archiveTask?.cancel()
            archiveTask = nil

            let content = textView.string
            if deferringStoreUpdate {
                DispatchQueue.main.async { [weak self] in
                    MainActor.assumeIsolated {
                        self?.parent.onRichTextChange(noteID, content, data)
                    }
                }
            } else {
                parent.onRichTextChange(noteID, content, data)
            }
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard notification.object is NSTextView else { return }
            parent.controller.selectionDidChange()
        }

        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            // Require ⌘+click to open links so plain clicks place the caret inside link text for editing.
            let isCommandClick = NSApp.currentEvent?.modifierFlags.contains(.command) ?? false
            guard isCommandClick else {
                textView.setSelectedRange(NSRange(location: charIndex, length: 0))
                return true
            }
            let url: URL?
            switch link {
            case let value as URL:
                url = value
            case let value as String:
                url = URL(string: value)
            default:
                url = nil
            }
            guard let url, RichTextLink.isAllowed(url) else { return false }
            NSWorkspace.shared.open(url)
            return true
        }

        /// Replaces the text view's contents with the note's stored rich text, or plain
        /// text rendered with the current base typography when there is none.
        func loadContent(into textView: NSTextView) {
            if let data = parent.richTextData,
               let attributed = RichTextCoding.attributedString(from: data),
               attributed.length > 0 {
                textView.textStorage?.setAttributedString(attributed)
            } else {
                textView.string = parent.text
                applyBaseTypography(to: textView)
            }
            textView.typingAttributes = baseAttributes
        }

        private var baseAttributes: [NSAttributedString.Key: Any] {
            NotesTextEditor.baseAttributes(
                fontSize: parent.fontSize,
                family: parent.preferences.fontFamily
            )
        }

        private func applyBaseTypography(to textView: NSTextView) {
            textView.defaultParagraphStyle = baseAttributes[.paragraphStyle] as? NSParagraphStyle
            let range = NSRange(location: 0, length: (textView.string as NSString).length)
            if range.length > 0 {
                textView.textStorage?.setAttributes(baseAttributes, range: range)
            }
        }
    }
}

/// Editor text view that lets Escape dismiss the floating formatting bar by
/// clearing the current selection, and sanitizes external rich text before it
/// reaches the document.
final class NotesTextView: NSTextView {
    var onCancel: (() -> Bool)?
    weak var richTextController: RichTextController?
    var activeUndoManager: UndoManager?
    var baseFontSize: CGFloat = 14
    var fontFamily: EditorFontFamily = .inter
    /// Paragraph style chosen for an empty note, applied once text is typed.
    var pendingParagraphStyle: NSParagraphStyle?

    override var undoManager: UndoManager? {
        activeUndoManager ?? super.undoManager
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        let targetInset = NotesTextEditor.effectiveHorizontalInset(for: newSize.width)
        if abs(textContainerInset.width - targetInset) > 0.5 {
            textContainerInset = NSSize(width: targetInset, height: NotesTextEditor.topInset)
        }
    }

    override func cancelOperation(_ sender: Any?) {
        if onCancel?() == true { return }
        super.cancelOperation(sender)
    }

    override func insertText(_ insertString: Any, replacementRange: NSRange) {
        if let text = insertString as? String, replacementRange.length == 0 {
            if text == " ", applyMarkdownPrefix() {
                return
            }
            if applyInlineMarkdown(closing: text) {
                return
            }
        }
        super.insertText(insertString, replacementRange: replacementRange)
        applyPendingParagraphStyle()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self,
           handleFormattingKeyEquivalent(event) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if event.keyCode == 48,
           (modifiers.isEmpty || modifiers == .shift),
           let controller = richTextController,
           controller.canAdjustIndent {
            controller.adjustIndent(by: modifiers == .shift ? -22 : 22)
            return
        }
        super.keyDown(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        if toggleChecklistIfNeeded(event) { return }
        super.mouseDown(with: event)
    }

    override func paste(_ sender: Any?) {
        if let richText = RichTextSanitizer.richText(
            from: .general,
            fontSize: baseFontSize,
            family: fontFamily
        ) {
            insertText(richText, replacementRange: selectedRange())
        } else {
            super.paste(sender)
        }
    }

    override func copy(_ sender: Any?) {
        let data = selectedRichTextData()
        super.copy(sender)
        if let data {
            NSPasteboard.general.setData(data, forType: .jotletRichText)
        }
    }

    override func cut(_ sender: Any?) {
        let data = selectedRichTextData()
        super.cut(sender)
        if let data {
            NSPasteboard.general.setData(data, forType: .jotletRichText)
        }
    }

    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        let before = selectedRange()
        let previousLength = textStorage?.length ?? 0
        let didRead = super.readSelection(from: pboard, type: type)
        guard didRead, let storage = textStorage else { return didRead }

        let insertedLength = storage.length - previousLength + before.length
        guard insertedLength > 0, before.location + insertedLength <= storage.length else {
            return didRead
        }
        sanitize(NSRange(location: before.location, length: insertedLength))
        return didRead
    }

    /// Turns Markdown block prefixes (`# `, `- `, `1. `, `[] `) into rich text
    /// when the user types the trailing space.
    private func applyMarkdownPrefix() -> Bool {
        guard let controller = richTextController else { return false }
        let selection = selectedRange()
        guard selection.length == 0 else { return false }

        let nsString = string as NSString
        guard nsString.length > 0 else { return false }
        let paragraph = nsString.paragraphRange(
            for: NSRange(location: selection.location, length: 0)
        )
        let prefixLength = selection.location - paragraph.location
        guard prefixLength > 0, prefixLength <= 10 else { return false }

        let prefix = nsString.substring(
            with: NSRange(location: paragraph.location, length: prefixLength)
        )
        guard let transform = MarkdownPrefix(prefix) else { return false }

        var textEnd = NSMaxRange(paragraph)
        if textEnd > paragraph.location, nsString.character(at: textEnd - 1) == 10 {
            textEnd -= 1
        }
        guard selection.location == textEnd else { return false }

        guard let storage = textStorage, paragraph.location < storage.length else { return false }
        if let style = storage.attribute(
            .paragraphStyle,
            at: paragraph.location,
            effectiveRange: nil
        ) as? NSParagraphStyle, !style.textLists.isEmpty {
            return false
        }
        if storage.attribute(.jotletHeading, at: paragraph.location, effectiveRange: nil) != nil {
            return false
        }
        if case .blockquote = transform,
           storage.attribute(.jotletBlockquote, at: paragraph.location, effectiveRange: nil) != nil {
            return false
        }

        undoManager?.beginUndoGrouping()
        insertText("", replacementRange: NSRange(location: paragraph.location, length: prefixLength))
        setSelectedRange(NSRange(location: paragraph.location, length: 0))
        switch transform {
        case .heading(let level):
            controller.setHeading(level)
        case .list(let style):
            controller.setList(style)
        case .blockquote:
            controller.toggleBlockquote()
        }
        undoManager?.endUndoGrouping()
        undoManager?.setActionName("Markdown Style")
        return true
    }

    /// Handles common rich-text formatting shortcuts directly when the editor
    /// has focus so they work reliably even if the menu bar isn't routing them.
    private func handleFormattingKeyEquivalent(_ event: NSEvent) -> Bool {
        guard let controller = richTextController else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if modifiers == .command {
            switch key {
            case "b":
                controller.toggleBold()
                return true
            case "i":
                controller.toggleItalic()
                return true
            case "u":
                controller.toggleUnderline()
                return true
            case "e":
                controller.toggleCode()
                return true
            case "'":
                controller.toggleBlockquote()
                return true
            case "]":
                guard controller.canAdjustIndent else { return false }
                controller.adjustIndent(by: 22)
                return true
            case "[":
                guard controller.canAdjustIndent else { return false }
                controller.adjustIndent(by: -22)
                return true
            default:
                return false
            }
        }

        if modifiers == [.command, .shift] {
            switch key {
            case "s", "x":
                controller.toggleStrikethrough()
                return true
            default:
                switch event.keyCode {
                case 26: // 7
                    controller.setList(.ordered)
                    return true
                case 28: // 8
                    controller.setList(.bullet)
                    return true
                case 25: // 9
                    controller.setList(.task)
                    return true
                default:
                    if key == "7" { controller.setList(.ordered); return true }
                    if key == "8" { controller.setList(.bullet); return true }
                    if key == "9" { controller.setList(.task); return true }
                    return false
                }
            }
        }

        if modifiers == [.command, .option] {
            switch key {
            case "1":
                controller.setHeading(.heading1)
                return true
            case "2":
                controller.setHeading(.heading2)
                return true
            case "3":
                controller.setHeading(.heading3)
                return true
            case "0":
                if let heading = controller.heading {
                    controller.setHeading(heading)
                }
                return true
            case "c":
                controller.clearFormatting()
                return true
            default:
                switch event.keyCode {
                case 18: controller.setHeading(.heading1); return true
                case 19: controller.setHeading(.heading2); return true
                case 20: controller.setHeading(.heading3); return true
                case 29:
                    if let heading = controller.heading {
                        controller.setHeading(heading)
                    }
                    return true
                default:
                    return false
                }
            }
        }

        if modifiers == [.command, .control], key == "k" {
            guard controller.isChecklist else { return false }
            controller.toggleChecklist()
            return true
        }

        return false
    }

    /// Converts inline Markdown wrappers (`code`, **bold**, *italic*, ~~strike~~)
    /// into rich text as soon as the closing delimiter is typed.
    private func applyInlineMarkdown(closing trigger: String) -> Bool {
        guard trigger == "`" || trigger == "*" || trigger == "_" || trigger == "~",
              let controller = richTextController,
              let storage = textStorage else {
            return false
        }

        let selection = selectedRange()
        guard selection.length == 0,
              selection.location > 0,
              selection.location <= storage.length else {
            return false
        }

        if typingAttributes[.jotletCode] != nil {
            return false
        }

        let nsString = storage.string as NSString
        let paragraph = nsString.paragraphRange(for: NSRange(location: selection.location, length: 0))
        let beforeCaretLength = selection.location - paragraph.location
        guard beforeCaretLength > 0 else { return false }

        let beforeCaret = nsString.substring(
            with: NSRange(location: paragraph.location, length: beforeCaretLength)
        )
        guard let match = InlineMarkdownMatch.match(beforeCaret: beforeCaret, closing: trigger) else {
            return false
        }

        let sourceRange = NSRange(
            location: selection.location - match.sourceUTF16Length,
            length: match.sourceUTF16Length
        )
        guard sourceRange.location >= paragraph.location,
              NSMaxRange(sourceRange) <= storage.length else {
            return false
        }

        var overlapsCode = false
        storage.enumerateAttribute(.jotletCode, in: sourceRange, options: []) { value, _, stop in
            if value != nil {
                overlapsCode = true
                stop.pointee = true
            }
        }
        guard !overlapsCode else { return false }

        let baseAttributes = storage.attributes(at: sourceRange.location, effectiveRange: nil)
        var styledAttributes = baseAttributes
        let currentFont = baseAttributes[.font] as? NSFont
        let traits = currentFont.map { NSFontManager.shared.traits(of: $0) } ?? []
        let heading = (baseAttributes[.jotletHeading] as? Int).flatMap(HeadingLevel.init(rawValue:))
        let size = heading?.size(base: baseFontSize) ?? baseFontSize

        switch match.style {
        case .code:
            styledAttributes[.jotletCode] = true
            styledAttributes[.backgroundColor] = RichTextStyle.codeBackground
            styledAttributes[.font] = RichTextFont.make(
                size: size,
                bold: traits.contains(.boldFontMask),
                italic: traits.contains(.italicFontMask),
                code: true,
                family: fontFamily
            )
        case .bold:
            styledAttributes[.font] = RichTextFont.make(
                size: size,
                bold: true,
                italic: traits.contains(.italicFontMask),
                code: false,
                family: fontFamily
            )
        case .italic:
            styledAttributes[.font] = RichTextFont.make(
                size: size,
                bold: traits.contains(.boldFontMask),
                italic: true,
                code: false,
                family: fontFamily
            )
        case .boldItalic:
            styledAttributes[.font] = RichTextFont.make(
                size: size,
                bold: true,
                italic: true,
                code: false,
                family: fontFamily
            )
        case .strikethrough:
            styledAttributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
        }

        guard shouldChangeText(in: sourceRange, replacementString: match.content) else {
            return false
        }

        let replacement = NSAttributedString(string: match.content, attributes: styledAttributes)
        storage.beginEditing()
        storage.replaceCharacters(in: sourceRange, with: replacement)
        storage.endEditing()

        let caretAfter = sourceRange.location + (match.content as NSString).length
        setSelectedRange(NSRange(location: caretAfter, length: 0))
        didChangeText()

        // Reset typing attributes so text typed immediately after the formatted
        // span returns to the surrounding style.
        typingAttributes = baseAttributes
        controller.refresh()
        return true
    }

    /// Clicking the marker gutter of a task-list item checks or unchecks it.
    /// Applies a paragraph style chosen while the note was empty to the first
    /// text that is typed into it.
    private func applyPendingParagraphStyle() {
        guard let style = pendingParagraphStyle,
              let storage = textStorage,
              storage.length > 0 else { return }

        let selection = selectedRange()
        let probe = min(max(0, selection.location - 1), storage.length - 1)
        let paragraph = (storage.string as NSString).paragraphRange(
            for: NSRange(location: probe, length: 0)
        )
        storage.addAttribute(.paragraphStyle, value: style, range: paragraph)
        pendingParagraphStyle = nil
        didChangeText()
    }

    private func toggleChecklistIfNeeded(_ event: NSEvent) -> Bool {
        guard let controller = richTextController,
              let storage = textStorage,
              storage.length > 0 else { return false }

        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard modifiers.isEmpty else { return false }

        let point = convert(event.locationInWindow, from: nil)
        let index = characterIndexForInsertion(at: point)
        let nsString = storage.string as NSString
        let probe = min(max(0, index), nsString.length - 1)
        let paragraph = nsString.paragraphRange(for: NSRange(location: probe, length: 0))

        guard let style = storage.attribute(
            .paragraphStyle,
            at: paragraph.location,
            effectiveRange: nil
        ) as? NSParagraphStyle,
            let list = style.textLists.first,
            list.markerFormat == .box || list.markerFormat == .check else {
            return false
        }

        let x = point.x - textContainerOrigin.x
        guard x >= 0, x <= style.firstLineHeadIndent + 20 else { return false }

        setSelectedRange(NSRange(location: paragraph.location, length: 0))
        controller.selectionDidChange()
        controller.toggleChecklist()
        return true
    }

    private enum MarkdownPrefix {
        case heading(HeadingLevel)
        case list(ListStyle)
        case blockquote

        init?(_ prefix: String) {
            switch prefix {
            case "#":
                self = .heading(.heading1)
            case "##":
                self = .heading(.heading2)
            case "###":
                self = .heading(.heading3)
            case "-", "*":
                self = .list(.bullet)
            case "[]", "[ ]":
                self = .list(.task)
            case ">":
                self = .blockquote
            default:
                let number = prefix.dropLast()
                guard prefix.hasSuffix("."),
                      !number.isEmpty,
                      number.allSatisfy(\.isNumber) else {
                    return nil
                }
                self = .list(.ordered)
            }
        }
    }

    private struct InlineMarkdownMatch {
        enum Style {
            case code
            case bold
            case italic
            case boldItalic
            case strikethrough
        }

        let sourceUTF16Length: Int
        let content: String
        let style: Style

        static func match(beforeCaret: String, closing trigger: String) -> InlineMarkdownMatch? {
            switch trigger {
            case "`":
                return findDelimiter(
                    "`",
                    in: beforeCaret,
                    trailingCount: 0,
                    style: .code,
                    allowBoundaryWhitespace: true,
                    requireWordBoundary: false
                )
            case "~":
                guard beforeCaret.hasSuffix("~") else { return nil }
                return findDelimiter(
                    "~~",
                    in: beforeCaret,
                    trailingCount: 1,
                    style: .strikethrough,
                    allowBoundaryWhitespace: false,
                    requireWordBoundary: false
                )
            case "*":
                if beforeCaret.hasSuffix("**"),
                   let match = findDelimiter(
                       "***",
                       in: beforeCaret,
                       trailingCount: 2,
                       style: .boldItalic,
                       allowBoundaryWhitespace: false,
                       requireWordBoundary: false
                   ) {
                    return match
                }
                if beforeCaret.hasSuffix("*"),
                   let match = findDelimiter(
                       "**",
                       in: beforeCaret,
                       trailingCount: 1,
                       style: .bold,
                       allowBoundaryWhitespace: false,
                       requireWordBoundary: false
                   ) {
                    return match
                }
                return findDelimiter(
                    "*",
                    in: beforeCaret,
                    trailingCount: 0,
                    style: .italic,
                    allowBoundaryWhitespace: false,
                    requireWordBoundary: false
                )
            case "_":
                if beforeCaret.hasSuffix("_"),
                   let match = findDelimiter(
                       "__",
                       in: beforeCaret,
                       trailingCount: 1,
                       style: .bold,
                       allowBoundaryWhitespace: false,
                       requireWordBoundary: true
                   ) {
                    return match
                }
                return findDelimiter(
                    "_",
                    in: beforeCaret,
                    trailingCount: 0,
                    style: .italic,
                    allowBoundaryWhitespace: false,
                    requireWordBoundary: true
                )
            default:
                return nil
            }
        }

        private static func findDelimiter(
            _ delimiter: String,
            in beforeCaret: String,
            trailingCount: Int,
            style: Style,
            allowBoundaryWhitespace: Bool,
            requireWordBoundary: Bool
        ) -> InlineMarkdownMatch? {
            guard beforeCaret.count > delimiter.count + trailingCount else { return nil }
            let searchEnd = beforeCaret.index(beforeCaret.endIndex, offsetBy: -trailingCount)
            let searchSlice = beforeCaret[..<searchEnd]

            guard let openRange = searchSlice.range(of: delimiter, options: .backwards) else {
                return nil
            }

            let delimiterChar = delimiter.first!

            // Ignore escaped delimiters (e.g. \*text* or \`code`).
            if openRange.lowerBound > beforeCaret.startIndex {
                let prevIndex = beforeCaret.index(before: openRange.lowerBound)
                let prevChar = beforeCaret[prevIndex]
                if prevChar == "\\" || prevChar == delimiterChar {
                    return nil
                }
                if requireWordBoundary, prevChar.isLetter || prevChar.isNumber {
                    return nil
                }
            }

            let content = beforeCaret[openRange.upperBound..<searchEnd]
            guard !content.isEmpty else { return nil }
            if content.contains(delimiterChar) {
                return nil
            }
            if !allowBoundaryWhitespace {
                if content.first?.isWhitespace == true || content.last?.isWhitespace == true {
                    return nil
                }
            }

            let sourceUTF16Length = beforeCaret[openRange.lowerBound...].utf16.count
            return InlineMarkdownMatch(
                sourceUTF16Length: sourceUTF16Length,
                content: String(content),
                style: style
            )
        }
    }

    private func selectedRichTextData() -> Data? {
        guard let storage = textStorage else { return nil }
        let range = selectedRange()
        guard range.length > 0, NSMaxRange(range) <= storage.length else { return nil }
        return RichTextCoding.data(from: storage.attributedSubstring(from: range))
    }

    private func sanitize(_ range: NSRange) {
        guard let storage = textStorage, NSMaxRange(range) <= storage.length else { return }
        let original = storage.attributedSubstring(from: range)
        let sanitized = RichTextSanitizer.sanitize(
            original,
            fontSize: baseFontSize,
            family: fontFamily
        )
        guard !original.isEqual(to: sanitized) else {
            return
        }
        storage.replaceCharacters(in: range, with: sanitized)
        let caret = min(range.location + sanitized.length, storage.length)
        setSelectedRange(NSRange(location: caret, length: 0))
    }
}
