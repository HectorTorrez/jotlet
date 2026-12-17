import AppKit
import SwiftUI

struct JotletMenuBarView: View {
    let store: NotesStore
    let meetingService: MeetingService
    @Environment(\.openWindow) private var openWindow
    @AppStorage("fontSize") private var fontSize: Double = 16
    @AppStorage(EditorSettings.fontFamilyKey) private var fontFamily: EditorFontFamily = .system

    var body: some View {
        Button("Show Jotlet") {
            showWindow()
        }

        Button("New Note") {
            showWindow()
            store.createNote()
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
