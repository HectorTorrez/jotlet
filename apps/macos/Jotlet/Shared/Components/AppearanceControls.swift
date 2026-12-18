import SwiftUI

/// The accent colour swatches shared by the format bar and Settings.
struct AccentSwatches: View {
    @Binding var selection: AccentPalette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 7) {
            ForEach(AccentPalette.allCases) { palette in
                let isSelected = selection == palette
                Button {
                    selection = palette
                } label: {
                    ZStack {
                        Circle()
                            .fill(palette.color)
                        Circle()
                            .strokeBorder(Color.primary.opacity(0.65), lineWidth: 1.75)
                            .opacity(isSelected ? 1 : 0)
                            .scaleEffect(isSelected || reduceMotion ? 1 : 0.92)
                            .animation(Theme.Motion.chrome(reduceMotion: reduceMotion), value: isSelected)
                    }
                    .frame(width: 16, height: 16)
                    .overlay {
                        Circle()
                            .strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.5)
                    }
                    .contentShape(Circle())
                }
                .buttonStyle(PointerButtonStyle())
                .help(palette.title)
                .accessibilityLabel(palette.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}

/// A compact text-size control used in both appearance surfaces.
struct TextSizeSlider: View {
    @Binding var fontSize: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Text Size")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(fontSize)) pt")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.tertiary)
                    .contentTransition(.numericText())
            }
            Slider(value: $fontSize, in: 12...28, step: 1)
                .controlSize(.small)
                .pointerCursor()
                .accessibilityLabel("Text size")
            HStack {
                Text("A")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                Spacer()
                Text("A")
                    .font(.system(size: 16))
                    .foregroundStyle(.tertiary)
            }
        }
    }
}

/// A compact background-opacity slider shared by AppearancePanel and Settings.
struct BackgroundOpacitySlider: View {
    @Binding var backgroundOpacity: Double
    var title: String = String(localized: "Background")

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(backgroundOpacity * 100))%")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.tertiary)
                    .contentTransition(.numericText())
            }
            Slider(value: $backgroundOpacity, in: 0...1)
                .controlSize(.small)
                .accessibilityLabel("Background opacity")
            HStack {
                Text("Glass")
                Spacer()
                Text("Solid")
            }
            .font(.system(size: 11))
            .foregroundStyle(.tertiary)
        }
    }
}
