import AppKit
import Observation

/// Bridges the AppKit text view and SwiftUI formatting chrome. It mirrors the
/// formatting at the caret so the toolbar can highlight the active styles, and
/// applies the toolbar's commands back onto the selected text.
@MainActor
@Observable
final class RichTextController {
    @ObservationIgnored weak var textView: NSTextView?
    @ObservationIgnored var baseFontSize: CGFloat = 16
    @ObservationIgnored var fontFamily: EditorFontFamily = .inter

    private(set) var hasSelection = false
    private(set) var heading: HeadingLevel?
    private(set) var isBold = false
    private(set) var isItalic = false
    private(set) var isUnderlined = false
    private(set) var isStruckThrough = false
    private(set) var isCode = false
    private(set) var isBlockquote = false
    private(set) var listStyle: ListStyle?
    private(set) var alignment: NSTextAlignment = .natural
    private(set) var link: String?
    private(set) var selectionRevision = 0

    /// A task list can be toggled between its empty and checked markers.
    var isChecklist: Bool { listStyle == .task }

    var canAdjustIndent: Bool { listStyle != nil || isBlockquote }

    func attach(_ textView: NSTextView) {
        self.textView = textView
        refresh()
    }

    // MARK: - State

    func refresh() {
        guard let textView else { return }
        let selection = textView.selectedRange()
        hasSelection = selection.length > 0

        guard let storage = textView.textStorage, storage.length > 0 else {
            let typing = textView.typingAttributes
            apply(attributes: typing[.font] != nil ? typing : baseTypingAttributes())
            return
        }

        // While typing, the caret's typing attributes are the ones the next
        // character will use. They also keep caret-only toggles reflected in
        // the toolbar until the selection moves.
        if !hasSelection, textView.typingAttributes[.font] != nil {
            apply(attributes: textView.typingAttributes)
            return
        }

        let probe = min(max(0, selection.location), storage.length - 1)
        apply(attributes: storage.attributes(at: probe, effectiveRange: nil))
    }

    /// Called when the selection changes so typing attributes are rebuilt from
    /// the character next to the caret instead of carrying a stale style.
    func selectionDidChange() {
        selectionRevision += 1
        syncTypingAttributes()
        refresh()
    }

    private func apply(attributes: [NSAttributedString.Key: Any]) {
        let font = attributes[.font] as? NSFont
        let traits = font.map { NSFontManager.shared.traits(of: $0) } ?? []

        isBold = traits.contains(.boldFontMask)
        isItalic = traits.contains(.italicFontMask)
        isUnderlined = (attributes[.underlineStyle] as? Int).map { $0 != 0 } ?? false
        isStruckThrough = (attributes[.strikethroughStyle] as? Int).map { $0 != 0 } ?? false
        isCode = attributes[.jotletCode] != nil
        isBlockquote = attributes[.jotletBlockquote] != nil
        heading = (attributes[.jotletHeading] as? Int).flatMap(HeadingLevel.init(rawValue:))

        if let value = attributes[.link] as? URL {
            link = value.absoluteString
        } else {
            link = attributes[.link] as? String
        }

        if let style = attributes[.paragraphStyle] as? NSParagraphStyle {
            alignment = style.alignment
            listStyle = style.textLists.first.flatMap { ListStyle(markerFormat: $0.markerFormat) }
        } else {
            alignment = .natural
            listStyle = nil
        }
    }

    // MARK: - Paragraph styles

    func setHeading(_ level: HeadingLevel) {
        let target = (heading == level) ? nil : level
        guard let textView, let storage = textView.textStorage else { return }
        guard storage.length > 0 else {
            var attributes = typingAttributes()
            if let target {
                attributes[.jotletHeading] = target.rawValue
            } else {
                attributes.removeValue(forKey: .jotletHeading)
            }
            attributes[.font] = font(for: attributes, forceBold: target != nil, clearBold: target == nil)

            let paragraphStyle = NSMutableParagraphStyle()
            if let existing = attributes[.paragraphStyle] as? NSParagraphStyle {
                paragraphStyle.setParagraphStyle(existing)
            }
            paragraphStyle.lineSpacing = NotesTextEditor.lineSpacing
            applyHeadingSpacing(target, to: paragraphStyle)
            attributes[.paragraphStyle] = paragraphStyle

            textView.defaultParagraphStyle = paragraphStyle
            textView.typingAttributes = attributes
            (textView as? NotesTextView)?.pendingParagraphStyle = paragraphStyle
            heading = target
            refresh()
            return
        }

        editParagraphs(actionName: String(localized: "Heading")) { storage, range in
            self.enumerateParagraphs(in: range, storage: storage) { paragraph in
                if let target {
                    storage.addAttribute(.jotletHeading, value: target.rawValue, range: paragraph)
                } else {
                    storage.removeAttribute(.jotletHeading, range: paragraph)
                }
                let style = self.mutableParagraphStyle(at: paragraph, storage: storage)
                self.applyHeadingSpacing(target, to: style)
                storage.addAttribute(.paragraphStyle, value: style, range: paragraph)
                self.rewriteFonts(in: paragraph, storage: storage, clearBold: target == nil)
            }
        }
    }

