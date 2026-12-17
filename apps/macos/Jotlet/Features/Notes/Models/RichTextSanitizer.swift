import AppKit

extension NSPasteboard.PasteboardType {
    /// Jotlet's native rich-text payload, so headings, lists, and code survive
    /// copy/paste inside the app even though RTF drops custom attributes.
    static let jotletRichText = NSPasteboard.PasteboardType("com.hectortorrez.jotlet.richtext")
}

/// Normalizes external rich text to the attributes Jotlet actually supports.
/// This keeps pasted notes readable on the glass background and prevents
/// foreign font sizes, colors, and paragraph spacing from leaking into a note.
enum RichTextSanitizer {
    static func richText(
        from pasteboard: NSPasteboard,
        fontSize: CGFloat,
        family: EditorFontFamily
    ) -> NSAttributedString? {
        if let data = pasteboard.data(forType: .jotletRichText),
           let attributed = RichTextCoding.attributedString(from: data) {
            return sanitize(attributed, fontSize: fontSize, family: family)
        }

        if let data = pasteboard.data(forType: .rtf),
           let attributed = try? NSAttributedString(
               data: data,
               options: [.documentType: NSAttributedString.DocumentType.rtf],
               documentAttributes: nil
           ) {
            return sanitize(attributed, fontSize: fontSize, family: family)
        }

        if let data = pasteboard.data(forType: .html),
           let attributed = attributedString(fromHTMLData: data) {
            return sanitize(attributed, fontSize: fontSize, family: family)
        }

        return nil
    }

    /// Parses HTML after stripping tags and CSS `url(...)` references that could
    /// trigger network requests or script execution inside AppKit's HTML importer.
    static func attributedString(fromHTMLData data: Data) -> NSAttributedString? {
        let html = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
        guard let html else { return nil }
        let cleaned = stripExternalResources(fromHTML: html)
        guard let cleanedData = cleaned.data(using: .utf8) else { return nil }
        return try? NSAttributedString(
            data: cleanedData,
            options: [
                .documentType: NSAttributedString.DocumentType.html,
                .characterEncoding: String.Encoding.utf8.rawValue,
            ],
            documentAttributes: nil
        )
    }

