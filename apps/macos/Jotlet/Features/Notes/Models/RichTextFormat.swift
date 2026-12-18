import AppKit
import SwiftUI

// The raw key strings keep the app's original "blink." prefix on purpose: they are
// written into every saved note's archived rich text, so changing them would
// silently drop headings, code, and quotes from existing notes.
extension NSAttributedString.Key {
    /// Paragraph heading level (`Int`, mirroring `HeadingLevel`). Absent means body text.
    static let jotletHeading = NSAttributedString.Key("blink.heading")
    /// Marks a run as inline code (`Bool`).
    static let jotletCode = NSAttributedString.Key("blink.code")
    /// Marks a paragraph as a block quote (`Bool`).
    static let jotletBlockquote = NSAttributedString.Key("blink.blockquote")
}

/// The paragraph styles offered in the heading menu.
enum HeadingLevel: Int, CaseIterable, Identifiable {
    case heading1 = 1
    case heading2 = 2
    case heading3 = 3

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .heading1: String(localized: "Heading 1")
        case .heading2: String(localized: "Heading 2")
        case .heading3: String(localized: "Heading 3")
        }
    }

    var shortcutKeys: [String] {
        switch self {
        case .heading1: ["⌥", "⌘", "1"]
        case .heading2: ["⌥", "⌘", "2"]
        case .heading3: ["⌥", "⌘", "3"]
        }
    }

    var shortcut: KeyboardShortcut? {
        switch self {
        case .heading1: KeyboardShortcut("1", modifiers: [.command, .option])
        case .heading2: KeyboardShortcut("2", modifiers: [.command, .option])
        case .heading3: KeyboardShortcut("3", modifiers: [.command, .option])
        }
    }

    /// Point size relative to the user's chosen body size (Raycast 2.18 scale: 22/18/16 on 14pt body).
    func size(base: CGFloat) -> CGFloat {
        switch self {
        case .heading1: (base * 1.57).rounded()
        case .heading2: (base * 1.29).rounded()
        case .heading3: (base * 1.14).rounded()
        }
    }

    var paragraphSpacingBefore: CGFloat {
        switch self {
        case .heading1: 24
        case .heading2: 16
        case .heading3: 14
        }
    }

    var paragraphSpacing: CGFloat {
        switch self {
        case .heading1: 8
        case .heading2: 6
        case .heading3: 4
        }
    }
}

/// The list styles offered in the list menu.
enum ListStyle: String, CaseIterable, Identifiable {
    case ordered
    case bullet
    case task

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ordered: String(localized: "Ordered List")
        case .bullet: String(localized: "Bullet List")
        case .task: String(localized: "Task List")
        }
    }

    var systemImage: String {
        switch self {
        case .ordered: "list.number"
        case .bullet: "list.bullet"
        case .task: "checklist"
        }
    }

    var shortcutKeys: [String] {
        switch self {
        case .ordered: ["⇧", "⌘", "7"]
        case .bullet: ["⇧", "⌘", "8"]
        case .task: ["⇧", "⌘", "9"]
        }
    }

    var shortcut: KeyboardShortcut {
        switch self {
        case .ordered: KeyboardShortcut("7", modifiers: [.command, .shift])
        case .bullet: KeyboardShortcut("8", modifiers: [.command, .shift])
        case .task: KeyboardShortcut("9", modifiers: [.command, .shift])
        }
    }

    var markerFormat: NSTextList.MarkerFormat {
        switch self {
        case .ordered: .decimal
        case .bullet: .disc
        case .task: .box
        }
    }

    init?(markerFormat: NSTextList.MarkerFormat) {
        switch markerFormat {
        case .decimal: self = .ordered
        case .disc, .circle, .square: self = .bullet
        case .box, .check: self = .task
        default: return nil
        }
    }
}

/// Shared presentation values for supported rich-text runs.
enum RichTextStyle {
    static var codeBackground: NSColor {
        NSColor.labelColor.withAlphaComponent(0.095)
    }

    static var quoteColor: NSColor {
        .secondaryLabelColor
    }
}

/// Normalizes link text so links always have a safe, supported scheme.
enum RichTextLink {
    private static let allowedSchemes: Set<String> = ["http", "https", "mailto"]

    static func isAllowed(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return allowedSchemes.contains(scheme)
    }

    static func normalized(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        if let url = URL(string: trimmed), let scheme = url.scheme {
            return allowedSchemes.contains(scheme.lowercased()) ? trimmed : nil
        }
        guard let fallback = URL(string: "https://\(trimmed)"),
              isAllowed(fallback) else {
            return nil
        }
        return fallback.absoluteString
    }
}

/// Builds the concrete font for a run from its formatting flags.
enum RichTextFont {
    static func make(
        size: CGFloat,
        bold: Bool,
        italic: Bool,
        code: Bool,
        family: EditorFontFamily = .inter
    ) -> NSFont {
        if code || family == .monospaced {
            return BundledFonts.jetBrainsMono(size: size, bold: bold, italic: italic)
        }
        if family == .inter {
            return BundledFonts.inter(size: size, bold: bold, italic: italic)
        }
        let base = family.font(size: size, bold: bold)
        guard italic else { return base }
        return NSFontManager.shared.convert(base, toHaveTrait: .italicFontMask)
    }
}

/// Persists rich notes as a keyed archive so custom attributes (headings, lists, code)
/// survive a round trip through the JSON store.
enum RichTextCoding {
    static func data(from attributedString: NSAttributedString) -> Data? {
        try? NSKeyedArchiver.archivedData(withRootObject: attributedString, requiringSecureCoding: true)
    }

    static func attributedString(from data: Data) -> NSAttributedString? {
        try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSAttributedString.self, from: data)
    }
}
