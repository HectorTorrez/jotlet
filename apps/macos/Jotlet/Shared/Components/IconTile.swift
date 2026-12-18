import SwiftUI

/// A subtle, macOS-native rounded icon badge with a soft translucent tint.
struct IconTile: View {
    let systemName: String
    var tint: Color = .secondary
    var size: CGFloat = 24
    var isDestructive: Bool = false

    var body: some View {
        let effectiveTint: Color = isDestructive ? .red : tint
        let isNeutral = !isDestructive && (tint == .secondary || tint == .gray)
        Image(systemName: systemName)
            .font(.system(size: size * 0.48, weight: .medium))
            .foregroundStyle(isNeutral ? .secondary : effectiveTint)
            .frame(width: size, height: size)
            .background {
                RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                    .fill(isNeutral ? Color.primary.opacity(0.065) : effectiveTint.opacity(0.13))
            }
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                    .strokeBorder(
                        isNeutral ? Color.primary.opacity(0.06) : effectiveTint.opacity(0.14),
                        lineWidth: 0.5
                    )
            }
            .accessibilityHidden(true)
    }
}

/// Renders a shortcut such as ⇧⌘C as individual key caps.
struct KeyCaps: View {
    let keys: [String]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                Text(key)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 18, minHeight: 18)
                    .padding(.horizontal, key.count > 1 ? 4 : 0)
                    .background {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                    }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(keys.joined())
    }
}
