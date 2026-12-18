import AppKit
import SwiftUI

struct NotesBrowser: View {
    let store: NotesStore
    /// Captured when the list opens, so the labels stay put until the next open.
    let listedAt: Date
    let onSelect: (Note.ID) -> Void
    var onMove: ((Note.ID, Workspace) -> Void)? = nil
    var onOpenTrash: (() -> Void)? = nil

    @State private var scope: Scope = .workspace
    @State private var searchQuery = ""
    @Environment(\.themeAccent) private var accent

    private enum Scope: String, CaseIterable, Identifiable, Hashable {
        case workspace
        case all

        var id: String { rawValue }

        var title: String {
            switch self {
            case .workspace: "Workspace"
            case .all: "All Notes"
            }
        }
    }

    private struct NoteResult: Identifiable {
        let workspaceID: Workspace.ID
        let workspaceName: String
        let note: Note

        var id: Note.ID { note.id }
    }

    private var results: [NoteResult] {
        switch scope {
        case .workspace:
            let workspace = store.activeWorkspace
            return store.notesByRecency.map {
                NoteResult(
                    workspaceID: workspace.id,
                    workspaceName: workspace.name,
                    note: $0
                )
            }
        case .all:
            return store.allNotesByRecency.map {
                NoteResult(
                    workspaceID: $0.workspaceID,
                    workspaceName: $0.workspaceName,
                    note: $0.note
                )
            }
        }
    }

