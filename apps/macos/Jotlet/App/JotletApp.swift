import AppKit
import SwiftUI

@main
struct JotletApp: App {
    @State private var store: NotesStore
    @State private var aiService: AIService
    @State private var meetingService: MeetingService
    private let hotKey = GlobalHotKey.shared

    init() {
        BundledFonts.registerAll()

        // XCTest launches Jotlet as the test host; do not treat it as a second instance.
        let isTestHost = LegacyBlinkMigration.isTestHost

        if !isTestHost {
            // Must run before the store loads so upgrading Blink users keep their notes.
            LegacyBlinkMigration.quitRunningLegacyApp()
            LegacyBlinkMigration.migratePreferences()
        }
        let store = NotesStore(storage: .default, seedWelcomeNote: !isTestHost)
        let aiService = AIService()
        let meetingService = MeetingService(aiService: aiService)
        _store = State(initialValue: store)
        _aiService = State(initialValue: aiService)
        _meetingService = State(initialValue: meetingService)

        guard !isTestHost else { return }

        let bundleID = Bundle.main.bundleIdentifier ?? "com.hectortorrez.jotlet"
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }

        if let existing = others.first {
            DispatchQueue.main.async {
                existing.activate()
                NSApp.terminate(nil)
            }
            return
        }

        hotKey.action = { AppWindow.toggle() }
        hotKey.register()
        meetingService.startMonitoring()
    }

    var body: some Scene {
        Window("Jotlet", id: "main") {
            NotesView(
                store: store,
                aiService: aiService,
                meetingService: meetingService
            )
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(WindowSize.restored)
        .windowResizability(.contentMinSize)
        .commands {
            NoteCommands(store: store)
        }

        MenuBarExtra(
            "Jotlet",
            systemImage: meetingService.isRecording ? "record.circle.fill" : "note.text"
        ) {
            JotletMenuBarView(store: store, meetingService: meetingService)
        }

        Settings {
            SettingsView(aiService: aiService)
        }
    }
}