    func setList(_ style: ListStyle) {
        let target = (listStyle == style) ? nil : style
        guard let textView, let storage = textView.textStorage else { return }
        guard storage.length > 0 else {
            setTypingParagraphStyle { paragraphStyle in
                if let target {
                    let list = NSTextList(markerFormat: target.markerFormat, options: 0)
                    list.startingItemNumber = 1
                    paragraphStyle.textLists = [list]
                } else {
                    paragraphStyle.textLists = []
                }
                self.applyIndentation(
                    to: paragraphStyle,
                    list: target != nil,
                    quote: self.isBlockquote
                )
            }
            listStyle = target
            return
        }

        let sharedList: NSTextList? = if let target, target != .task {
            {
                let list = NSTextList(markerFormat: target.markerFormat, options: 0)
                list.startingItemNumber = 1
                return list
            }()
        } else {
            nil
        }

        editParagraphs(actionName: String(localized: "List")) { storage, range in
            self.enumerateParagraphs(in: range, storage: storage) { paragraph in
                let paragraphStyle = self.mutableParagraphStyle(at: paragraph, storage: storage)
                let quoted = storage.attribute(.jotletBlockquote, at: paragraph.location, effectiveRange: nil) != nil
                if let target {
                    let list = sharedList ?? {
                        let taskList = NSTextList(markerFormat: target.markerFormat, options: 0)
                        taskList.startingItemNumber = 1
                        return taskList
                    }()
                    paragraphStyle.textLists = [list]
                } else {
                    paragraphStyle.textLists = []
                }
                self.applyIndentation(to: paragraphStyle, list: target != nil, quote: quoted)
                storage.addAttribute(.paragraphStyle, value: paragraphStyle, range: paragraph)
            }
        }
    }

    func toggleBlockquote() {
        let applying = !isBlockquote
        guard let textView, let storage = textView.textStorage else { return }
        guard storage.length > 0 else {
            var attributes = typingAttributes()
            if applying {
                attributes[.jotletBlockquote] = true
            } else {
                attributes.removeValue(forKey: .jotletBlockquote)
            }
            attributes[.foregroundColor] = applying
                ? RichTextStyle.quoteColor
                : NSColor.labelColor
            attributes[.font] = font(for: attributes)

            let paragraphStyle = NSMutableParagraphStyle()
            if let existing = attributes[.paragraphStyle] as? NSParagraphStyle {
                paragraphStyle.setParagraphStyle(existing)
            }
            paragraphStyle.lineSpacing = NotesTextEditor.lineSpacing
            applyIndentation(
                to: paragraphStyle,
                list: !paragraphStyle.textLists.isEmpty,
                quote: applying
            )
            attributes[.paragraphStyle] = paragraphStyle

            textView.defaultParagraphStyle = paragraphStyle
            textView.typingAttributes = attributes
            (textView as? NotesTextView)?.pendingParagraphStyle = paragraphStyle
            isBlockquote = applying
            refresh()
            return
        }

        editParagraphs(actionName: String(localized: "Block Quote")) { storage, range in
            self.enumerateParagraphs(in: range, storage: storage) { paragraph in
                let paragraphStyle = self.mutableParagraphStyle(at: paragraph, storage: storage)
                let hasList = !paragraphStyle.textLists.isEmpty
                if applying {
                    storage.addAttribute(.jotletBlockquote, value: true, range: paragraph)
                } else {
                    storage.removeAttribute(.jotletBlockquote, range: paragraph)
                }
                storage.addAttribute(
                    .foregroundColor,
                    value: applying ? RichTextStyle.quoteColor : NSColor.labelColor,
                    range: paragraph
                )
                self.applyIndentation(to: paragraphStyle, list: hasList, quote: applying)
                storage.addAttribute(.paragraphStyle, value: paragraphStyle, range: paragraph)
            }
        }
    }

