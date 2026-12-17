import AppKit
import SwiftUI

enum NoteAction: String, CaseIterable, Identifiable {
    case aiAssistant
    case toggleMeeting
    case newNote
    case duplicateNote
    case moveToWorkspace
    case switchWorkspace
    case browseNotes
    case copyNote
    case copyAsMarkdown
    case deleteNote
    case restoreLastDeleted
    case trash

    var id: Self { self }

    var title: String {
        switch self {
        case .aiAssistant: String(localized: "AI Assistant")
        case .toggleMeeting: String(localized: "Record / Summarize Meeting")
        case .newNote: String(localized: "New Note")
        case .duplicateNote: String(localized: "Duplicate Note")
        case .moveToWorkspace: String(localized: "Move to Workspace")
        case .switchWorkspace: String(localized: "Workspaces")
        case .browseNotes: String(localized: "Browse Notes")
        case .copyNote: String(localized: "Copy Note")
        case .copyAsMarkdown: String(localized: "Copy as Markdown")
        case .deleteNote: String(localized: "Delete Note")
        case .restoreLastDeleted: String(localized: "Restore Last Deleted")
        case .trash: String(localized: "Trash")
        }
    }

    var systemImage: String {
        switch self {
        case .aiAssistant: "sparkles"
        case .toggleMeeting: "waveform"
        case .newNote: "square.and.pencil"
        case .duplicateNote: "plus.square.on.square"
        case .moveToWorkspace: "rectangle.portrait.and.arrow.right"
        case .switchWorkspace: "square.stack.3d.up.fill"
        case .browseNotes: "square.stack.fill"
        case .copyNote: "doc.on.doc.fill"
        case .copyAsMarkdown: "doc.plaintext"
        case .deleteNote: "trash.fill"
        case .restoreLastDeleted: "arrow.uturn.backward"
        case .trash: "trash"
        }
    }

    var tint: Color {
        switch self {
        case .aiAssistant: .purple
        case .toggleMeeting: .red
        case .newNote: .orange
        case .duplicateNote: .blue
        case .moveToWorkspace: .indigo
        case .switchWorkspace: .purple
        case .browseNotes: .blue
        case .copyNote: .teal
        case .copyAsMarkdown: .mint
        case .deleteNote: .red
        case .restoreLastDeleted: .indigo
        case .trash: .gray
        }
    }

    var keyboardShortcut: KeyboardShortcut? {
        switch self {
        case .aiAssistant: KeyboardShortcut("j")
        case .toggleMeeting: KeyboardShortcut("r", modifiers: [.command, .shift])
        case .newNote: KeyboardShortcut("n")
        case .duplicateNote: KeyboardShortcut("d", modifiers: [.command, .shift])
        case .moveToWorkspace: KeyboardShortcut("m", modifiers: [.command, .control])
        case .switchWorkspace: KeyboardShortcut("o", modifiers: [.command, .shift])
        case .browseNotes: KeyboardShortcut("p")
        case .copyNote: KeyboardShortcut("c", modifiers: [.command, .shift])
        case .copyAsMarkdown: KeyboardShortcut("m", modifiers: [.command, .shift])
        case .deleteNote: KeyboardShortcut(.delete, modifiers: [.command, .shift])
        case .restoreLastDeleted: nil
        case .trash: KeyboardShortcut("t", modifiers: [.command, .option])
        }
    }

    var shortcutKeys: [String] {
        switch self {
        case .aiAssistant: ["⌘", "J"]
        case .toggleMeeting: ["⇧", "⌘", "R"]
        case .newNote: ["⌘", "N"]
        case .duplicateNote: ["⇧", "⌘", "D"]
        case .moveToWorkspace: ["⌃", "⌘", "M"]
        case .switchWorkspace: ["⇧", "⌘", "O"]
        case .browseNotes: ["⌘", "P"]
        case .copyNote: ["⇧", "⌘", "C"]
        case .copyAsMarkdown: ["⇧", "⌘", "M"]
        case .deleteNote: ["⇧", "⌘", "⌫"]
        case .restoreLastDeleted: []
        case .trash: ["⌥", "⌘", "T"]
        }
    }
}

enum NotesPanel {
    case ai
    case actions
    case notes
    case workspaces
    case moveNote
    case trash
    case storage
}

/// Routes menu-bar commands to the key notes window.
struct NotesCommandHandler {
    var perform: (NoteAction) -> Void
    var showActions: () -> Void
}

extension FocusedValues {
    @Entry var notesCommandHandler: NotesCommandHandler?
    @Entry var richTextController: RichTextController?
}

extension Note {
    func copyToPasteboard(_ pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        pasteboard.setString(content, forType: .string)

        guard let richTextData,
              let attributed = RichTextCoding.attributedString(from: richTextData),
              attributed.length > 0 else {
            return
        }

        let range = NSRange(location: 0, length: attributed.length)
        if let rtf = try? attributed.data(
            from: range,
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        ) {
            pasteboard.setData(rtf, forType: .rtf)
        }
        if let html = try? attributed.data(
            from: range,
            documentAttributes: [.documentType: NSAttributedString.DocumentType.html]
        ) {
            pasteboard.setData(html, forType: .html)
        }
        pasteboard.setData(richTextData, forType: .jotletRichText)
    }

    func copyMarkdownToPasteboard(_ pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        pasteboard.setString(markdown, forType: .string)
    }
}
