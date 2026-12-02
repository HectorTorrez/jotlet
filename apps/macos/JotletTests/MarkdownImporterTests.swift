import AppKit
import Foundation
import Testing

@testable import Jotlet

@MainActor
struct MarkdownImporterTests {
    @Test
    func parsesBlocksAndInlineStyles() throws {
        let source = """
        # Title

        Some **bold** and *italic* with `code` and [link](https://example.com).

        - Bullet
        - [x] Done
        - [ ] Todo
        1. First
        2. Second
        > Quoted
        """

        let attributed = MarkdownImporter.attributedString(
            from: source,
            fontSize: 16,
            family: .system
        )
        let text = attributed.string as NSString

        let titleIndex = text.range(of: "Title").location
        let boldIndex = text.range(of: "bold").location
        let italicIndex = text.range(of: "italic").location
        let codeIndex = text.range(of: "code").location
        let linkIndex = text.range(of: "link").location
        let bulletIndex = text.range(of: "Bullet").location
        let doneIndex = text.range(of: "Done").location
        let todoIndex = text.range(of: "Todo").location
        let firstIndex = text.range(of: "First").location
        let secondIndex = text.range(of: "Second").location
        let quotedIndex = text.range(of: "Quoted").location

        #expect(attributed.attribute(.jotletHeading, at: titleIndex, effectiveRange: nil) as? Int == 1)

        let boldFont = try #require(
            attributed.attribute(.font, at: boldIndex, effectiveRange: nil) as? NSFont
        )
        #expect(NSFontManager.shared.traits(of: boldFont).contains(.boldFontMask))

        let italicFont = try #require(
            attributed.attribute(.font, at: italicIndex, effectiveRange: nil) as? NSFont
        )
        #expect(NSFontManager.shared.traits(of: italicFont).contains(.italicFontMask))

        #expect(attributed.attribute(.jotletCode, at: codeIndex, effectiveRange: nil) as? Bool == true)
        #expect(
            attributed.attribute(.link, at: linkIndex, effectiveRange: nil) as? String
                == "https://example.com"
        )

        #expect(marker(at: bulletIndex, in: attributed) == .disc)
        #expect(marker(at: doneIndex, in: attributed) == .check)
        #expect(marker(at: todoIndex, in: attributed) == .box)
        #expect(marker(at: firstIndex, in: attributed) == .decimal)
        #expect(marker(at: secondIndex, in: attributed) == .decimal)

        let firstList = try #require(paragraphStyle(at: firstIndex, in: attributed)?.textLists.first)
        let secondList = try #require(paragraphStyle(at: secondIndex, in: attributed)?.textLists.first)
        #expect(firstList === secondList)

        #expect(
            attributed.attribute(.jotletBlockquote, at: quotedIndex, effectiveRange: nil) as? Bool
                == true
        )
    }

    @Test
    func leavesPlainTextIntact() {
        let attributed = MarkdownImporter.attributedString(from: "Just text")

        #expect(attributed.string == "Just text")
        #expect(attributed.attribute(.jotletHeading, at: 0, effectiveRange: nil) == nil)
    }

    @Test
    func parsesNestedInlineStylesAndPreservesSnakeCase() throws {
        let source = "***both*** and [**bold link**](https://example.com) and my_var_name"
        let attributed = MarkdownImporter.attributedString(from: source)
        let text = attributed.string as NSString

        #expect(attributed.string == "both and bold link and my_var_name")

        let bothFont = try #require(
            attributed.attribute(.font, at: text.range(of: "both").location, effectiveRange: nil) as? NSFont
        )
        let bothTraits = NSFontManager.shared.traits(of: bothFont)
        #expect(bothTraits.contains(.boldFontMask))
        #expect(bothTraits.contains(.italicFontMask))

        let linkIndex = text.range(of: "bold link").location
        let linkFont = try #require(attributed.attribute(.font, at: linkIndex, effectiveRange: nil) as? NSFont)
        #expect(NSFontManager.shared.traits(of: linkFont).contains(.boldFontMask))
        #expect(attributed.attribute(.link, at: linkIndex, effectiveRange: nil) as? String == "https://example.com")

        let varIndex = text.range(of: "var").location
        let varFont = try #require(attributed.attribute(.font, at: varIndex, effectiveRange: nil) as? NSFont)
        #expect(NSFontManager.shared.traits(of: varFont).contains(.italicFontMask) == false)
    }

    @Test
    func parsesFencedCodeBlocksAsCode() {
        let source = """
        Intro
        ```swift
        let a_b = **not_bold**
        ```
        Outro
        """
        let attributed = MarkdownImporter.attributedString(from: source)
        let text = attributed.string as NSString

        #expect(attributed.string == "Intro\nlet a_b = **not_bold**\nOutro")
        let codeIndex = text.range(of: "let a_b").location
        #expect(attributed.attribute(.jotletCode, at: codeIndex, effectiveRange: nil) as? Bool == true)
    }

    private func paragraphStyle(
        at index: Int,
        in attributed: NSAttributedString
    ) -> NSParagraphStyle? {
        attributed.attribute(.paragraphStyle, at: index, effectiveRange: nil) as? NSParagraphStyle
    }

    private func marker(
        at index: Int,
        in attributed: NSAttributedString
    ) -> NSTextList.MarkerFormat? {
        paragraphStyle(at: index, in: attributed)?.textLists.first?.markerFormat
    }
}
