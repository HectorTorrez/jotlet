import AppKit
import OSLog

/// One-time upgrade path from the app's previous name, Blink.
///
/// Blink stored notes in `Application Support/Blink/` and preferences under the
/// `com.hectortorrez.blink` defaults domain. Jotlet uses its own folder and bundle
/// identifier, so on first launch it adopts the old notes folder and copies the old
/// preferences across. The old preferences are left in place; nothing is deleted.
enum LegacyBlinkMigration {
    static let legacyBundleID = "com.hectortorrez.blink"
    static let legacyFolderName = "Blink"
    static let folderName = "Jotlet"

    /// XCTest launches Jotlet as its test host; migrations must not run there.
    static let isTestHost = NSClassFromString("XCTestCase") != nil
        || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    private static let migratedDefaultsKey = "didMigrateBlinkPreferences"
    private static let logger = Logger(subsystem: "com.hectortorrez.jotlet", category: "Migration")

    /// Asks a still-running Blink to quit so it can't keep writing to the folder
    /// Jotlet is about to adopt, or hold the global shortcut.
    static func quitRunningLegacyApp(timeout: TimeInterval = 3) {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: legacyBundleID)
        guard !running.isEmpty else { return }
        running.forEach { $0.terminate() }

        let deadline = Date().addingTimeInterval(timeout)
        while running.contains(where: { !$0.isTerminated }), Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
    }

    /// Copies Blink's preferences into Jotlet's defaults once, without overwriting
    /// anything Jotlet has already saved.
    static func migratePreferences(
        into defaults: UserDefaults = .standard,
        from legacyDomain: @autoclosure () -> [String: Any]? = UserDefaults.standard.persistentDomain(
            forName: legacyBundleID)
    ) {
        guard !defaults.bool(forKey: migratedDefaultsKey) else { return }
        defer { defaults.set(true, forKey: migratedDefaultsKey) }

        guard let legacy = legacyDomain() else { return }
        for (key, value) in legacy {
            let newKey = key.replacingOccurrences(of: "BlinkMainWindow", with: "JotletMainWindow")
            if defaults.object(forKey: newKey) == nil {
                defaults.set(value, forKey: newKey)
            }
        }
        logger.info("Migrated \(legacy.count) preferences from Blink")
    }

    /// Returns the folder Jotlet should keep its notes in, moving Blink's folder
    /// into place the first time. If the move can't happen, the old folder keeps
    /// being used so existing notes never appear to vanish.
    static func notesDirectory(
        in support: URL,
        fileManager: FileManager = .default
    ) -> URL {
        let current = support.appendingPathComponent(folderName, isDirectory: true)
        let legacy = support.appendingPathComponent(legacyFolderName, isDirectory: true)

        let notesFile = "notes.json"
        let hasCurrentNotes = fileManager.fileExists(atPath: current.appendingPathComponent(notesFile).path)
        let hasLegacyNotes = fileManager.fileExists(atPath: legacy.appendingPathComponent(notesFile).path)

        guard !hasCurrentNotes, hasLegacyNotes else { return current }
        guard !fileManager.fileExists(atPath: current.path) else { return legacy }

        do {
            try fileManager.moveItem(at: legacy, to: current)
            logger.info("Moved notes from Blink to Jotlet")
            return current
        } catch {
            logger.error("Couldn't move Blink notes: \(error.localizedDescription, privacy: .public)")
            return legacy
        }
    }
}