    func setAlignment(_ value: NSTextAlignment) {
        guard let storage = textView?.textStorage else { return }
        guard storage.length > 0 else {
            setTypingParagraphStyle { $0.alignment = value }
            alignment = value
            return
        }
        editParagraphs(actionName: String(localized: "Alignment")) { storage, range in
            self.enumerateParagraphs(in: range, storage: storage) { paragraph in
                let style = self.mutableParagraphStyle(at: paragraph, storage: storage)
                style.alignment = value
                storage.addAttribute(.paragraphStyle, value: style, range: paragraph)
            }
        }
    }

    /// Flips a task-list item between its unchecked box and its checkmark,
    /// applying subtle strikethrough + muted color on completed tasks with tactile feedback.
    func toggleChecklist() {
        guard isChecklist else { return }
        var didToggle = false
        editParagraphs(actionName: String(localized: "Checklist")) { storage, range in
            self.enumerateParagraphs(in: range, storage: storage) { paragraph in
                let paragraphStyle = self.mutableParagraphStyle(at: paragraph, storage: storage)
                guard let list = paragraphStyle.textLists.first,
                      list.markerFormat == .box || list.markerFormat == .check else { return }
                let checking = list.markerFormat != .check
                let marker: NSTextList.MarkerFormat = checking ? .check : .box
                let replacement = NSTextList(markerFormat: marker, options: 0)
                replacement.startingItemNumber = list.startingItemNumber
                paragraphStyle.textLists = [replacement]
                storage.addAttribute(.paragraphStyle, value: paragraphStyle, range: paragraph)

                let nsString = storage.string as NSString
                var textRange = paragraph
                if textRange.length > 0, nsString.character(at: NSMaxRange(textRange) - 1) == 10 {
                    textRange.length -= 1
                }
                if textRange.length > 0 {
                    if checking {
                        storage.removeAttribute(.strikethroughStyle, range: textRange)
                        storage.addAttribute(
                            .foregroundColor,
                            value: NSColor.labelColor.withAlphaComponent(0.62),
                            range: textRange
                        )
                    } else {
                        storage.removeAttribute(.strikethroughStyle, range: textRange)
                        storage.addAttribute(.foregroundColor, value: NSColor.labelColor, range: textRange)
                    }
                }
                didToggle = true
            }
        }
        if didToggle {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
        }
    }

    /// Moves list and quote paragraphs in or out by a fixed step.
    func adjustIndent(by delta: CGFloat) {
        guard canAdjustIndent, let storage = textView?.textStorage else { return }
        guard storage.length > 0 else {
            setTypingParagraphStyle { paragraphStyle in
                let next = min(66, max(0, paragraphStyle.headIndent + delta))
                let applied = next - paragraphStyle.headIndent
                paragraphStyle.headIndent = next
                paragraphStyle.firstLineHeadIndent = max(
                    0,
                    paragraphStyle.firstLineHeadIndent + applied
                )
                paragraphStyle.tabStops = [NSTextTab(textAlignment: .left, location: next)]
            }
            return
        }

        editParagraphs(
            actionName: delta > 0
                ? String(localized: "Increase Indent")
                : String(localized: "Decrease Indent")
        ) { storage, range in
            self.enumerateParagraphs(in: range, storage: storage) { paragraph in
                let paragraphStyle = self.mutableParagraphStyle(at: paragraph, storage: storage)
                let next = min(66, max(0, paragraphStyle.headIndent + delta))
                let applied = next - paragraphStyle.headIndent
                guard applied != 0 else { return }
                paragraphStyle.headIndent = next
                paragraphStyle.firstLineHeadIndent = max(
                    0,
                    paragraphStyle.firstLineHeadIndent + applied
                )
                paragraphStyle.tabStops = [NSTextTab(textAlignment: .left, location: next)]
                storage.addAttribute(.paragraphStyle, value: paragraphStyle, range: paragraph)
            }
        }
    }

