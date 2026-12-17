import AppKit
import UniformTypeIdentifiers

enum NoteFileError: LocalizedError {
    case noNotes
    case unreadableFile(String)
    case fileTooLarge(String)

    var errorDescription: String? {
        switch self {
        case .noNotes:
            String(localized: "There are no notes to export or import.")
        case .unreadableFile(let name):
            String(localized: "“\(name)” could not be read as a note.")
        case .fileTooLarge(let name):
            String(localized: "“\(name)” is larger than the 10 MB import limit.")
        }
    }
}

/// Pure file conversion/export/import used by the menu commands and tests.
@MainActor
enum NoteFileService {
    private static let maxImportFileSize = 10 * 1024 * 1024
    static func export(note: Note, to url: URL) throws {
        switch url.pathExtension.lowercased() {
        case "rtf":
            let attributed = attributedString(for: note)
            let data = try attributed.data(
                from: NSRange(location: 0, length: attributed.length),
                documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
            )
            try data.write(to: url, options: .atomic)
        case "html", "htm":
            let attributed = attributedString(for: note)
            let data = try attributed.data(
                from: NSRange(location: 0, length: attributed.length),
                documentAttributes: [.documentType: NSAttributedString.DocumentType.html]
            )
            try data.write(to: url, options: .atomic)
        default:
            try note.markdown.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    @discardableResult
    static func exportAll(store: NotesStore, to directory: URL) throws -> Int {
        let fileManager = FileManager.default
        var count = 0

        for workspace in store.workspaces {
            let notes = workspace.notes.filter { !$0.isEmpty }
            guard !notes.isEmpty else { continue }

            let folder = directory.appendingPathComponent(
                sanitizedFilename(workspace.name, fallback: "Workspace"),
                isDirectory: true
            )
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)

            for note in notes {
                let url = uniqueURL(
                    in: folder,
                    base: sanitizedFilename(note.title),
                    extension: "md"
                )
                try note.markdown.write(to: url, atomically: true, encoding: .utf8)
                count += 1
            }
        }

        guard count > 0 else { throw NoteFileError.noNotes }
        return count
    }

    static func importNotes(
        from urls: [URL],
        now: Date = Date(),
        fontSize: CGFloat = 16,
        family: EditorFontFamily = .system
    ) throws -> [Note] {
        var notes: [Note] = []

        for (index, url) in urls.enumerated() {
            if let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
               let fileSize = values.fileSize,
               fileSize > maxImportFileSize {
                throw NoteFileError.fileTooLarge(url.lastPathComponent)
            }
            let extensionName = url.pathExtension.lowercased()
            let attributed: NSAttributedString

            switch extensionName {
            case "rtf":
                let data = try Data(contentsOf: url)
                guard let parsed = try? NSAttributedString(
                    data: data,
                    options: [.documentType: NSAttributedString.DocumentType.rtf],
                    documentAttributes: nil
                ) else {
                    throw NoteFileError.unreadableFile(url.lastPathComponent)
                }
                attributed = RichTextSanitizer.sanitize(
                    parsed,
                    fontSize: fontSize,
                    family: family
                )
            case "html", "htm":
                let data = try Data(contentsOf: url)
                guard let parsed = RichTextSanitizer.attributedString(fromHTMLData: data) else {
                    throw NoteFileError.unreadableFile(url.lastPathComponent)
                }
                attributed = RichTextSanitizer.sanitize(
                    parsed,
                    fontSize: fontSize,
                    family: family
                )
            case "md", "markdown":
                let source = try String(contentsOf: url, encoding: .utf8)
                let parsed = MarkdownImporter.attributedString(
                    from: source,
                    fontSize: fontSize,
                    family: family
                )
                attributed = RichTextSanitizer.sanitize(
                    parsed,
                    fontSize: fontSize,
                    family: family
                )
            default:
                let source = try String(contentsOf: url, encoding: .utf8)
                attributed = NSAttributedString(
                    string: source,
                    attributes: NotesTextEditor.baseAttributes(
                        fontSize: fontSize,
                        family: family
                    )
                )
            }

            let content = attributed.string
            guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                continue
            }

            notes.append(Note(
                content: content,
                richTextData: RichTextCoding.data(from: attributed),
                createdAt: now.addingTimeInterval(-Double(index) * 0.001)
            ))
        }

        guard !notes.isEmpty else { throw NoteFileError.noNotes }
        return notes
    }

