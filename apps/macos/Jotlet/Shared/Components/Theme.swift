import SwiftUI

/// The colors Jotlet can paint its active and selected states with.
enum AccentPalette: String, CaseIterable, Identifiable {
    case coral
    case amber
    case graphite
    case blue
    case indigo
    case purple
    case pink
    case red
    case orange
    case green
    case teal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .coral: String(localized: "Coral")
        case .amber: String(localized: "Amber")
        case .graphite: String(localized: "Graphite")
        case .blue: String(localized: "Blue")
        case .indigo: String(localized: "Indigo")
        case .purple: String(localized: "Purple")
        case .pink: String(localized: "Pink")
        case .red: String(localized: "Red")
        case .orange: String(localized: "Orange")
        case .green: String(localized: "Green")
        case .teal: String(localized: "Teal")
        }
    }

    var color: Color {
        switch self {
        case .coral: Color(red: 1.0, green: 0.388, blue: 0.388)
        case .amber: Color(red: 0.96, green: 0.62, blue: 0.04)
        case .graphite: .gray
        case .blue: .blue
        case .indigo: .indigo
        case .purple: .purple
        case .pink: .pink
        case .red: .red
        case .orange: .orange
        case .green: .green
        case .teal: .teal
        }
    }

    /// Higher-contrast tint for `.borderedProminent` buttons where `.gray` looks washed out.
    var prominentTint: Color {
        switch self {
        case .coral: Color(red: 0.78, green: 0.16, blue: 0.20)
        case .amber: Color(red: 0.85, green: 0.50, blue: 0.02)
        case .graphite: Color(red: 0.34, green: 0.36, blue: 0.42)
        default: color
        }
    }
}

/// Shared visual language for Jotlet's floating panels and chrome.
enum Theme {
    /// UserDefaults key and default for the selectable accent palette.
    static let accentPaletteKey = "accentPalette"
    static let defaultAccentPalette: AccentPalette = .coral

    enum Radius {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 6
        static let md: CGFloat = 8
        static let lg: CGFloat = 12
    }

    static let rowCornerRadius: CGFloat = Radius.md
    static let fieldCornerRadius: CGFloat = Radius.md
    static let rowSpacing: CGFloat = 2
    static let listPadding: CGFloat = 6

    /// Shared motion tokens tuned for a crisp macOS utility.
    /// Uses a strong ease-out curve (`cubic-bezier(0.23, 1, 0.32, 1)`) so every
    /// response starts fast and settles cleanly under 250ms.
    enum Motion {
        /// Tactile button press feedback (110ms).
        static let press: Animation = .timingCurve(0.23, 1, 0.32, 1, duration: 0.11)
        /// Subtle hover tint/fill changes (140ms).
        static let hover: Animation = .timingCurve(0.23, 1, 0.32, 1, duration: 0.14)
        /// Chrome reveals, toolbars, toasts, and panel state swaps (150ms).
        static let chrome: Animation = .timingCurve(0.23, 1, 0.32, 1, duration: 0.15)
        /// Banners and one-time hints entering from an edge (200ms).
        static let banner: Animation = .timingCurve(0.23, 1, 0.32, 1, duration: 0.20)
        /// Gentle opacity-only fallback when Reduce Motion is enabled (140ms).
        static let reducedFade: Animation = .easeOut(duration: 0.14)

        static func chrome(reduceMotion: Bool) -> Animation {
            reduceMotion ? reducedFade : chrome
        }

        static func banner(reduceMotion: Bool) -> Animation {
            reduceMotion ? reducedFade : banner
        }
    }
}

/// A quiet Title Case section label that sits above a list or form group.
struct SectionCaption: View {
    let text: String

    var body: some View {
        Text(text)
            .font(BundledFonts.swiftUIInter(size: 11.5, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.top, 9)
            .padding(.bottom, 4)
            .accessibilityHidden(true)
    }
}

/// A single keyboard shortcut hint (key cap(s) + label), shared across panel footers.
struct KeyHintItem: View {
    let keys: [String]
    let label: String

    var body: some View {
        HStack(spacing: 5) {
            ForEach(keys, id: \.self) { key in
                Text(key)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 16, minHeight: 16)
                    .padding(.horizontal, 4)
                    .background {
                        RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous)
                            .fill(Color.primary.opacity(0.07))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
                    }
            }
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        }
    }
}

/// A row of keyboard affordances shown at the bottom of a panel, such as
/// `↑↓ Navigate  ↵ Open  esc Close`.
struct PanelFooter: View {
    struct Hint {
        let keys: [String]
        let label: String
    }

    let hints: [Hint]

    var body: some View {
        HStack(spacing: 14) {
            ForEach(hints.indices, id: \.self) { index in
                let hint = hints[index]
                KeyHintItem(keys: hint.keys, label: hint.label)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .accessibilityHidden(true)
    }

    static func navigation(enterLabel: String) -> [Hint] {
        [
            Hint(keys: ["↑", "↓"], label: String(localized: "Navigate")),
            Hint(keys: ["↵"], label: enterLabel),
            Hint(keys: ["esc"], label: String(localized: "Close")),
        ]
    }

    static let navigation: [Hint] = navigation(enterLabel: String(localized: "Open"))
}

/// A centred icon and message shown when a panel has nothing to display.
struct PanelEmptyState: View {
    let systemImage: String
    let message: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 20, weight: .regular))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.tertiary)
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
    }
}

private struct ThemeAccentKey: EnvironmentKey {
    static let defaultValue: Color = Theme.defaultAccentPalette.color
}

extension EnvironmentValues {
    /// The accent chosen in Appearance, inherited by every panel and control.
    var themeAccent: Color {
        get { self[ThemeAccentKey.self] }
        set { self[ThemeAccentKey.self] = newValue }
    }
}

extension View {
    /// Shared frosted-glass surface across floating chrome, toolbars, and banners.
    @ViewBuilder
    func glassSurface(in shape: some Shape, interactive: Bool = false) -> some View {
        if #available(macOS 26, *) {
            glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
                .overlay(shape.stroke(.separator, lineWidth: 0.5))
        }
    }
}
