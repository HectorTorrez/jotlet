import SwiftUI

struct WorkspacesPanel: View {
    let store: NotesStore
    let onSwitch: () -> Void

    @State private var newWorkspaceName = ""
    @State private var renamingID: Workspace.ID?
    @State private var renameDraft = ""
    @State private var pendingDeleteID: Workspace.ID?
    @FocusState private var isNewNameFocused: Bool
    @FocusState private var isInlineRenameFocused: Bool
    @Environment(\.themeAccent) private var accent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var workspaceCountLabel: String {
        LocalizedCount.workspaces(store.workspaces.count)
    }

    var body: some View {
        VStack(spacing: 0) {
            SearchPanel(
                placeholder: "Search workspaces",
                emptyMessage: "No matching workspaces",
                items: store.workspacesByRecency,
                rowHeight: 50,
                listCaption: workspaceCountLabel,
                emptyIcon: "square.stack.3d.up",
                footerHints: PanelFooter.navigation(enterLabel: String(localized: "Switch")),
                matches: { workspace, query in
                    workspace.name.localizedCaseInsensitiveContains(query)
                },
                showsTrailing: { workspace in
                    workspace.id == pendingDeleteID || workspace.id == renamingID
                },
                onSelect: { workspace in
                    guard renamingID == nil, pendingDeleteID != workspace.id else { return }
                    store.selectWorkspace(workspace.id)
                    onSwitch()
                },
                row: { workspace in
                    if pendingDeleteID == workspace.id {
                        HStack(spacing: 8) {
                            Image(systemName: "trash.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.red)
                            Text("Delete “\(workspace.name)” (\(workspace.noteCountLabel))?")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 4)
                        }
                        .padding(.trailing, 108)
                    } else if renamingID == workspace.id {
                        HStack(spacing: 8) {
                            IconTile(
                                systemName: "square.stack.3d.up.fill",
                                tint: accent,
                                size: 26
                            )
                            TextField("Workspace name", text: $renameDraft)
                                .textFieldStyle(.plain)
                                .font(.system(size: 13, weight: .medium))
                                .focused($isInlineRenameFocused)
                                .onSubmit { commitInlineRename(for: workspace.id) }
                                .onExitCommand { cancelInlineRename() }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .background {
                                    RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                                        .fill(Color.primary.opacity(0.06))
                                }
                                .overlay {
                                    RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                                        .strokeBorder(accent.opacity(0.5), lineWidth: 1)
                                }
                        }
                        .padding(.trailing, 54)
                    } else {
                        HStack(spacing: 10) {
                            IconTile(
                                systemName: "square.stack.3d.up.fill",
                                tint: workspace.id == store.selectedWorkspaceID ? accent : .secondary,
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
                            if workspace.id == store.selectedWorkspaceID {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(accent)
                                    .accessibilityLabel("Current workspace")
                            }
                        }
                        .padding(.trailing, 52)
                    }
                },
                trailing: { workspace in
                    ZStack(alignment: .trailing) {
                        if pendingDeleteID == workspace.id {
                            HStack(spacing: 6) {
                                Button("Cancel") { pendingDeleteID = nil }
                                    .foregroundStyle(.secondary)
                                Button("Delete") {
                                    store.deleteWorkspace(workspace.id)
                                    pendingDeleteID = nil
                                }
                                .foregroundStyle(.red)
                            }
                            .font(.system(size: 11.5, weight: .semibold))
                            .buttonStyle(PointerButtonStyle())
                            .transition(.opacity)
                        } else if renamingID == workspace.id {
                            HStack(spacing: 2) {
                                RowActionButton(
                                    systemImage: "checkmark",
                                    help: "Save name",
                                    tint: accent
                                ) {
                                    commitInlineRename(for: workspace.id)
                                }
                                RowActionButton(
                                    systemImage: "xmark",
                                    help: "Cancel",
                                    tint: .secondary
                                ) {
                                    cancelInlineRename()
                                }
                            }
                            .transition(.opacity)
                        } else {
                            HStack(spacing: 0) {
                                RowActionButton(
                                    systemImage: "pencil",
                                    help: "Rename",
                                    tint: .secondary
                                ) {
                                    pendingDeleteID = nil
                                    renameDraft = workspace.name
                                    renamingID = workspace.id
                                    DispatchQueue.main.async {
                                        isInlineRenameFocused = true
                                    }
                                }
                                if store.canDeleteWorkspace {
                                    RowActionButton(
                                        systemImage: "trash",
                                        help: "Delete",
                                        tint: .secondary,
                                        isDestructive: true
                                    ) {
                                        cancelInlineRename()
                                        pendingDeleteID = workspace.id
                                    }
                                }
                            }
                            .transition(.opacity)
                        }
                    }
                    .animation(Theme.Motion.chrome(reduceMotion: reduceMotion), value: pendingDeleteID == workspace.id)
                    .animation(Theme.Motion.chrome(reduceMotion: reduceMotion), value: renamingID == workspace.id)
                }
            )

            Divider()

            newWorkspaceField
        }
        .frame(width: 360)
    }

    private var newWorkspaceField: some View {
        HStack(spacing: 8) {
            Image(systemName: "plus")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isNewNameFocused ? accent : .secondary)
            TextField("New workspace", text: $newWorkspaceName)
                .textFieldStyle(.plain)
                .focused($isNewNameFocused)
                .onSubmit(createWorkspace)
            if !newWorkspaceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button(action: createWorkspace) {
                    Image(systemName: "arrow.turn.down.left")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(accent)
                }
                .buttonStyle(PointerButtonStyle())
                .help("Create workspace")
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
    }

    private func createWorkspace() {
        if store.createWorkspace(named: newWorkspaceName) {
            newWorkspaceName = ""
            onSwitch()
        }
    }

    private func commitInlineRename(for id: Workspace.ID) {
        store.renameWorkspace(id, to: renameDraft)
        cancelInlineRename()
    }

    private func cancelInlineRename() {
        renamingID = nil
        renameDraft = ""
        isInlineRenameFocused = false
    }
}