    static func stripExternalResources(fromHTML html: String) -> String {
        if let doc = try? XMLDocument(xmlString: html, options: [.documentTidyHTML]),
           let root = doc.rootElement() {
            scrubHTMLElement(root)
            return doc.xmlString(options: [.nodeCompactEmptyElement])
        }

        // Strict regex fallback when XMLDocument cannot tidy malformed HTML.
        var result = html
        for regex in externalResourcePatterns {
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: "")
        }
        return result
    }

    private static let droppedHTMLTags: Set<String> = [
        "script", "style", "iframe", "object", "embed", "video", "audio",
        "picture", "svg", "noscript", "img", "link", "source", "meta", "base",
        "input", "form", "head", "canvas", "applet", "frame", "frameset"
    ]

    private static func scrubHTMLElement(_ element: XMLElement) {
        if let attributes = element.attributes {
            for attr in attributes {
                guard let name = attr.name?.lowercased() else { continue }
                if name == "href", element.name?.lowercased() == "a",
                   let value = attr.stringValue,
                   let normalized = RichTextLink.normalized(value) {
                    attr.stringValue = normalized
                } else {
                    element.removeAttribute(forName: attr.name ?? name)
                }
            }
        }

        guard let children = element.children else { return }
        for child in children.reversed() {
            guard let childElement = child as? XMLElement else { continue }
            let tag = childElement.name?.lowercased() ?? ""
            if droppedHTMLTags.contains(tag) {
                childElement.detach()
            } else {
                scrubHTMLElement(childElement)
            }
        }
    }

    private static let externalResourcePatterns: [NSRegularExpression] = [
        // Paired or unclosed tags whose contents can load external assets or execute scripts.
        #"(?is)<(script|style|iframe|object|embed|video|audio|picture|svg|noscript)\b[^>]*>(?:.*?</\1>|.*$)"#,
        // Void/self-closing tags that reference external URLs.
        #"(?is)<(img|link|source|embed|iframe|meta|base|input)\b[^>]*/?>"#,
        // Strip all style, src, srcset, background, poster, and event-handler attributes.
        #"(?is)\s+(?:style|src|srcset|background|poster|on[a-z]+)\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)"#,
    ].compactMap { try? NSRegularExpression(pattern: $0) }

    static func sanitize(
        _ source: NSAttributedString,
        fontSize: CGFloat,
        family: EditorFontFamily
    ) -> NSAttributedString {
        guard source.length > 0 else { return source }

        let result = NSMutableAttributedString()
        source.enumerateAttributes(
            in: NSRange(location: 0, length: source.length),
            options: []
        ) { attributes, range, _ in
            // Images and file attachments are not supported by the editor.
            guard attributes[.attachment] == nil else { return }
            let text = (source.string as NSString).substring(with: range)
            guard !text.isEmpty else { return }

            let piece = NSMutableAttributedString(string: text)
            piece.addAttributes(
                sanitizedAttributes(attributes, fontSize: fontSize, family: family),
                range: NSRange(location: 0, length: piece.length)
            )
            result.append(piece)
        }
        return result
    }

    private static func sanitizedAttributes(
        _ attributes: [NSAttributedString.Key: Any],
        fontSize: CGFloat,
        family: EditorFontFamily
    ) -> [NSAttributedString.Key: Any] {
        var result: [NSAttributedString.Key: Any] = [:]

        let sourceFont = attributes[.font] as? NSFont
        let traits = sourceFont.map { NSFontManager.shared.traits(of: $0) } ?? []
        let level = (attributes[.jotletHeading] as? Int).flatMap(HeadingLevel.init(rawValue:))
        let isCode = attributes[.jotletCode] != nil
        let isQuote = attributes[.jotletBlockquote] != nil

        result[.font] = RichTextFont.make(
            size: level?.size(base: fontSize) ?? fontSize,
            bold: level != nil || traits.contains(.boldFontMask),
            italic: traits.contains(.italicFontMask),
            code: isCode,
            family: family
        )
        result[.foregroundColor] = isQuote
            ? RichTextStyle.quoteColor
            : NSColor.labelColor
        if isCode {
            result[.backgroundColor] = RichTextStyle.codeBackground
        }

        if let underline = attributes[.underlineStyle] as? Int, underline != 0 {
            result[.underlineStyle] = NSUnderlineStyle.single.rawValue
        }
        if let strikethrough = attributes[.strikethroughStyle] as? Int, strikethrough != 0 {
            result[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
        }
        if let level {
            result[.jotletHeading] = level.rawValue
        }
        if isCode {
            result[.jotletCode] = true
        }
        if isQuote {
            result[.jotletBlockquote] = true
        }
        if let link = attributes[.link] as? URL {
            result[.link] = RichTextLink.normalized(link.absoluteString)
        } else if let link = attributes[.link] as? String {
            result[.link] = RichTextLink.normalized(link)
        }

        result[.paragraphStyle] = sanitizedParagraphStyle(
            attributes[.paragraphStyle] as? NSParagraphStyle,
            isQuote: isQuote,
            level: level
        )
        return result
    }

    private static func sanitizedParagraphStyle(
        _ existing: NSParagraphStyle?,
        isQuote: Bool,
        level: HeadingLevel?
    ) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        if let existing {
            style.setParagraphStyle(existing)
        }

        style.lineSpacing = NotesTextEditor.lineSpacing
        style.lineHeightMultiple = 1
        style.paragraphSpacing = level?.paragraphSpacing ?? 0
        style.paragraphSpacingBefore = level?.paragraphSpacingBefore ?? 0

        let hasList = !style.textLists.isEmpty
        let quoteIndent: CGFloat = isQuote ? 16 : 0
        let existingIndent = existing?.headIndent ?? 22
        let level = hasList ? max(0, Int(((existingIndent - 22) / 22).rounded())) : 0
        let baseIndent = CGFloat(level) * 22
        style.firstLineHeadIndent = baseIndent + quoteIndent
        style.headIndent = (hasList ? baseIndent + 22 : 0) + quoteIndent
        style.tabStops = hasList
            ? [NSTextTab(textAlignment: .left, location: baseIndent + 22 + quoteIndent)]
            : []

        return style
    }
}
