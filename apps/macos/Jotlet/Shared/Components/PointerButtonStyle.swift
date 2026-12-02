import AppKit
import SwiftUI

/// A borderless button that shows the pointing-hand cursor while hovering, so
/// every enabled control in Jotlet reads as clickable — including inside popovers.
struct PointerButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .pointerCursor(isEnabled)
    }
}

extension View {
    /// Shows the pointing-hand cursor while hovering over this view when `enabled` is `true`.
    func pointerCursor(_ enabled: Bool = true) -> some View {
        self
            .pointerStyle(enabled ? .link : .default)
            .overlay {
                if enabled {
                    PointerCursorOverlay()
                        .allowsHitTesting(false)
                }
            }
    }
}

/// AppKit-backed cursor rect and tracking area so the pointing-hand cursor works
/// reliably inside NSPopover panels, scroll views, and floating windows.
private struct PointerCursorOverlay: NSViewRepresentable {
    func makeNSView(context: Context) -> PointerCursorView {
        PointerCursorView()
    }

    func updateNSView(_ nsView: PointerCursorView, context: Context) {
        nsView.window?.invalidateCursorRects(for: nsView)
    }
}

private final class PointerCursorView: NSView {
    private var trackingArea: NSTrackingArea?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.cursorUpdate, .activeAlways, .inVisibleRect],
            owner: self
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.pointingHand.set()
    }
}