    // MARK: - Character styles

    func toggleBold() {
        setTrait(.boldFontMask, applying: !isBold, actionName: String(localized: "Bold"))
    }

    func toggleItalic() {
        setTrait(.italicFontMask, applying: !isItalic, actionName: String(localized: "Italic"))
    }

    func toggleUnderline() {
        setCharacterAttribute(
            .underlineStyle,
            value: isUnderlined ? nil : NSUnderlineStyle.single.rawValue,
            actionName: String(localized: "Underline")
        )
    }

    func toggleStrikethrough() {
        setCharacterAttribute(
            .strikethroughStyle,
            value: isStruckThrough ? nil : NSUnderlineStyle.single.rawValue,
            actionName: String(localized: "Strikethrough")
        )
    }

    func toggleCode() {
        let applying = !isCode
        if hasSelection {
            editSelection(actionName: String(localized: "Code")) { storage, range in
                if applying {
                    storage.addAttribute(.jotletCode, value: true, range: range)
                } else {
                    storage.removeAttribute(.jotletCode, range: range)
                }
                self.rewriteFonts(in: range, storage: storage)
            }
        } else {
            var attributes = typingAttributes()
            if applying {
                attributes[.jotletCode] = true
            } else {
                attributes.removeValue(forKey: .jotletCode)
            }
            attributes[.font] = font(for: attributes)
            if applying {
                attributes[.backgroundColor] = RichTextStyle.codeBackground
            } else {
                attributes.removeValue(forKey: .backgroundColor)
            }
            textView?.typingAttributes = attributes
            refresh()
        }
    }

    /// Removes character and paragraph styles from the selection, or from the
    /// paragraph at the caret.
    func clearFormatting() {
        guard let textView, let storage = textView.textStorage else { return }
        let base = baseTypingAttributes()

        guard storage.length > 0 else {
            textView.typingAttributes = base
            textView.defaultParagraphStyle = base[.paragraphStyle] as? NSParagraphStyle
            (textView as? NotesTextView)?.pendingParagraphStyle =
                base[.paragraphStyle] as? NSParagraphStyle
            refresh()
            return
        }

        let range = hasSelection ? textView.selectedRange() : paragraphRange(in: storage)
        let paragraphs = (storage.string as NSString).paragraphRange(for: range)
        applyEdit(in: range, undoRange: paragraphs, actionName: String(localized: "Clear Formatting")) { storage, range in
            storage.setAttributes(base, range: range)

            let style = NSMutableParagraphStyle()
            style.lineSpacing = NotesTextEditor.lineSpacing
            storage.addAttribute(.paragraphStyle, value: style, range: paragraphs)
        }
    }

    /// Adds or removes a link on the current selection. Returns `false` when
    /// there is no selection, since a link needs text to attach to.
    @discardableResult
    func applyLink(_ value: String?) -> Bool {
        guard hasSelection else { return false }
        let normalized = RichTextLink.normalized(value)
        editSelection(
            actionName: normalized == nil ? String(localized: "Remove Link") : String(localized: "Link")
        ) { storage, range in
            if let normalized {
                storage.addAttribute(.link, value: normalized, range: range)
            } else {
                storage.removeAttribute(.link, range: range)
            }
        }
        return true
    }

    // MARK: - Editing helpers

    private func editParagraphs(
        actionName: String = "Formatting",
        _ body: (NSTextStorage, NSRange) -> Void
    ) {
        guard let storage = textView?.textStorage, storage.length > 0 else { return }
        applyEdit(in: paragraphRange(in: storage), actionName: actionName, body)
    }

    private func editSelection(
        actionName: String = "Formatting",
        _ body: (NSTextStorage, NSRange) -> Void
    ) {
        guard let textView else { return }
        let range = textView.selectedRange()
        guard range.length > 0 else { return }
        applyEdit(in: range, actionName: actionName, body)
    }

    private func applyEdit(
        in range: NSRange,
        undoRange: NSRange? = nil,
        actionName: String,
        _ body: (NSTextStorage, NSRange) -> Void
    ) {
        guard let textView, let storage = textView.textStorage, storage.length > 0 else { return }
        let snapshotRange = undoRange ?? range
        let before = storage.attributedSubstring(from: snapshotRange)

        storage.beginEditing()
        body(storage, range)
        storage.endEditing()

        let after = storage.attributedSubstring(from: snapshotRange)
        if !before.isEqual(to: after) {
            registerUndo(restoring: before, in: snapshotRange, actionName: actionName)
        }
        finishEdit()
    }

