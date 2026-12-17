import SwiftUI

struct NoteCommands: Commands {
    let store: NotesStore
    @FocusedValue(\.notesCommandHandler) private var handler
    @FocusedValue(\.richTextController) private var format
    @AppStorage("fontSize") private var fontSize: Double = 16
    @AppStorage("alwaysOnTop") private var alwaysOnTop = true

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            button(for: .newNote)
        }

        CommandGroup(after: .importExport) {
            Button("Export Note…") {
                NoteFileActions.exportSelected(from: store)
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            .disabled(store.selectedNote.isEmpty)

            Button("Export All Notes…") {
                NoteFileActions.exportAll(from: store)
            }

            Button("Import Notes…") {
                NoteFileActions.importNotes(into: store)
            }
            .keyboardShortcut("i", modifiers: [.command, .shift])
        }

        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Find…") { format?.showFindPanel() }
                .keyboardShortcut("f")
                .disabled(format == nil)
            Button("Find Next") { format?.findNext() }
                .keyboardShortcut("g")
                .disabled(format == nil)
            Button("Find Previous") { format?.findPrevious() }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(format == nil)
        }

        CommandMenu("Note") {
            Button("Show Actions") { handler?.showActions() }
                .keyboardShortcut("k")
                .disabled(handler == nil)

            button(for: .aiAssistant)
            button(for: .toggleMeeting)

            button(for: .duplicateNote)
                .disabled(store.selectedNote.isEmpty)
            Button(store.selectedNote.isPinned ? "Unpin Note" : "Pin Note") {
                store.togglePin(store.selectedID)
            }
            .keyboardShortcut("p", modifiers: [.command, .option])

            if store.workspaces.count > 1 {
                Menu("Move to Workspace") {
                    ForEach(
                        store.workspaces.filter { $0.id != store.selectedWorkspaceID }
                    ) { workspace in
                        Button(workspace.name) {
                            store.moveNote(store.selectedID, to: workspace.id)
                        }
                    }
                }
            }

            Divider()

            Button("Next Note") { store.selectNextNote() }
                .keyboardShortcut(.downArrow, modifiers: [.command, .option])
                .disabled(store.notes.count < 2)
            Button("Previous Note") { store.selectPreviousNote() }
                .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                .disabled(store.notes.count < 2)

            Divider()

            button(for: .switchWorkspace)
            button(for: .browseNotes)
            Divider()
            button(for: .copyNote)
                .disabled(store.selectedNote.isEmpty)
            button(for: .copyAsMarkdown)
                .disabled(store.selectedNote.isEmpty)
            button(for: .deleteNote)
            button(for: .restoreLastDeleted)
                .disabled(handler == nil || store.lastDeleted == nil)
            button(for: .trash)
        }

        CommandMenu("Format") {
            formatMenu
        }

        CommandGroup(after: .toolbar) {
            Toggle("Float Above Other Apps", isOn: $alwaysOnTop)
        }
    }

    @ViewBuilder
    private var formatMenu: some View {
        Button("Bold") { format?.toggleBold() }
            .keyboardShortcut("b")
            .disabled(format == nil)
        Button("Italic") { format?.toggleItalic() }
            .keyboardShortcut("i")
            .disabled(format == nil)
        Button("Underline") { format?.toggleUnderline() }
            .keyboardShortcut("u")
            .disabled(format == nil)
        Button("Strikethrough") { format?.toggleStrikethrough() }
            .keyboardShortcut("s", modifiers: [.command, .shift])
            .disabled(format == nil)
        Button("Code") { format?.toggleCode() }
            .keyboardShortcut("e")
            .disabled(format == nil)
        Button("Block Quote") { format?.toggleBlockquote() }
            .keyboardShortcut("'")
            .disabled(format == nil)

        Divider()

        ForEach(HeadingLevel.allCases) { level in
            Button(level.title) { format?.setHeading(level) }
                .keyboardShortcut(level.shortcut)
                .disabled(format == nil)
        }

        Divider()

        ForEach(ListStyle.allCases) { style in
            Button(style.title) { format?.setList(style) }
                .keyboardShortcut(style.shortcut)
                .disabled(format == nil)
        }

        Button("Toggle Checklist") { format?.toggleChecklist() }
            .keyboardShortcut("k", modifiers: [.command, .control])
            .disabled(format?.isChecklist != true)

        Button("Clear Formatting") { format?.clearFormatting() }
            .keyboardShortcut("c", modifiers: [.command, .option])
            .disabled(format == nil)

        Divider()

        Button("Increase Indent") { format?.adjustIndent(by: 22) }
            .keyboardShortcut("]", modifiers: [.command])
            .disabled(format?.canAdjustIndent != true)
        Button("Decrease Indent") { format?.adjustIndent(by: -22) }
            .keyboardShortcut("[", modifiers: [.command])
            .disabled(format?.canAdjustIndent != true)

        Divider()

        Button("Increase Text Size") {
            fontSize = min(28, fontSize + 1)
        }
        .keyboardShortcut("=")
        Button("Decrease Text Size") {
            fontSize = max(12, fontSize - 1)
        }
        .keyboardShortcut("-")
        Button("Actual Size") {
            fontSize = 16
        }
        .keyboardShortcut("0")
    }

    private func button(for action: NoteAction) -> some View {
        Button(action.title) { handler?.perform(action) }
            .keyboardShortcut(action.keyboardShortcut)
            .disabled(handler == nil)
    }
}