    private var caption: String {
        switch scope {
        case .workspace:
            return LocalizedCount.notes(store.notes.count)
        case .all:
            return "\(LocalizedCount.notes(results.count)) · "
                + LocalizedCount.workspaces(store.workspaces.count)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Search Scope", selection: $scope) {
                ForEach(Scope.allCases) { scope in
                    Text(scope.title).tag(scope)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 10)
            .padding(.top, 10)
            .accessibilityLabel("Search scope")

            SearchPanel(
                placeholder: scope == .workspace ? "Search notes" : "Search all notes",
                emptyMessage: "No matching notes",
                items: results,
                rowHeight: 62,
                listCaption: caption,
                emptyIcon: "note.text",
                matches: { result, query in
                    result.note.content.localizedCaseInsensitiveContains(query)
                },
                onQueryChange: { searchQuery = $0 },
                onSelect: { result in
                    if result.workspaceID != store.selectedWorkspaceID {
                        store.selectWorkspace(result.workspaceID)
                    }
                    onSelect(result.note.id)
                },
                row: { result in
                    VStack(alignment: .leading, spacing: 2.5) {
                        HStack(spacing: 5) {
                            if result.note.isPinned {
                                Image(systemName: "pin.fill")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(accent)
                                    .accessibilityHidden(true)
                            }
                            Text(highlightedText(result.note.title, query: searchQuery))
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(result.note.isEmpty ? .secondary : .primary)
                                .lineLimit(1)
                        }
                        if let snippet = matchSnippet(in: result.note, query: searchQuery) {
                            Text(highlightedText(snippet, query: searchQuery))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        } else if let preview = previewLine(for: result.note) {
                            Text(preview)
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                        HStack(spacing: 5) {
                            if scope == .all {
                                Text(result.workspaceName)
                                    .foregroundStyle(accent)
                                Text("·")
                                    .foregroundStyle(.tertiary)
                            }

                            if result.workspaceID == store.selectedWorkspaceID,
                               result.note.id == store.selectedID {
                                Text("Current")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(accent)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background {
                                        Capsule(style: .continuous)
                                            .fill(accent.opacity(0.16))
                                    }
                            } else {
                                Text(OpenedWhen.label(for: result.note.modifiedAt, now: listedAt))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .font(.system(size: 10.5))
                        .lineLimit(1)
                    }
                    .padding(.trailing, store.workspaces.count > 1 ? 76 : 52)
                    .contextMenu {
                        Button(result.note.isPinned ? "Unpin" : "Pin") {
                            store.togglePin(result.note.id)
                        }
                        Button("Duplicate") {
                            store.duplicateNote(result.note.id)
                        }
                        if store.workspaces.count > 1 {
                            Menu("Move to Workspace") {
                                ForEach(
                                    store.workspaces.filter {
                                        $0.id != result.workspaceID
                                    }
                                ) { workspace in
                                    Button(workspace.name) {
                                        move(result.note.id, to: workspace)
                                    }
                                }
                            }
                        }
                        Divider()
                        Button("Delete", role: .destructive) {
                            store.deleteNote(result.note.id)
                        }
                    }
                },
                trailing: { result in
                    HStack(spacing: 0) {
                        if store.workspaces.count > 1 {
                            MoveNoteMenuButton(
                                workspaces: store.workspaces.filter { $0.id != result.workspaceID }
                            ) { workspace in
                                move(result.note.id, to: workspace)
                            }
                        }
                        RowActionButton(
                            systemImage: result.note.isPinned ? "pin.fill" : "pin",
                            help: result.note.isPinned ? "Unpin" : "Pin",
                            tint: result.note.isPinned ? .orange : .secondary
                        ) {
                            store.togglePin(result.note.id)
                        }
                        RowActionButton(
                            systemImage: "trash",
                            help: "Delete",
                            tint: .secondary,
                            isDestructive: true
                        ) {
                            store.deleteNote(result.note.id)
                        }
                    }
                }
            )

            if let onOpenTrash, store.trashCount > 0 {
                Divider()
                HStack {
                    Button {
                        onOpenTrash()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "trash")
                                .font(.system(size: 10.5, weight: .medium))
                            Text("Trash (\(store.trashCount))")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(PointerButtonStyle())
                    .help("Open Trash (⌥⌘T)")
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
            }
        }
        .frame(width: 380)
    }

    private func move(_ noteID: Note.ID, to workspace: Workspace) {
        if store.moveNote(noteID, to: workspace.id) {
            onMove?(noteID, workspace)
        }
    }

    private func previewLine(for note: Note) -> String? {
        let lines = note.content
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard lines.count > 1 else { return nil }
        return lines[1]
    }

    private func matchSnippet(in note: Note, query: String) -> String? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lines = note.content
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard lines.count > 1 else { return nil }
        return lines.dropFirst().first { $0.localizedCaseInsensitiveContains(trimmed) }
    }

    private func highlightedText(_ source: String, query: String) -> AttributedString {
        var attributed = AttributedString(source)
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let range = attributed.range(of: trimmed, options: .caseInsensitive) else {
            return attributed
        }
        attributed[range].foregroundColor = accent
        attributed[range].inlinePresentationIntent = .stronglyEmphasized
        return attributed
    }
}

/// Coarse, localized labels such as “today”, “yesterday”, and “2 days ago”.
@MainActor
private enum OpenedWhen {
    static func label(for date: Date, now: Date) -> String {
        formatter.localizedString(for: date, relativeTo: now)
    }

    private static let formatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter
    }()
}

struct RowActionButton: View {
    let systemImage: String
    let help: String
    let tint: Color
    var isDestructive: Bool = false
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isHovering && isDestructive ? Color.red : tint)
                .frame(width: 24, height: 24)
                .background {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.primary.opacity(isHovering ? 0.08 : 0))
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PointerButtonStyle())
        .help(help)
        .accessibilityLabel(help)
        .onHover { isHovering = $0 }
        .animation(Theme.Motion.hover, value: isHovering)
    }
}

private struct MoveNoteMenuButton: View {
    let workspaces: [Workspace]
    let onMove: (Workspace) -> Void

    var body: some View {
        RowActionButton(
            systemImage: "rectangle.portrait.and.arrow.right",
            help: "Move to Workspace",
            tint: .secondary
        ) {
            presentMenu()
        }
    }

    private func presentMenu() {
        let menu = NSMenu()
        for workspace in workspaces {
            let item = WorkspaceMenuItem(
                title: workspace.name,
                action: #selector(WorkspaceMenuItem.performAction),
                keyEquivalent: ""
            )
            item.handler = { onMove(workspace) }
            item.target = item
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
}

private final class WorkspaceMenuItem: NSMenuItem {
    var handler: (() -> Void)?

    @objc func performAction() {
        handler?()
    }
}