    private func setCharacterAttribute(
        _ key: NSAttributedString.Key,
        value: Any?,
        actionName: String
    ) {
        if hasSelection {
            editSelection(actionName: actionName) { storage, range in
                if let value {
                    storage.addAttribute(key, value: value, range: range)
                } else {
                    storage.removeAttribute(key, range: range)
                }
            }
        } else {
            var attributes = typingAttributes()
            if let value {
                attributes[key] = value
            } else {
                attributes.removeValue(forKey: key)
            }
            textView?.typingAttributes = attributes
            refresh()
        }
    }

    private func setTrait(_ trait: NSFontTraitMask, applying: Bool, actionName: String) {
        if hasSelection {
            editSelection(actionName: actionName) { storage, range in
                var updates: [(NSRange, NSFont)] = []
                storage.enumerateAttributes(in: range, options: []) { attributes, subrange, _ in
                    let current = attributes[.font] as? NSFont
                    var traits = current.map { NSFontManager.shared.traits(of: $0) } ?? []
                    if applying {
                        traits.insert(trait)
                    } else {
                        traits.remove(trait)
                    }
                    let font = RichTextFont.make(
                        size: self.normalizedSize(for: attributes),
                        bold: traits.contains(.boldFontMask),
                        italic: traits.contains(.italicFontMask),
                        code: attributes[.jotletCode] != nil,
                        family: self.fontFamily
                    )
                    updates.append((subrange, font))
                }
                for (subrange, font) in updates {
                    storage.addAttribute(.font, value: font, range: subrange)
                }
            }
        } else {
            var attributes = typingAttributes()
            var traits = NSFontManager.shared.traits(of: font(for: attributes))
            if applying {
                traits.insert(trait)
            } else {
                traits.remove(trait)
            }
            attributes[.font] = RichTextFont.make(
                size: normalizedSize(for: attributes),
                bold: traits.contains(.boldFontMask),
                italic: traits.contains(.italicFontMask),
                code: attributes[.jotletCode] != nil,
                family: fontFamily
            )
            textView?.typingAttributes = attributes
            refresh()
        }
    }

    /// Recomputes every run's font and presentation from its heading, code,
    /// quote and trait flags.
    private func rewriteFonts(
        in range: NSRange,
        storage: NSTextStorage,
        clearBold: Bool = false
    ) {
        var fontUpdates: [(NSRange, NSFont)] = []
        var colorUpdates: [(NSRange, NSColor)] = []
        var backgroundUpdates: [(NSRange, NSColor?)] = []

        storage.enumerateAttributes(in: range, options: []) { attributes, subrange, _ in
            let traits = (attributes[.font] as? NSFont).map { NSFontManager.shared.traits(of: $0) } ?? []
            let level = (attributes[.jotletHeading] as? Int).flatMap(HeadingLevel.init(rawValue:))
            let isCode = attributes[.jotletCode] != nil
            let isQuote = attributes[.jotletBlockquote] != nil
            let isBold = level != nil || (!clearBold && traits.contains(.boldFontMask))

            fontUpdates.append((
                subrange,
                RichTextFont.make(
                    size: self.normalizedSize(for: attributes),
                    bold: isBold,
                    italic: traits.contains(.italicFontMask),
                    code: isCode,
                    family: self.fontFamily
                )
            ))
            colorUpdates.append((
                subrange,
                isQuote ? RichTextStyle.quoteColor : NSColor.labelColor
            ))
            backgroundUpdates.append((
                subrange,
                isCode ? RichTextStyle.codeBackground : nil
            ))
        }

        for (subrange, font) in fontUpdates {
            storage.addAttribute(.font, value: font, range: subrange)
        }
        for (subrange, color) in colorUpdates {
            storage.addAttribute(.foregroundColor, value: color, range: subrange)
        }
        for (subrange, color) in backgroundUpdates {
            if let color {
                storage.addAttribute(.backgroundColor, value: color, range: subrange)
            } else {
                storage.removeAttribute(.backgroundColor, range: subrange)
            }
        }
    }

