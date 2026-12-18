import AppKit
import Foundation
import Testing

@testable import Jotlet

@MainActor
@Suite(.serialized)
struct RichTextTests {
    @Test
    func archiveRoundTripsFormattingAndLinks() throws {
        let string = NSMutableAttributedString(string: "Heading\nbody code")
        let fullRange = NSRange(location: 0, length: string.length)
        string.addAttribute(.font, value: NSFont.systemFont(ofSize: 16), range: fullRange)
        string.addAttribute(.jotletHeading, value: HeadingLevel.heading1.rawValue, range: NSRange(location: 0, length: 7))
        string.addAttribute(.jotletBlockquote, value: true, range: NSRange(location: 8, length: 4))
        string.addAttribute(.jotletCode, value: true, range: NSRange(location: 13, length: 4))
        string.addAttribute(.link, value: "https://example.com", range: NSRange(location: 13, length: 4))

        let data = try #require(RichTextCoding.data(from: string))
        let decoded = try #require(RichTextCoding.attributedString(from: data))

        #expect(decoded.string == string.string)
        #expect(decoded.attribute(.jotletHeading, at: 0, effectiveRange: nil) as? Int == 1)
        #expect(decoded.attribute(.jotletBlockquote, at: 8, effectiveRange: nil) as? Bool == true)
        #expect(decoded.attribute(.jotletCode, at: 13, effectiveRange: nil) as? Bool == true)
        #expect(decoded.attribute(.link, at: 13, effectiveRange: nil) as? String == "https://example.com")
    }

    @Test
    func fontBuilderAppliesBoldItalicAndCodeTraits() {
        let bold = RichTextFont.make(size: 16, bold: true, italic: false, code: false)
        #expect(NSFontManager.shared.traits(of: bold).contains(.boldFontMask))

        let italic = RichTextFont.make(size: 16, bold: false, italic: true, code: false)
        #expect(NSFontManager.shared.traits(of: italic).contains(.italicFontMask))

        let code = RichTextFont.make(size: 16, bold: false, italic: false, code: true)
        #expect(code.isFixedPitch)
    }

    @Test
    func textListStylesMapBackFromTheirMarkerFormats() {
        #expect(ListStyle(markerFormat: .decimal) == .ordered)
        #expect(ListStyle(markerFormat: .disc) == .bullet)
        #expect(ListStyle(markerFormat: .box) == .task)
        #expect(ListStyle(markerFormat: .check) == .task)
        #expect(ListStyle(markerFormat: .hyphen) == nil)
    }

    @Test
    func changingBaseFontSizeRescalesBodyAndHeadingRuns() throws {
        let textView = makeTextView("Body\nHeading")
        let controller = RichTextController()
        controller.baseFontSize = 16
        controller.attach(textView)

        textView.setSelectedRange(NSRange(location: 5, length: 0))
        controller.selectionDidChange()
        controller.setHeading(.heading1)

        controller.baseFontSize = 21
        controller.restyleFonts()

        let storage = try #require(textView.textStorage)
        let body = try #require(storage.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        let heading = try #require(storage.attribute(.font, at: 5, effectiveRange: nil) as? NSFont)

        #expect(body.pointSize == 21)
        #expect(heading.pointSize == HeadingLevel.heading1.size(base: 21))
    }

    @Test
    func caretFormattingUpdatesTypingAttributesWithoutChangingText() throws {
        let textView = makeTextView("Hello")
        let controller = RichTextController()
        controller.baseFontSize = 16
        controller.attach(textView)

        textView.setSelectedRange(NSRange(location: 2, length: 0))
        controller.selectionDidChange()
        controller.toggleBold()

        let typingFont = try #require(textView.typingAttributes[.font] as? NSFont)
        #expect(NSFontManager.shared.traits(of: typingFont).contains(.boldFontMask))

        let storage = try #require(textView.textStorage)
        let storedFont = try #require(storage.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        #expect(NSFontManager.shared.traits(of: storedFont).contains(.boldFontMask) == false)
    }

    @Test
    func formattingIsUndoableAndRedoable() throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        let textView = makeTextView("Hello", in: window)
        textView.allowsUndo = true
        textView.undoManager?.removeAllActions()
        textView.setSelectedRange(NSRange(location: 0, length: 5))

        let controller = RichTextController()
        controller.baseFontSize = 16
        controller.attach(textView)
        controller.selectionDidChange()
        controller.toggleBold()

        #expect(isBold(0, in: textView))

