import Foundation
import Testing

@testable import Jotlet

struct LegacyBlinkMigrationTests {
    @Test
    func movesBlinkNotesIntoJotletFolder() throws {
        let support = try makeSupportDirectory()
        defer { try? FileManager.default.removeItem(at: support) }

        let legacy = support.appendingPathComponent("Blink", isDirectory: true)
        try FileManager.default.createDirectory(
            at: legacy.appendingPathComponent("Backups"), withIntermediateDirectories: true)
        try Data("legacy".utf8).write(to: legacy.appendingPathComponent("notes.json"))

        let directory = LegacyBlinkMigration.notesDirectory(in: support)

        #expect(directory.lastPathComponent == "Jotlet")
        #expect(try Data(contentsOf: directory.appendingPathComponent("notes.json")) == Data("legacy".utf8))
        #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("Backups").path))
        #expect(!FileManager.default.fileExists(atPath: legacy.path))
    }

    @Test
    func prefersExistingJotletNotes() throws {
        let support = try makeSupportDirectory()
        defer { try? FileManager.default.removeItem(at: support) }

        for (folder, contents) in [("Blink", "legacy"), ("Jotlet", "current")] {
            let dir = support.appendingPathComponent(folder, isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: dir.appendingPathComponent("notes.json"))
        }

        let directory = LegacyBlinkMigration.notesDirectory(in: support)

        #expect(directory.lastPathComponent == "Jotlet")
        #expect(try Data(contentsOf: directory.appendingPathComponent("notes.json")) == Data("current".utf8))
        #expect(FileManager.default.fileExists(atPath: support.appendingPathComponent("Blink/notes.json").path))
    }

    @Test
    func keepsUsingBlinkFolderWhenJotletFolderAlreadyExistsWithoutNotes() throws {
        let support = try makeSupportDirectory()
        defer { try? FileManager.default.removeItem(at: support) }

        let legacy = support.appendingPathComponent("Blink", isDirectory: true)
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        try Data("legacy".utf8).write(to: legacy.appendingPathComponent("notes.json"))
        try FileManager.default.createDirectory(
            at: support.appendingPathComponent("Jotlet"), withIntermediateDirectories: true)

        #expect(LegacyBlinkMigration.notesDirectory(in: support).lastPathComponent == "Blink")
    }

    @Test
    func freshInstallUsesJotletFolder() throws {
        let support = try makeSupportDirectory()
        defer { try? FileManager.default.removeItem(at: support) }

        #expect(LegacyBlinkMigration.notesDirectory(in: support).lastPathComponent == "Jotlet")
    }

    @Test
    func copiesBlinkPreferencesOnceWithoutOverwriting() throws {
        let suite = "JotletMigrationTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let legacy: [String: Any] = [
            "fontSize": 20.0,
            "accentPalette": "orange",
            "NSWindow Frame BlinkMainWindow": "1 2 3 4 0 0 10 10 ",
        ]
        defaults.set("blue", forKey: "accentPalette")

        LegacyBlinkMigration.migratePreferences(into: defaults, from: legacy)

        #expect(defaults.double(forKey: "fontSize") == 20)
        #expect(defaults.string(forKey: "accentPalette") == "blue")
        #expect(defaults.string(forKey: "NSWindow Frame JotletMainWindow") == "1 2 3 4 0 0 10 10 ")

        defaults.set(14.0, forKey: "fontSize")
        LegacyBlinkMigration.migratePreferences(into: defaults, from: legacy)
        #expect(defaults.double(forKey: "fontSize") == 14)
    }

    private func makeSupportDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("JotletMigrationTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