    /// Called when the appearance font size changes so body and heading runs rescale.
    func restyleFonts() {
        guard let textView, let storage = textView.textStorage else { return }
        if storage.length > 0 {
            let range = NSRange(location: 0, length: storage.length)
            storage.beginEditing()
            rewriteFonts(in: range, storage: storage)
            normalizeParagraphStyles(storage: storage)
            storage.endEditing()
        }
        syncTypingAttributes()
    }

    /// Applies heading spacing to every paragraph so notes saved before spacing
    /// existed pick it up on load.
    private func normalizeParagraphStyles(storage: NSTextStorage) {
        let text = storage.string as NSString
        var location = 0
        while location < storage.length {
            let paragraph = text.paragraphRange(for: NSRange(location: location, length: 0))
            guard paragraph.length > 0 else { break }
            let level = (storage.attribute(
                .jotletHeading,
                at: paragraph.location,
                effectiveRange: nil
            ) as? Int).flatMap(HeadingLevel.init(rawValue:))
            let style = mutableParagraphStyle(at: paragraph, storage: storage)
            applyHeadingSpacing(level, to: style)
            storage.addAttribute(.paragraphStyle, value: style, range: paragraph)
            location = NSMaxRange(paragraph)
        }
    }

    private func mutableParagraphStyle(at range: NSRange, storage: NSTextStorage) -> NSMutableParagraphStyle {
        let existing = storage.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle
        let style = NSMutableParagraphStyle()
        if let existing {
            style.setParagraphStyle(existing)
        }
        style.lineSpacing = NotesTextEditor.lineSpacing
        return style
    }

    private func applyHeadingSpacing(_ level: HeadingLevel?, to style: NSMutableParagraphStyle) {
        style.paragraphSpacingBefore = level?.paragraphSpacingBefore ?? 0
        style.paragraphSpacing = level?.paragraphSpacing ?? 0
    }

    private func applyIndentation(
        to style: NSMutableParagraphStyle,
        list: Bool,
        quote: Bool
    ) {
        let listIndent: CGFloat = list ? 22 : 0
        let quoteIndent: CGFloat = quote ? 16 : 0
        style.headIndent = listIndent + quoteIndent
        style.firstLineHeadIndent = quoteIndent
        if list {
            style.tabStops = [NSTextTab(textAlignment: .left, location: listIndent + quoteIndent)]
        } else {
            style.tabStops = []
        }
    }

    private func enumerateParagraphs(
        in range: NSRange,
        storage: NSTextStorage,
        _ body: (NSRange) -> Void
    ) {
        let text = storage.string as NSString
        let end = min(NSMaxRange(range), storage.length)
        var location = min(max(0, range.location), end)
        while location < end {
            let paragraph = text.paragraphRange(for: NSRange(location: location, length: 0))
            guard paragraph.length > 0 else { break }
            body(paragraph)
            location = NSMaxRange(paragraph)
        }
    }

    private func paragraphRange(in storage: NSTextStorage) -> NSRange {
        let selection = textView?.selectedRange() ?? NSRange()
        let length = storage.length
        guard length > 0 else { return NSRange(location: 0, length: 0) }
        let location = min(max(0, selection.location), length - 1)
        let end = min(max(selection.location + selection.length, location + 1), length)
        return (storage.string as NSString).paragraphRange(for: NSRange(location: location, length: end - location))
    }

    private func finishEdit() {
        syncTypingAttributes()
        textView?.didChangeText()
        textView?.window?.makeFirstResponder(textView)
        refresh()
    }

    private func syncTypingAttributes() {
        guard let textView, let storage = textView.textStorage else { return }
        guard storage.length > 0 else {
            textView.typingAttributes = baseTypingAttributes()
            return
        }

        let selection = textView.selectedRange()
        let probe = min(max(0, selection.location + max(selection.length, 1) - 1), storage.length - 1)
        textView.typingAttributes = normalizedAttributes(
            storage.attributes(at: probe, effectiveRange: nil)
        )
    }

    private func typingAttributes() -> [NSAttributedString.Key: Any] {
        guard let attributes = textView?.typingAttributes, attributes[.font] != nil else {
            return baseTypingAttributes()
        }
        return attributes
    }