        textView.undoManager?.undo()
        #expect(isBold(0, in: textView) == false)

        textView.undoManager?.redo()
        #expect(isBold(0, in: textView))
    }

    @Test
    func listAndQuoteFormattingShareIndentationWithoutFighting() throws {
        let textView = makeTextView("A list item")
        let controller = RichTextController()
        controller.baseFontSize = 16
        controller.attach(textView)
        controller.selectionDidChange()

        controller.setList(.bullet)
        controller.toggleBlockquote()

        let storage = try #require(textView.textStorage)
        let quotedList = try #require(
            storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        )
        #expect(quotedList.lineSpacing == NotesTextEditor.lineSpacing)
        #expect(quotedList.headIndent == 38)
        #expect(quotedList.firstLineHeadIndent == 16)

        controller.setList(.bullet)

        let quoteOnly = try #require(
            storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        )
        #expect(quoteOnly.headIndent == 16)
        #expect(quoteOnly.firstLineHeadIndent == 16)
    }

    @Test
    func checklistItemsToggleBetweenBoxAndCheck() throws {
        let textView = makeTextView("Task")
        let controller = RichTextController()
        controller.baseFontSize = 16
        controller.attach(textView)
        controller.selectionDidChange()

        controller.setList(.task)
        let storage = try #require(textView.textStorage)
        let boxStyle = try #require(
            storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        )
        #expect(boxStyle.textLists.first?.markerFormat == .box)
        #expect(controller.isChecklist)

        controller.toggleChecklist()
        let checkedStyle = try #require(
            storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        )
        #expect(checkedStyle.textLists.first?.markerFormat == .check)

        controller.toggleChecklist()
        let uncheckedStyle = try #require(
            storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        )
        #expect(uncheckedStyle.textLists.first?.markerFormat == .box)
    }

    @Test
    func codeFormattingAddsAndRemovesItsBackground() throws {
        let textView = makeTextView("code")
        let controller = RichTextController()
        controller.baseFontSize = 16
        controller.attach(textView)
        textView.setSelectedRange(NSRange(location: 0, length: 4))
        controller.selectionDidChange()

        controller.toggleCode()
        let storage = try #require(textView.textStorage)
        #expect(storage.attribute(.backgroundColor, at: 0, effectiveRange: nil) != nil)

        controller.toggleCode()
        #expect(storage.attribute(.backgroundColor, at: 0, effectiveRange: nil) == nil)
    }

    @Test
    func indentationStepsListAndQuoteParagraphs() throws {
        let textView = makeTextView("Item")
        let controller = RichTextController()
        controller.baseFontSize = 16
        controller.attach(textView)
        controller.selectionDidChange()

        controller.setList(.bullet)
        let storage = try #require(textView.textStorage)
        let initial = try #require(
            storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        )
        #expect(initial.headIndent == 22)

        controller.adjustIndent(by: 22)
        let indented = try #require(
            storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        )
        #expect(indented.headIndent == 44)
        #expect(indented.firstLineHeadIndent == 22)
    }

    @Test
    func emptyDocumentCanAdoptAParagraphStyle() throws {
        let textView = makeTextView("")
        let controller = RichTextController()
        controller.baseFontSize = 16
        controller.attach(textView)

        controller.setHeading(.heading2)

        #expect(textView.typingAttributes[.jotletHeading] as? Int == 2)
        let font = try #require(textView.typingAttributes[.font] as? NSFont)
        #expect(font.pointSize == HeadingLevel.heading2.size(base: 16))
    }

    @Test
    func headingSpacingIsAppliedAndRemoved() throws {
        let textView = makeTextView("Title")
        let controller = RichTextController()
        controller.baseFontSize = 16
        controller.attach(textView)
        controller.selectionDidChange()

        controller.setHeading(.heading1)
        let storage = try #require(textView.textStorage)
        let headingStyle = try #require(
            storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        )
        #expect(headingStyle.paragraphSpacingBefore == HeadingLevel.heading1.paragraphSpacingBefore)
        #expect(headingStyle.paragraphSpacing == HeadingLevel.heading1.paragraphSpacing)

        controller.setHeading(.heading1)
        let bodyStyle = try #require(
            storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        )
        #expect(bodyStyle.paragraphSpacingBefore == 0)
        #expect(bodyStyle.paragraphSpacing == 0)
    }

    @Test
    func restyleAddsSpacingToExistingHeadings() throws {
        let source = NSMutableAttributedString(string: "Existing heading")
        let fullRange = NSRange(location: 0, length: source.length)
        source.addAttribute(.font, value: NSFont.systemFont(ofSize: 16), range: fullRange)
        source.addAttribute(
            .jotletHeading,
            value: HeadingLevel.heading2.rawValue,
            range: fullRange
        )

        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        textView.textStorage?.setAttributedString(source)
        let controller = RichTextController()
        controller.baseFontSize = 16
        controller.attach(textView)
        controller.restyleFonts()

        let storage = try #require(textView.textStorage)
        let style = try #require(
            storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        )
        #expect(style.paragraphSpacingBefore == HeadingLevel.heading2.paragraphSpacingBefore)
        #expect(style.paragraphSpacing == HeadingLevel.heading2.paragraphSpacing)
    }

    @Test
    func clearFormattingRemovesCharacterAndParagraphStyles() throws {
        let textView = makeTextView("Plain")
        let controller = RichTextController()
        controller.baseFontSize = 16
        controller.attach(textView)
        controller.selectionDidChange()

        controller.setHeading(.heading2)
        textView.setSelectedRange(NSRange(location: 0, length: 5))
        controller.selectionDidChange()
        controller.toggleBold()
        controller.clearFormatting()

        let storage = try #require(textView.textStorage)
        let font = try #require(storage.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        let style = try #require(
            storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        )

        #expect(storage.attribute(.jotletHeading, at: 0, effectiveRange: nil) == nil)
        #expect(NSFontManager.shared.traits(of: font).contains(.boldFontMask) == false)
        #expect(font.pointSize == 16)
        #expect(style.paragraphSpacing == 0)
        #expect(style.paragraphSpacingBefore == 0)
        #expect(style.textLists.isEmpty)
        #expect(style.lineSpacing == NotesTextEditor.lineSpacing)
    }

    @Test
    func clearFormattingResetsAnEmptyNote() {
        let textView = makeTextView("")
        let controller = RichTextController()
        controller.baseFontSize = 16
        controller.attach(textView)

        controller.setHeading(.heading1)
        controller.clearFormatting()

        #expect(textView.typingAttributes[.jotletHeading] == nil)
        #expect(textView.defaultParagraphStyle?.paragraphSpacingBefore == 0)
    }

    @Test
    func emptyDocumentCanStartAList() throws {
        let window = makeWindow()
        let textView = NotesTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        textView.isRichText = true
        window.contentView = textView
        window.makeFirstResponder(textView)

        let controller = RichTextController()
        controller.baseFontSize = 16
        textView.richTextController = controller
        controller.attach(textView)
        #expect(controller.listStyle == nil)

        controller.setList(.bullet)
        #expect(textView.string.isEmpty)
        #expect(textView.textStorage?.length == 0)
        #expect(textView.defaultParagraphStyle?.textLists.count == 1)
        #expect(controller.listStyle == .bullet)
        textView.insertText("Item", replacementRange: NSRange(location: 0, length: 0))

        let storage = try #require(textView.textStorage)
        let style = try #require(
            storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        )
        #expect(style.textLists.count == 1)
    }

    @Test
    func markdownPrefixesTurnIntoRichTextOnSpace() throws {
        let headingWindow = makeWindow()
        let headingView = NotesTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        headingView.isRichText = true
        headingWindow.contentView = headingView
        headingWindow.makeFirstResponder(headingView)
        let headingController = RichTextController()
        headingController.baseFontSize = 16
        headingView.richTextController = headingController
        headingView.string = "#"
        headingView.setSelectedRange(NSRange(location: 1, length: 0))
        headingController.attach(headingView)
        headingController.selectionDidChange()

        headingView.insertText(" ", replacementRange: NSRange(location: 1, length: 0))
        headingView.insertText("Title", replacementRange: NSRange(location: 0, length: 0))

        #expect(headingView.string == "Title")
        #expect(headingView.textStorage?.attribute(.jotletHeading, at: 0, effectiveRange: nil) as? Int == 1)
        headingWindow.makeFirstResponder(nil)

        let listWindow = makeWindow()
        let listView = NotesTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        listView.isRichText = true
        listWindow.contentView = listView
        listWindow.makeFirstResponder(listView)
        let listController = RichTextController()
        listController.baseFontSize = 16
        listView.richTextController = listController
        listView.string = "1."
        listView.setSelectedRange(NSRange(location: 2, length: 0))
        listController.attach(listView)
        listController.selectionDidChange()

        listView.insertText(" ", replacementRange: NSRange(location: 2, length: 0))
        listView.insertText("Item", replacementRange: NSRange(location: 0, length: 0))

        #expect(listView.string == "Item")
        let storage = try #require(listView.textStorage)
        let style = try #require(
            storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        )
        #expect(style.textLists.first?.markerFormat == .decimal)
    }

    @Test
    func removingHeadingClearsHeadingBold() throws {
        let textView = makeTextView("Title")
        let controller = RichTextController()
        controller.baseFontSize = 16
        controller.attach(textView)
        controller.selectionDidChange()

        controller.setHeading(.heading1)
        #expect(isBold(0, in: textView))

        controller.setHeading(.heading1)
        #expect(isBold(0, in: textView) == false)
        let storage = try #require(textView.textStorage)
        let font = try #require(storage.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        #expect(font.pointSize == 16)
    }

    @Test
    func multiParagraphFormattingPreservesPerParagraphStyles() throws {
        let textView = makeTextView("Bullet\nPlain")
        let controller = RichTextController()
        controller.baseFontSize = 16
        controller.attach(textView)

        textView.setSelectedRange(NSRange(location: 0, length: 0))
        controller.selectionDidChange()
        controller.setList(.bullet)

        textView.setSelectedRange(NSRange(location: 0, length: (textView.string as NSString).length))
        controller.selectionDidChange()
        controller.setAlignment(.center)

        let storage = try #require(textView.textStorage)
        let firstStyle = try #require(
            storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        )
        let secondStyle = try #require(
            storage.attribute(.paragraphStyle, at: 7, effectiveRange: nil) as? NSParagraphStyle
        )
        #expect(firstStyle.alignment == .center)
        #expect(secondStyle.alignment == .center)
        #expect(firstStyle.textLists.first?.markerFormat == .disc)
        #expect(secondStyle.textLists.isEmpty)
    }

    @Test
    func inlineBackticksTurnIntoCodeAndResetTypingAttributes() throws {
        let (window, textView, controller) = makeEditor()
        defer { window.makeFirstResponder(nil) }

        type("Use `let x = 1` here", into: textView)

        #expect(textView.string == "Use let x = 1 here")
        let storage = try #require(textView.textStorage)
        #expect(storage.attribute(.jotletCode, at: 0, effectiveRange: nil) == nil)
        #expect(storage.attribute(.jotletCode, at: 4, effectiveRange: nil) as? Bool == true)
        #expect(storage.attribute(.backgroundColor, at: 4, effectiveRange: nil) != nil)
        let codeFont = try #require(storage.attribute(.font, at: 4, effectiveRange: nil) as? NSFont)
        #expect(codeFont.isFixedPitch)
        #expect(storage.attribute(.jotletCode, at: 14, effectiveRange: nil) == nil)
        #expect(controller.isCode == false)
    }

    @Test
    func inlineBoldItalicStrikethroughAndUnderscoreBoundariesWork() throws {
        let (window, textView, controller) = makeEditor()
        defer { window.makeFirstResponder(nil) }

        type("**bold** *italic* ***both*** ~~gone~~ snake_case_name _under_", into: textView)

        #expect(textView.string == "bold italic both gone snake_case_name under")
        let storage = try #require(textView.textStorage)

        #expect(isBold(0, in: textView))
        #expect(isItalic(0, in: textView) == false)

        #expect(isItalic(5, in: textView))
        #expect(isBold(5, in: textView) == false)

        #expect(isBold(12, in: textView))
        #expect(isItalic(12, in: textView))

        #expect((storage.attribute(.strikethroughStyle, at: 17, effectiveRange: nil) as? Int ?? 0) != 0)
        #expect(isItalic(28, in: textView) == false)
        #expect(isItalic(38, in: textView))
        _ = controller
    }

    @Test
    func escapedInlineDelimitersStayLiteral() throws {
        let (window, textView, controller) = makeEditor()
        defer { window.makeFirstResponder(nil) }

        type(#"\`code` \*italic*"#, into: textView)

        #expect(textView.string == #"\`code` \*italic*"#)
        let storage = try #require(textView.textStorage)
        #expect(storage.attribute(.jotletCode, at: 2, effectiveRange: nil) == nil)
        #expect(isItalic(10, in: textView) == false)
        _ = controller
    }

    @Test
    func blockquotePrefixTurnsIntoBlockquoteOnSpace() throws {
        let (window, textView, controller) = makeEditor()
        defer { window.makeFirstResponder(nil) }

        type("> Quoted line", into: textView)

        #expect(textView.string == "Quoted line")
        let storage = try #require(textView.textStorage)
        #expect(storage.attribute(.jotletBlockquote, at: 0, effectiveRange: nil) as? Bool == true)
        #expect(controller.isBlockquote)
    }

    @Test
    func formattingKeyEquivalentsWorkDirectlyInEditor() throws {
        let (window, textView, controller) = makeEditor("Hello")
        defer { window.makeFirstResponder(nil) }

        textView.setSelectedRange(NSRange(location: 0, length: 5))
        controller.selectionDidChange()

        let boldEvent = try #require(keyEvent("b", modifiers: [.command]))
        #expect(textView.performKeyEquivalent(with: boldEvent))
        #expect(isBold(0, in: textView))

        let italicEvent = try #require(keyEvent("i", modifiers: [.command]))
        #expect(textView.performKeyEquivalent(with: italicEvent))
        #expect(isItalic(0, in: textView))

        let codeEvent = try #require(keyEvent("e", modifiers: [.command]))
        #expect(textView.performKeyEquivalent(with: codeEvent))
        #expect(textView.textStorage?.attribute(.jotletCode, at: 0, effectiveRange: nil) as? Bool == true)

        let strikeEvent = try #require(keyEvent("x", modifiers: [.command, .shift]))
        #expect(textView.performKeyEquivalent(with: strikeEvent))
        #expect((textView.textStorage?.attribute(.strikethroughStyle, at: 0, effectiveRange: nil) as? Int ?? 0) != 0)

        let quoteEvent = try #require(keyEvent("'", modifiers: [.command]))
        #expect(textView.performKeyEquivalent(with: quoteEvent))
        #expect(textView.textStorage?.attribute(.jotletBlockquote, at: 0, effectiveRange: nil) as? Bool == true)

        let h1Event = try #require(keyEvent("1", modifiers: [.command, .option]))
        #expect(textView.performKeyEquivalent(with: h1Event))
        #expect(textView.textStorage?.attribute(.jotletHeading, at: 0, effectiveRange: nil) as? Int == 1)

        let bodyEvent = try #require(keyEvent("0", modifiers: [.command, .option]))
        #expect(textView.performKeyEquivalent(with: bodyEvent))
        #expect(textView.textStorage?.attribute(.jotletHeading, at: 0, effectiveRange: nil) == nil)
    }

    private func makeEditor(_ initial: String = "") -> (NSWindow, NotesTextView, RichTextController) {
        let window = makeWindow()
        let textView = NotesTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        textView.isRichText = true
        textView.allowsUndo = true
        window.contentView = textView
        window.makeFirstResponder(textView)

        let controller = RichTextController()
        controller.baseFontSize = 16
        textView.richTextController = controller
        if !initial.isEmpty {
            textView.string = initial
            textView.textStorage?.setAttributes(
                NotesTextEditor.baseAttributes(fontSize: 16),
                range: NSRange(location: 0, length: (initial as NSString).length)
            )
        } else {
            textView.typingAttributes = NotesTextEditor.baseAttributes(fontSize: 16)
        }
        controller.attach(textView)
        return (window, textView, controller)
    }

    private func type(_ text: String, into textView: NotesTextView) {
        for character in text {
            let range = NSRange(location: textView.selectedRange().location, length: 0)
            textView.insertText(String(character), replacementRange: range)
        }
    }

    private func keyEvent(
        _ characters: String,
        modifiers: NSEvent.ModifierFlags
    ) -> NSEvent? {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false,
            keyCode: 0
        )
    }

    private func makeWindow() -> NSWindow {
        NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
    }

    private func makeTextView(_ string: String, in window: NSWindow? = nil) -> NSTextView {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        if let window {
            window.contentView = textView
        }
        textView.string = string
        textView.textStorage?.setAttributes(
            NotesTextEditor.baseAttributes(fontSize: 16),
            range: NSRange(location: 0, length: (string as NSString).length)
        )
        return textView
    }

    private func isBold(_ index: Int, in textView: NSTextView) -> Bool {
        guard let font = textView.textStorage?.attribute(.font, at: index, effectiveRange: nil) as? NSFont else {
            return false
        }
        return NSFontManager.shared.traits(of: font).contains(.boldFontMask)
    }

    private func isItalic(_ index: Int, in textView: NSTextView) -> Bool {
        guard let font = textView.textStorage?.attribute(.font, at: index, effectiveRange: nil) as? NSFont else {
            return false
        }
        return NSFontManager.shared.traits(of: font).contains(.italicFontMask)
    }
}
