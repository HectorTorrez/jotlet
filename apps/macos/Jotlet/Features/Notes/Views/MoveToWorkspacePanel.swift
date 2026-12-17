import SwiftUI

struct MoveToWorkspacePanel: View {
    let store: NotesStore
    let noteID: Note.ID
    let sourceWorkspaceID: Workspace.ID
    let onMoved: (Workspace) -> Void

    @State private var newWorkspaceName = ""
    @FocusState private var isNewNameFocused: Bool
    @Environment(\.themeAccent) private var accent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var destinationWorkspaces: [Workspace] {
        store.workspacesByRecency.filter { $0.id != sourceWorkspaceID }
    }

    var body: some View {
        VStack(spacing: 0) {
            if destinationWorkspaces.isEmpty {
                PanelEmptyState(
                    systemImage: "square.stack.3d.up",
                    message: "Create a workspace below to move this note"
                )
            } else {
                SearchPanel(
                    placeholder: "Move note to workspace…",
                    emptyMessage: "No matching workspaces",
                    items: destinationWorkspaces,
                    rowHeight: 50,
                    listCaption: LocalizedCount.workspaces(destinationWorkspaces.count),
                    emptyIcon: "square.stack.3d.up",
                    matches: { workspace, query in
                        workspace.name.localizedCaseInsensitiveContains(query)
                    },
                    onSelect: { workspace in
                        if store.moveNote(noteID, to: workspace.id) {
                            onMoved(workspace)
                        }
                    },
                    row: { workspace in
                        HStack(spacing: 10) {
                            IconTile(
                                systemName: "square.stack.3d.up.fill",
                                tint: .indigo,
                                size: 26
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(workspace.name)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(workspace.noteCountLabel)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: "arrow.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                    }
                )
            }

            Divider()

            newWorkspaceField
        }
        .frame(width: 360)
        .onAppear {
            if destinationWorkspaces.isEmpty {
                isNewNameFocused = true
            }
        }
    }

    private var newWorkspaceField: some View {
        HStack(spacing: 8) {
            Image(systemName: "plus")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isNewNameFocused ? accent : .secondary)
            TextField("Move to new workspace", text: $newWorkspaceName)
                .textFieldStyle(.plain)
                .focused($isNewNameFocused)
                .onSubmit(moveToNewWorkspace)
            if !newWorkspaceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button(action: moveToNewWorkspace) {
                    Image(systemName: "arrow.turn.down.left")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(accent)
                }
                .buttonStyle(PointerButtonStyle())
                .help("Create workspace and move note")
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background {
            RoundedRectangle(cornerRadius: Theme.fieldCornerRadius, style: .continuous)
                .fill(Color.primary.opacity(0.055))
        }
        .overlay {
            RoundedRectangle(cornerRadius: Theme.fieldCornerRadius, style: .continuous)
                .strokeBorder(accent.opacity(isNewNameFocused ? 0.5 : 0), lineWidth: 1)
        }
        .padding(10)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isNewNameFocused)
    }

    private func moveToNewWorkspace() {
        if let created = store.moveNote(noteID, toNewWorkspaceNamed: newWorkspaceName) {
            newWorkspaceName = ""
            onMoved(created)
        }
    }
}
