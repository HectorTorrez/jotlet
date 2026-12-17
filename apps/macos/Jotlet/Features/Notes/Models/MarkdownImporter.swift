import AppKit

/// Parses a pragmatic subset of GitHub-flavored Markdown into Jotlet's rich
/// text model: headings, quotes, lists, tasks, and common inline styles.
enum MarkdownImporter {
    static func attributedString(
        from markdown: String,
        fontSize: CGFloat = 16,
        family: EditorFontFamily = .system
    ) -> NSAttributedString {
        let normalized = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var lines = normalized.components(separatedBy: "\n")
        if lines.last == "" {
            lines.removeLast()
        }

        let result = NSMutableAttributedString()
        var sharedList: NSTextList?
        var sharedListKind: ListStyle?
        var sharedListLevel = 0
        var inCodeFence = false

        var outputEntries: [(isCodeLine: Bool, block: Block, raw: String)] = []
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                inCodeFence.toggle()
                continue
            }
            if inCodeFence {
                outputEntries.append((true, Block(), line))
            } else {
                outputEntries.append((false, Block(line: line), line))
            }
        }

        for (index, entry) in outputEntries.enumerated() {
            let lineStart = result.length
            let block = entry.block

            if entry.isCodeLine {
                sharedList = nil
                sharedListKind = nil
                var codeAttributes = NotesTextEditor.baseAttributes(fontSize: fontSize, family: family)
                codeAttributes[.font] = RichTextFont.make(
                    size: fontSize,
                    bold: false,
                    italic: false,
                    code: true,
                    family: family
                )
                codeAttributes[.backgroundColor] = RichTextStyle.codeBackground
                codeAttributes[.jotletCode] = true
                result.append(NSAttributedString(string: entry.raw, attributes: codeAttributes))
                if index < outputEntries.count - 1 {
                    result.append(NSAttributedString(string: "\n", attributes: codeAttributes))
                }
                continue
            }

            let base = baseAttributes(for: block, fontSize: fontSize, family: family)

            let list: NSTextList?
            if let kind = block.list {
                if kind == .ordered || kind == .bullet {
                    if sharedListKind == kind, sharedListLevel == block.level {
                        list = sharedList
                    } else {
                        list = NSTextList(
                            markerFormat: kind == .ordered ? .decimal : .disc,
                            options: 0
                        )
                        sharedList = list
                        sharedListKind = kind
                        sharedListLevel = block.level
                    }
                } else {
                    list = NSTextList(
                        markerFormat: block.isChecked ? .check : .box,
                        options: 0
                    )
                    sharedList = nil
                    sharedListKind = nil
                }
            } else {
                list = nil
                sharedList = nil
                sharedListKind = nil
            }

            for run in inlineRuns(in: block.content) {
                var attributes = base
                let size = block.heading?.size(base: fontSize) ?? fontSize
                let isBold = run.styles.contains(.bold) || block.heading != nil
                let isItalic = run.styles.contains(.italic)
                let isCode = run.styles.contains(.code)

                if isBold || isItalic || isCode {
                    attributes[.font] = RichTextFont.make(
                        size: size,
                        bold: isBold,
                        italic: isItalic,
                        code: isCode,
                        family: family
                    )
                }
                if isCode {
                    attributes[.backgroundColor] = RichTextStyle.codeBackground
                    attributes[.jotletCode] = true
                }
                if run.styles.contains(.strikeThrough) {
                    attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                }
                if run.styles.contains(.underline) {
                    attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
                }
                if let link = run.link.flatMap(RichTextLink.normalized) {
                    attributes[.link] = link
                }

                result.append(NSAttributedString(string: run.text, attributes: attributes))
            }

            if index < outputEntries.count - 1 {
                result.append(NSAttributedString(string: "\n", attributes: base))
            }

            if result.length > lineStart {
                let range = NSRange(location: lineStart, length: result.length - lineStart)
                result.addAttribute(
                    .paragraphStyle,
                    value: paragraphStyle(for: block, list: list),
                    range: range
                )
                if block.isQuote {
                    result.addAttribute(.jotletBlockquote, value: true, range: range)
                }
                if let level = block.heading {
                    result.addAttribute(.jotletHeading, value: level.rawValue, range: range)
                }
            }
        }

        return result
    }

    // MARK: - Blocks

    private struct Block {
        var content: String = ""
        var heading: HeadingLevel?
        var list: ListStyle?
        var isChecked = false
        var isQuote = false
        var level = 0

        init() {}

        init(line: String) {
            var text = line
            while text.hasPrefix(">") {
                isQuote = true
                text = String(text.dropFirst())
                if text.hasPrefix(" ") {
                    text = String(text.dropFirst())
                }
            }

            let leadingSpaces = text.prefix { $0 == " " || $0 == "\t" }.count
            level = min(3, leadingSpaces / 2)
            text = String(text.dropFirst(leadingSpaces))

            if let captures = Self.captures(Self.headingRegex, in: text),
               let level = HeadingLevel(rawValue: captures[0].count) {
                heading = level
                content = captures[1]
                return
            }

            if let captures = Self.captures(Self.taskRegex, in: text) {
                list = .task
                isChecked = captures[0].lowercased() == "x"
                content = captures[1]
                return
            }

            if let captures = Self.captures(Self.bulletRegex, in: text) {
                list = .bullet
                content = captures[0]
                return
            }

            if let captures = Self.captures(Self.orderedRegex, in: text) {
                list = .ordered
                content = captures[0]
                return
            }

            content = text
        }

        private static let headingRegex = try? NSRegularExpression(pattern: #"^(#{1,3})\s+(.*)$"#)
        private static let taskRegex = try? NSRegularExpression(pattern: #"^[-*+]\s+\[([ xX])\]\s*(.*)$"#)
        private static let bulletRegex = try? NSRegularExpression(pattern: #"^[-*+]\s+(.*)$"#)
        private static let orderedRegex = try? NSRegularExpression(pattern: #"^\d+[.)]\s+(.*)$"#)

        private static func captures(_ regex: NSRegularExpression?, in string: String) -> [String]? {
            guard let regex else { return nil }
            let range = NSRange(string.startIndex..., in: string)
            guard let match = regex.firstMatch(in: string, range: range),
                  match.numberOfRanges > 1 else {
                return nil
            }
            return (1..<match.numberOfRanges).map { index in
                guard let range = Range(match.range(at: index), in: string) else { return "" }
                return String(string[range])
            }
        }
    }

    private static func baseAttributes(
        for block: Block,
        fontSize: CGFloat,
        family: EditorFontFamily
    ) -> [NSAttributedString.Key: Any] {
        let size = block.heading?.size(base: fontSize) ?? fontSize
        var attributes: [NSAttributedString.Key: Any] = [
            .font: RichTextFont.make(
                size: size,
                bold: block.heading != nil,
                italic: false,
                code: false,
                family: family
            ),
            .foregroundColor: block.isQuote
                ? RichTextStyle.quoteColor
                : NSColor.labelColor,
        ]
        if block.isQuote {
            attributes[.jotletBlockquote] = true
        }
        if let level = block.heading {
            attributes[.jotletHeading] = level.rawValue
        }
        return attributes
    }

    private static func paragraphStyle(
        for block: Block,
        list: NSTextList?
    ) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = NotesTextEditor.lineSpacing
        style.paragraphSpacingBefore = block.heading?.paragraphSpacingBefore ?? 0
        style.paragraphSpacing = block.heading?.paragraphSpacing ?? 0

        let quoteIndent: CGFloat = block.isQuote ? 16 : 0
        if let list {
            style.textLists = [list]

            let baseIndent = CGFloat(block.level) * 22
            style.firstLineHeadIndent = baseIndent + quoteIndent
            style.headIndent = baseIndent + 22 + quoteIndent
            style.tabStops = [
                NSTextTab(
                    textAlignment: .left,
                    location: baseIndent + 22 + quoteIndent
                )
            ]
        } else if block.isQuote {
            style.headIndent = quoteIndent
            style.firstLineHeadIndent = quoteIndent
        }

        return style
    }

    // MARK: - Inline

    private struct InlineStyles: OptionSet {
        let rawValue: Int

        static let bold = InlineStyles(rawValue: 1 << 0)
        static let italic = InlineStyles(rawValue: 1 << 1)
        static let code = InlineStyles(rawValue: 1 << 2)
        static let strikeThrough = InlineStyles(rawValue: 1 << 3)
        static let underline = InlineStyles(rawValue: 1 << 4)
    }

    private struct InlineRun {
        var text: String
        var styles: InlineStyles = []
        var link: String?
    }

    private static let inlineRegex = try? NSRegularExpression(
        pattern: #"``(.+?)``|`([^`]+)`|\[([^\]]+)\]\(([^)]+)\)|\*\*\*(.+?)\*\*\*|(?<![\p{L}\p{N}])___(.+?)___(?![\p{L}\p{N}])|\*\*(.+?)\*\*|(?<![\p{L}\p{N}])__(.+?)__(?![\p{L}\p{N}])|\*(.+?)\*|(?<![\p{L}\p{N}])_(.+?)_(?![\p{L}\p{N}])|~~(.+?)~~|<u>(.+?)</u>"#
    )

    private static let maxInlineDepth = 8

    private static func inlineRuns(
        in string: String,
        inheritedStyles: InlineStyles = [],
        inheritedLink: String? = nil,
        depth: Int = 0
    ) -> [InlineRun] {
        guard depth < maxInlineDepth, let regex = inlineRegex else {
            return [InlineRun(text: unescaped(string), styles: inheritedStyles, link: inheritedLink)]
        }

        let nsString = string as NSString
        var runs: [InlineRun] = []
        var cursor = 0

        for match in regex.matches(
            in: string,
            range: NSRange(location: 0, length: nsString.length)
        ) {
            if match.range.location > cursor {
                runs.append(InlineRun(
                    text: unescaped(nsString.substring(
                        with: NSRange(location: cursor, length: match.range.location - cursor)
                    )),
                    styles: inheritedStyles,
                    link: inheritedLink
                ))
            }

            if match.range(at: 1).location != NSNotFound {
                var codeText = nsString.substring(with: match.range(at: 1))
                if codeText.hasPrefix(" "), codeText.hasSuffix(" "), codeText.count >= 2 {
                    codeText = String(codeText.dropFirst().dropLast())
                }
                runs.append(InlineRun(
                    text: codeText,
                    styles: inheritedStyles.union(.code),
                    link: inheritedLink
                ))
            } else if match.range(at: 2).location != NSNotFound {
                runs.append(InlineRun(
                    text: nsString.substring(with: match.range(at: 2)),
                    styles: inheritedStyles.union(.code),
                    link: inheritedLink
                ))
            } else if match.range(at: 3).location != NSNotFound {
                let inner = nsString.substring(with: match.range(at: 3))
                let url = nsString.substring(with: match.range(at: 4))
                runs.append(contentsOf: inlineRuns(
                    in: inner,
                    inheritedStyles: inheritedStyles,
                    inheritedLink: url,
                    depth: depth + 1
                ))
            } else if match.range(at: 5).location != NSNotFound {
                let inner = nsString.substring(with: match.range(at: 5))
                runs.append(contentsOf: inlineRuns(
                    in: inner,
                    inheritedStyles: inheritedStyles.union([.bold, .italic]),
                    inheritedLink: inheritedLink,
                    depth: depth + 1
                ))
            } else if match.range(at: 6).location != NSNotFound {
                let inner = nsString.substring(with: match.range(at: 6))
                runs.append(contentsOf: inlineRuns(
                    in: inner,
                    inheritedStyles: inheritedStyles.union([.bold, .italic]),
                    inheritedLink: inheritedLink,
                    depth: depth + 1
                ))
            } else if match.range(at: 7).location != NSNotFound {
                let inner = nsString.substring(with: match.range(at: 7))
                runs.append(contentsOf: inlineRuns(
                    in: inner,
                    inheritedStyles: inheritedStyles.union(.bold),
                    inheritedLink: inheritedLink,
                    depth: depth + 1
                ))
            } else if match.range(at: 8).location != NSNotFound {
                let inner = nsString.substring(with: match.range(at: 8))
                runs.append(contentsOf: inlineRuns(
                    in: inner,
                    inheritedStyles: inheritedStyles.union(.bold),
                    inheritedLink: inheritedLink,
                    depth: depth + 1
                ))
            } else if match.range(at: 9).location != NSNotFound {
                let inner = nsString.substring(with: match.range(at: 9))
                runs.append(contentsOf: inlineRuns(
                    in: inner,
                    inheritedStyles: inheritedStyles.union(.italic),
                    inheritedLink: inheritedLink,
                    depth: depth + 1
                ))
            } else if match.range(at: 10).location != NSNotFound {
                let inner = nsString.substring(with: match.range(at: 10))
                runs.append(contentsOf: inlineRuns(
                    in: inner,
                    inheritedStyles: inheritedStyles.union(.italic),
                    inheritedLink: inheritedLink,
                    depth: depth + 1
                ))
            } else if match.range(at: 11).location != NSNotFound {
                let inner = nsString.substring(with: match.range(at: 11))
                runs.append(contentsOf: inlineRuns(
                    in: inner,
                    inheritedStyles: inheritedStyles.union(.strikeThrough),
                    inheritedLink: inheritedLink,
                    depth: depth + 1
                ))
            } else if match.range(at: 12).location != NSNotFound {
                let inner = nsString.substring(with: match.range(at: 12))
                runs.append(contentsOf: inlineRuns(
                    in: inner,
                    inheritedStyles: inheritedStyles.union(.underline),
                    inheritedLink: inheritedLink,
                    depth: depth + 1
                ))
            }

            cursor = NSMaxRange(match.range)
        }

        if cursor < nsString.length {
            runs.append(InlineRun(
                text: unescaped(nsString.substring(from: cursor)),
                styles: inheritedStyles,
                link: inheritedLink
            ))
        }
        return runs
    }

    private static func unescaped(_ value: String) -> String {
        var result = ""
        var escaping = false
        for character in value {
            if escaping {
                result.append(character)
                escaping = false
            } else if character == "\\" {
                escaping = true
            } else {
                result.append(character)
            }
        }
        return result
    }
}
