import AppKit
import CoreText
import SwiftUI

/// Registers and resolves the open-source Inter & JetBrains Mono fonts bundled with Jotlet.
enum BundledFonts {
    private nonisolated(unsafe) static var didRegister = false
    private static let lock = NSLock()

    static func registerAll() {
        lock.lock()
        defer { lock.unlock() }
        guard !didRegister else { return }
        didRegister = true

        let names = [
            "InterVariable",
            "InterVariable-Italic",
            "JetBrainsMono-Regular",
            "JetBrainsMono-Bold",
            "JetBrainsMono-Italic",
            "JetBrainsMono-BoldItalic",
        ]

        for name in names {
            let url = Bundle.main.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts")
                ?? Bundle.main.url(forResource: name, withExtension: "ttf")
            guard let url else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    static func inter(size: CGFloat, bold: Bool = false, italic: Bool = false) -> NSFont {
        registerAll()
        let postScriptName: String
        switch (bold, italic) {
        case (true, true): postScriptName = "Inter-Italic_Bold-Italic"
        case (true, false): postScriptName = "Inter-Regular_Bold"
        case (false, true): postScriptName = "Inter-Italic"
        case (false, false): postScriptName = "Inter-Regular"
        }
        if let font = NSFont(name: postScriptName, size: size) {
            return font
        }
        let fallback = NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
        if italic {
            return NSFontManager.shared.convert(fallback, toHaveTrait: .italicFontMask)
        }
        return fallback
    }

    static func jetBrainsMono(size: CGFloat, bold: Bool = false, italic: Bool = false) -> NSFont {
        registerAll()
        let postScriptName: String
        switch (bold, italic) {
        case (true, true): postScriptName = "JetBrainsMono-BoldItalic"
        case (true, false): postScriptName = "JetBrainsMono-Bold"
        case (false, true): postScriptName = "JetBrainsMono-Italic"
        case (false, false): postScriptName = "JetBrainsMono-Regular"
        }
        if let font = NSFont(name: postScriptName, size: size) {
            return font
        }
        let fallback = NSFont.monospacedSystemFont(ofSize: size, weight: bold ? .bold : .regular)
        if italic {
            return NSFontManager.shared.convert(fallback, toHaveTrait: .italicFontMask)
        }
        return fallback
    }

    static func swiftUIInter(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        registerAll()
        let name: String
        switch weight {
        case .medium: name = "Inter-Regular_Medium"
        case .semibold: name = "Inter-Regular_SemiBold"
        case .bold: name = "Inter-Regular_Bold"
        default: name = "Inter-Regular"
        }
        if NSFont(name: name, size: size) != nil {
            return .custom(name, size: size)
        }
        return .system(size: size, weight: weight)
    }
}
