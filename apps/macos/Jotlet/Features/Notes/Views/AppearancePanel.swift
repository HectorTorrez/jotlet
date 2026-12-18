import SwiftUI

struct AppearancePanel: View {
    @Binding var backgroundOpacity: Double
    @Binding var fontSize: Double

    @AppStorage(Theme.accentPaletteKey) private var accentPalette: AccentPalette = Theme.defaultAccentPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "textformat.size")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accentPalette.color)
                Text("Appearance")
                    .font(.system(size: 13, weight: .semibold))
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider()

            VStack(alignment: .leading, spacing: 18) {
                accentPicker
                BackgroundOpacitySlider(backgroundOpacity: $backgroundOpacity)
                TextSizeSlider(fontSize: $fontSize)
            }
            .padding(16)
        }
        .frame(width: 292)
    }

    private var accentPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Accent")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            AccentSwatches(selection: $accentPalette)
        }
    }
}