    /// Mutates the paragraph style that will apply to the next typed character.
    private func setTypingParagraphStyle(
        _ mutate: (NSMutableParagraphStyle) -> Void
    ) {
        guard let textView else { return }
        var attributes = typingAttributes()
        let style = NSMutableParagraphStyle()
        if let existing = attributes[.paragraphStyle] as? NSParagraphStyle {
            style.setParagraphStyle(existing)
        }
        style.lineSpacing = NotesTextEditor.lineSpacing
        mutate(style)
        attributes[.paragraphStyle] = style
        attributes[.font] = font(for: attributes)
        attributes[.foregroundColor] = attributes[.jotletBlockquote] != nil
            ? RichTextStyle.quoteColor
            : NSColor.labelColor
        textView.defaultParagraphStyle = style
        textView.typingAttributes = attributes
        (textView as? NotesTextView)?.pendingParagraphStyle = style
        refresh()
    }

    private func baseTypingAttributes() -> [NSAttributedString.Key: Any] {
        NotesTextEditor.baseAttributes(fontSize: baseFontSize, family: fontFamily)
    }

    private func normalizedAttributes(
        _ attributes: [NSAttributedString.Key: Any]
    ) -> [NSAttributedString.Key: Any] {
        var normalized = attributes
        normalized[.font] = font(for: attributes)
        normalized[.foregroundColor] = attributes[.jotletBlockquote] != nil
            ? RichTextStyle.quoteColor
            : NSColor.labelColor
        if attributes[.jotletCode] != nil {
            normalized[.backgroundColor] = RichTextStyle.codeBackground
        } else {
            normalized.removeValue(forKey: .backgroundColor)
        }

        let style = NSMutableParagraphStyle()
        if let existing = attributes[.paragraphStyle] as? NSParagraphStyle {
            style.setParagraphStyle(existing)
        }
        style.lineSpacing = NotesTextEditor.lineSpacing
        let level = (attributes[.jotletHeading] as? Int).flatMap(HeadingLevel.init(rawValue:))
        applyHeadingSpacing(level, to: style)
        normalized[.paragraphStyle] = style
        return normalized
    }

    private func font(
        for attributes: [NSAttributedString.Key: Any],
        forceBold: Bool = false,
        clearBold: Bool = false
    ) -> NSFont {
        let traits = (attributes[.font] as? NSFont).map { NSFontManager.shared.traits(of: $0) } ?? []
        let bold = forceBold || (!clearBold && traits.contains(.boldFontMask))
        return RichTextFont.make(
            size: normalizedSize(for: attributes),
            bold: bold,
            italic: traits.contains(.italicFontMask),
            code: attributes[.jotletCode] != nil,
            family: fontFamily
        )
    }

    private func normalizedSize(for attributes: [NSAttributedString.Key: Any]) -> CGFloat {
        let level = (attributes[.jotletHeading] as? Int).flatMap(HeadingLevel.init(rawValue:))
        return level?.size(base: baseFontSize) ?? baseFontSize
    }

    private func registerUndo(
        restoring snapshot: NSAttributedString,
        in range: NSRange,
        actionName: String
    ) {
        guard let textView, let undoManager = textView.undoManager,
              let data = RichTextCoding.data(from: snapshot) else { return }
        let selection = textView.selectedRange()
        undoManager.registerUndo(withTarget: textView) { target in
            MainActor.assumeIsolated {
                Self.restore(
                    data,
                    in: range,
                    selection: selection,
                    in: target,
                    actionName: actionName
                )
            }
        }
        undoManager.setActionName(actionName)
    }

    /// Restores a range snapshot and registers the inverse so Redo works as well.
    private static func restore(
        _ data: Data,
        in range: NSRange,
        selection: NSRange,
        in textView: NSTextView,
        actionName: String
    ) {
        let currentSelection = textView.selectedRange()
        guard let storage = textView.textStorage,
              let restored = RichTextCoding.attributedString(from: data) else {
            return
        }

        let clampedLocation = min(max(0, range.location), storage.length)
        let clampedLength = min(max(0, range.length), storage.length - clampedLocation)
        let targetRange = NSRange(location: clampedLocation, length: clampedLength)

        let current = storage.attributedSubstring(from: targetRange)
        let inverseRange = NSRange(location: clampedLocation, length: restored.length)
        if let currentData = RichTextCoding.data(from: current) {
            textView.undoManager?.registerUndo(withTarget: textView) { target in
                MainActor.assumeIsolated {
                    Self.restore(
                        currentData,
                        in: inverseRange,
                        selection: currentSelection,
                        in: target,
                        actionName: actionName
                    )
                }
            }
            textView.undoManager?.setActionName(actionName)
        }

        storage.beginEditing()
        storage.replaceCharacters(in: targetRange, with: restored)
        storage.endEditing()

        let length = storage.length
        let clampedSelectionLocation = min(max(0, selection.location), length)
        let clampedSelectionLength = min(max(0, selection.length), length - clampedSelectionLocation)
        textView.setSelectedRange(
            NSRange(location: clampedSelectionLocation, length: clampedSelectionLength)
        )
        textView.didChangeText()
    }

