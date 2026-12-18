import AppKit
import SwiftUI

struct JotletMenuBarView: View {
    let store: NotesStore
    let meetingService: MeetingService
    @Environment(\.openWindow) private var openWindow
    @AppStorage("fontSize") private var fontSize: Double = 16
    @AppStorage(EditorSettings.fontFamilyKey) private var fontFamily: EditorFontFamily = .system
    @AppStorage(GlobalHotKeyPreset.storageKey)
    private var hotKeyPreset: GlobalHotKeyPreset = .controlOptionB

    private var isWindowVisibleAndActive: Bool {
        NSApp.isActive && (AppWindow.storedWindow?.isVisible ?? false)
    }

    private var recentNotes: [Note] {
        Array(store.notesByRecency.prefix(5))
    }

    var body: some View {
        Button("\(isWindowVisibleAndActive ? "Hide Jotlet" : "Show Jotlet")  \(hotKeyPreset.title)") {
            if isWindowVisibleAndActive {
                AppWindow.toggle()
            } else {
                showWindow()
            }
        }

        Button("New Note") {
            showWindow()
            store.createNote()
        }
        .keyboardShortcut("n", modifiers: .command)

        if !recentNotes.isEmpty {
            Divider()
            Text(store.activeWorkspace.name)
                .font(.caption)
            ForEach(recentNotes) { note in
                Button {
                    showWindow()
                    store.select(note.id)
                } label: {
                    if note.id == store.selectedID {
                        Label(note.title, systemImage: "checkmark")
                    } else if note.isPinned {
                        Label(note.title, systemImage: "pin")
                    } else {
                        Text(note.title)
                    }
                }
            }
        }

        Divider()

        if meetingService.isRecording {
            Button("Stop & Summarize Meeting (\(meetingService.formattedElapsed))") {
                showWindow()
                meetingService.stopAndSummarize(
                    userNotes: store.selectedNote.markdown,
                    store: store,
                    fontSize: fontSize,
                    fontFamily: fontFamily
                )
            }
            Button("Cancel Meeting Recording") {
                meetingService.cancelMeeting()
            }
        } else if meetingService.isSummarizing {
            Text("Summarizing meeting…")
        } else {
            Button("Record & Summarize Meeting") {
                showWindow()
                meetingService.startMeeting()
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
        }

        Divider()

        SettingsLink {
            Text("Settings…")
        }
        .keyboardShortcut(",", modifiers: .command)

        Divider()

        Button("Quit Jotlet") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q", modifiers: .command)
    }

    private func showWindow() {
        openWindow(id: "main")
        AppWindow.activate()
    }
}
