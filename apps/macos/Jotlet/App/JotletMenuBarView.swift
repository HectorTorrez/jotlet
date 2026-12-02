import AppKit
import SwiftUI

struct JotletMenuBarView: View {
    let store: NotesStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Show Jotlet") {
            showWindow()
        }

        Button("New Note") {
            showWindow()
            store.createNote()
        }

        Divider()

        SettingsLink {
            Text("Settings…")
        }

        Divider()

        Button("Quit Jotlet") {
            NSApp.terminate(nil)
        }
    }

    private func showWindow() {
        openWindow(id: "main")
        AppWindow.activate()
    }
}
