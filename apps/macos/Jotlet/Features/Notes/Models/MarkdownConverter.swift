import AppKit

/// Converts Jotlet's attributed notes to Markdown for copying and export.
enum MarkdownConverter {
    static func markdown(for note: Note) -> String {
        guard let data = note.richTextData,
              let attributed = RichTextCoding.attributedString(from: data),
              attributed.length > 0 else {
            return note.content
        }
        return markdown(from: attributed)
    }

    private enum BlockKind {
        case list
        case quote
        case other
    }

    static func markdown(from attributed: NSAttributedString) -> String {
        guard attributed.length > 0 else { return "" }

        let text = attributed.string as NSString
        var blocks: [(kind: BlockKind, line: String)] = []
        var location = 0
        var orderedCounters: [Int: Int] = [:]

        while location < text.length {
            let paragraph = text.paragraphRange(for: NSRange(location: location, length: 0))
            guard paragraph.length > 0 else { break }

            let attributes = attributed.attributes(at: paragraph.location, effectiveRange: nil)
            let style = attributes[.paragraphStyle] as? NSParagraphStyle
            let level = (attributes[.jotletHeading] as? Int).flatMap(HeadingLevel.init(rawValue:))
            let isQuote = attributes[.jotletBlockquote] != nil
            let list = style?.textLists.first

            var contentRange = paragraph
            while contentRange.length > 0 {
                let last = text.character(at: NSMaxRange(contentRange) - 1)
                guard last == 10 || last == 13 else { break }
                contentRange.length -= 1
            }

            let content = inlineMarkdown(
                in: attributed,
                range: contentRange,
                suppressBold: level != nil
            )

            var prefix = ""
            let kind: BlockKind
            if let level {
                prefix = String(repeating: "#", count: level.rawValue) + " "
                orderedCounters.removeAll()
                kind = isQuote ? .quote : .other
            } else if let list {
                let quoteIndent: CGFloat = isQuote ? 16 : 0
                let extraIndent = max(0, Int((((style?.headIndent ?? 22) - quoteIndent - 22) / 22).rounded()))
                switch list.markerFormat {
                case .decimal:
                    orderedCounters = orderedCounters.filter { $0.key <= extraIndent }
                    let nextNumber = (orderedCounters[extraIndent] ?? 0) + 1
                    orderedCounters[extraIndent] = nextNumber
                    prefix = "\(nextNumber). "
                case .box:
                    prefix = "- [ ] "
                    orderedCounters.removeAll()
                case .check:
                    prefix = "- [x] "
                    orderedCounters.removeAll()
                default:
                    prefix = "- "
                    orderedCounters.removeAll()
                }

                prefix = String(repeating: "    ", count: extraIndent) + prefix
                kind = isQuote ? .quote : .list
            } else {
                orderedCounters.removeAll()
                kind = isQuote ? .quote : .other
            }

            if isQuote {
                prefix = "> " + prefix
            }

            var line = prefix + content
            if prefix.isEmpty {
                line = escapingLeadingBlockMarker(line)
            }
            blocks.append((kind: kind, line: line))
            location = NSMaxRange(paragraph)
        }

        var result = ""
        for (index, block) in blocks.enumerated() {
            if index > 0 {
                let previousKind = blocks[index - 1].kind
                let tight = (previousKind == .list && block.kind == .list)
                    || (previousKind == .quote && block.kind == .quote)
                result.append(tight ? "\n" : "\n\n")
            }
            result.append(block.line)
        }
        return result
    }

    private static func inlineMarkdown(
        in attributed: NSAttributedString,
        range: NSRange,
        suppressBold: Bool
    ) -> String {
        guard range.length > 0 else { return "" }

        let text = attributed.string as NSString
        var pieces: [String] = []

        attributed.enumerateAttributes(in: range, options: []) { attributes, subrange, _ in
            let raw = text.substring(with: subrange)
            let traits = (attributes[.font] as? NSFont).map {
                NSFontManager.shared.traits(of: $0)
            } ?? []
            let isCode = attributes[.jotletCode] != nil

            var value: String
            if isCode {
                let fence = raw.contains("`") ? "``" : "`"
                let padded = raw.contains("`") ? " \(raw) " : raw
                value = "\(fence)\(padded)\(fence)"
            } else {
                value = escapeInline(raw)
                if traits.contains(.italicFontMask) {
                    value = "*\(value)*"
                }
                if !suppressBold, traits.contains(.boldFontMask) {
                    value = "**\(value)**"
                }
            }

            if (attributes[.strikethroughStyle] as? Int ?? 0) != 0 {
                value = "~~\(value)~~"
            }
            if (attributes[.underlineStyle] as? Int ?? 0) != 0 {
                value = "<u>\(value)</u>"
            }

            if let link = attributes[.link] as? URL {
                value = "[\(value)](\(link.absoluteString))"
            } else if let link = attributes[.link] as? String {
                value = "[\(value)](\(link))"
            }

            pieces.append(value)
        }

        return pieces.joined()
    }

    private static func escapeInline(_ value: String) -> String {
        var result = ""
        result.reserveCapacity(value.count)
        for character in value {
            switch character {
            case "\\", "`", "*", "_", "[", "]", "~":
                result.append("\\")
                result.append(character)
            default:
                result.append(character)
            }
        }
        return result
    }

    private static func escapingLeadingBlockMarker(_ line: String) -> String {
        guard let first = line.first else { return line }
        if ["#", ">", "-", "+"].contains(first) {
            return "\\" + line
        }
        if line.range(of: #"^\d+\.\s"#, options: .regularExpression) != nil {
            guard let dot = line.firstIndex(of: ".") else { return line }
            var copy = line
            copy.insert("\\", at: dot)
            return copy
        }
        return line
    }
}

extension Note {
    var markdown: String {
        MarkdownConverter.markdown(for: self)
    }
}