    static func sanitizedFilename(_ value: String, fallback: String = "Untitled") -> String {
        let cleaned = value
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "\\", with: "-")
            .components(separatedBy: .controlCharacters)
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleaned.isEmpty else { return fallback }
        let limited = String(cleaned.prefix(80))
        return limited.hasPrefix(".") ? "_\(limited)" : limited
    }

    private static func attributedString(for note: Note) -> NSAttributedString {
        if let data = note.richTextData,
           let attributed = RichTextCoding.attributedString(from: data),
           attributed.length > 0 {
            return attributed
        }
        return NSAttributedString(
            string: note.content,
            attributes: NotesTextEditor.baseAttributes(
                fontSize: preferredFontSize(),
                family: preferredFontFamily()
            )
        )
    }

    static func preferredFontSize(from defaults: UserDefaults = .standard) -> CGFloat {
        let stored = defaults.double(forKey: "fontSize")
        guard stored > 0 else { return 16 }
        return CGFloat(min(28, max(12, stored)))
    }

    static func preferredFontFamily(from defaults: UserDefaults = .standard) -> EditorFontFamily {
        guard let raw = defaults.string(forKey: EditorSettings.fontFamilyKey),
              let family = EditorFontFamily(rawValue: raw) else {
            return .system
        }
        return family
    }

    private static func uniqueURL(
        in folder: URL,
        base: String,
        extension fileExtension: String
    ) -> URL {
        var candidate = folder.appendingPathComponent("\(base).\(fileExtension)")
        var index = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(base) \(index).\(fileExtension)")
            index += 1
        }
        return candidate
    }
}

/// Menu-driven panels and error presentation.
@MainActor
enum NoteFileActions {
    static func exportSelected(from store: NotesStore) {
        let note = store.selectedNote
        guard !note.isEmpty else {
            NSSound.beep()
            return
        }

        let panel = NSSavePanel()
        panel.title = String(localized: "Export Note")
        panel.prompt = String(localized: "Export")
        panel.nameFieldStringValue = NoteFileService.sanitizedFilename(note.title) + ".md"
        panel.allowedContentTypes = [markdownType, .rtf, .html]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false

        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try NoteFileService.export(note: note, to: url)
        } catch {
            present(error)
        }
    }

    static func exportAll(from store: NotesStore) {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Export All Notes")
        panel.message = String(localized: "Choose a folder for the exported Markdown files.")
        panel.prompt = String(localized: "Export")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false

        guard panel.runModal() == .OK, let directory = panel.url else { return }
        do {
            let count = try NoteFileService.exportAll(store: store, to: directory)
            let alert = NSAlert()
            alert.messageText = String(localized: "Exported \(LocalizedCount.notes(count))")
            alert.informativeText = directory.path
            alert.alertStyle = .informational
            alert.runModal()
        } catch {
            present(error)
        }
    }

    static func importNotes(into store: NotesStore) {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Import Notes")
        panel.message = String(localized: "Choose Markdown, text, RTF, or HTML files.")
        panel.prompt = String(localized: "Import")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [markdownType, .plainText, .rtf, .html]

        guard panel.runModal() == .OK else { return }
        do {
            let notes = try NoteFileService.importNotes(
                from: panel.urls,
                fontSize: NoteFileService.preferredFontSize(),
                family: NoteFileService.preferredFontFamily()
            )
            store.importNotes(notes)
            let alert = NSAlert()
            alert.messageText = String(localized: "Imported \(LocalizedCount.notes(notes.count))")
            alert.alertStyle = .informational
            alert.runModal()
        } catch {
            present(error)
        }
    }

    private static var markdownType: UTType {
        UTType(filenameExtension: "md") ?? .plainText
    }

    private static func present(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = String(localized: "Couldn’t complete the operation")
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.runModal()
    }
}