    /// Shows the in-note find bar.
    func showFindPanel() {
        performFind(.showFindPanel)
    }

    // MARK: - AI Content Application

    /// Returns the selected text as GitHub-flavored Markdown, or `nil` if there is no selection.
    func selectedMarkdown() -> String? {
        guard let textView, let storage = textView.textStorage else { return nil }
        let selection = textView.selectedRange()
        guard selection.length > 0, NSMaxRange(selection) <= storage.length else { return nil }
        let slice = storage.attributedSubstring(from: selection)
        let markdown = MarkdownConverter.markdown(from: slice)
        return markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : markdown
    }

    func replaceContent(with attributed: NSAttributedString, actionName: String = "AI Edit") {
        guard let textView, let storage = textView.textStorage else { return }
        replace(
            range: NSRange(location: 0, length: storage.length),
            with: attributed,
            in: textView,
            actionName: actionName
        )
    }

    func replaceSelection(with attributed: NSAttributedString, actionName: String = "AI Edit") {
        guard let textView, let storage = textView.textStorage else { return }
        let selection = textView.selectedRange()
        let targetRange = selection.length > 0 && NSMaxRange(selection) <= storage.length
            ? selection
            : NSRange(location: 0, length: storage.length)
        replace(range: targetRange, with: attributed, in: textView, actionName: actionName)
    }

    func insertAtTop(_ attributed: NSAttributedString, actionName: String = "AI Insert") {
        guard let textView, let storage = textView.textStorage else { return }
        let payload = NSMutableAttributedString(attributedString: attributed)
        if storage.length > 0 {
            let separator = NSAttributedString(
                string: "\n\n",
                attributes: baseTypingAttributes()
            )
            payload.append(separator)
        }
        replace(
            range: NSRange(location: 0, length: 0),
            with: payload,
            in: textView,
            actionName: actionName
        )
    }

    func insertAtBottom(_ attributed: NSAttributedString, actionName: String = "AI Insert") {
        guard let textView, let storage = textView.textStorage else { return }
        let payload = NSMutableAttributedString()
        if storage.length > 0 {
            let existing = storage.string
            let separator = existing.hasSuffix("\n\n") ? "" : (existing.hasSuffix("\n") ? "\n" : "\n\n")
            if !separator.isEmpty {
                payload.append(NSAttributedString(string: separator, attributes: baseTypingAttributes()))
            }
        }
        payload.append(attributed)
        replace(
            range: NSRange(location: storage.length, length: 0),
            with: payload,
            in: textView,
            actionName: actionName
        )
    }

    private func replace(
        range targetRange: NSRange,
        with replacement: NSAttributedString,
        in textView: NSTextView,
        actionName: String
    ) {
        guard let storage = textView.textStorage else { return }
        let snapshot = storage.attributedSubstring(from: targetRange)
        let undoRange = NSRange(location: targetRange.location, length: replacement.length)
        registerUndo(restoring: snapshot, in: undoRange, actionName: actionName)

        storage.beginEditing()
        storage.replaceCharacters(in: targetRange, with: replacement)
        storage.endEditing()

        let caret = min(targetRange.location + replacement.length, storage.length)
        textView.setSelectedRange(NSRange(location: caret, length: 0))
        textView.didChangeText()
        refresh()
    }

    func findNext() {
        performFind(.next)
    }

    func findPrevious() {
        performFind(.previous)
    }

    private func performFind(_ action: NSFindPanelAction) {
        guard let textView else { return }
        let item = NSMenuItem()
        item.tag = Int(action.rawValue)
        textView.performFindPanelAction(item)
    }

}
