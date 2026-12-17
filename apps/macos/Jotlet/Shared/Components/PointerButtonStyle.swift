import AppKit
import SwiftUI

/// A borderless macOS-native button style with crisp tactile pressed feedback.
/// Follows macOS HIG by keeping the standard arrow cursor on native controls.
struct PointerButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.72 : 1.0)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1.0)
            .animation(reduceMotion ? Theme.Motion.reducedFade : Theme.Motion.press, value: configuration.isPressed)
    }
}

extension View {
    /// Kept for source compatibility; native macOS controls use the standard arrow cursor.
    func pointerCursor(_ enabled: Bool = true) -> some View {
        self
    }
}
