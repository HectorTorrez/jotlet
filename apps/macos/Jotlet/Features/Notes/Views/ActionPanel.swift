import SwiftUI

struct ActionPanel: View {
    let store: NotesStore
    let perform: (NoteAction) -> Void

    @Environment(\.themeAccent) private var accent

    var body: some View {
        SearchPanel(
            placeholder: "Search actions",
            emptyMessage: "No matching actions",
            items: NoteAction.allCases,
            rowHeight: 38,
            emptyIcon: "command",
            footerHints: PanelFooter.navigation(enterLabel: String(localized: "Run")),
            matches: { action, query in
                action.title.localizedCaseInsensitiveContains(query)
            },
            isEnabled: isEnabled,
            onSelect: perform
        ) { action in
            HStack(spacing: 10) {
                IconTile(
                    systemName: action.systemImage,
                    tint: iconTint(for: action),
                    isDestructive: action == .deleteNote
                )
                Text(action.title)
                    .font(.system(size: 13, weight: .medium))
                if let detail = detail(for: action) {
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 8)
                if !action.shortcutKeys.isEmpty {
                    KeyCaps(keys: action.shortcutKeys)
                }
            }
        }
        .frame(width: 340)
    }

    private func iconTint(for action: NoteAction) -> Color {
        switch action {
        case .aiAssistant: accent
        case .toggleMeeting: .red
        case .deleteNote: .red
        default: .secondary
        }
    }

    private func isEnabled(_ action: NoteAction) -> Bool {
        switch action {
        case .restoreLastDeleted: store.lastDeleted != nil
        case .copyNote, .copyAsMarkdown, .duplicateNote, .moveToWorkspace: !store.selectedNote.isEmpty
        case .aiAssistant, .toggleMeeting, .newNote, .switchWorkspace, .browseNotes, .deleteNote, .trash: true
        }
    }

    private func detail(for action: NoteAction) -> String? {
        switch action {
        case .restoreLastDeleted: store.lastDeleted?.title
        case .switchWorkspace: store.activeWorkspace.name
        case .moveToWorkspace: store.workspaces.count > 1 ? LocalizedCount.workspaces(store.workspaces.count - 1) : String(localized: "New workspace")
        case .browseNotes: LocalizedCount.notes(store.notes.count)
        case .trash: LocalizedCount.deletedNotes(store.trashCount)
        default: nil
        }
    }
}
