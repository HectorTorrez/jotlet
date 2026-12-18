import SwiftUI

struct TrashPanel: View {
    let store: NotesStore
    let onClose: () -> Void

    @State private var confirmingEmpty = false
    @State private var pendingDeleteID: TrashedNote.ID?
    @Environment(\.themeAccent) private var accent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var entries: [TrashedNote] {
        store.trash.sorted { $0.deletedAt > $1.deletedAt }
    }

    private var countLabel: String {
        LocalizedCount.deletedNotes(store.trashCount)
    }

    var body: some View {
        VStack(spacing: 0) {
            SearchPanel(
                placeholder: "Search trash",
                emptyMessage: "Trash is empty",
                items: entries,
                rowHeight: 62,
                listCaption: countLabel,
                emptyIcon: "trash",
                footerHints: PanelFooter.navigation(enterLabel: String(localized: "Restore")),
                matches: { entry, query in
                    entry.note.content.localizedCaseInsensitiveContains(query)
                        || entry.workspaceName.localizedCaseInsensitiveContains(query)
                },
                showsTrailing: { entry in
                    entry.id == pendingDeleteID
                },
                onSelect: { entry in
                    guard pendingDeleteID != entry.id else { return }
                    store.restore(entry.id)
                    onClose()
                },
                row: { entry in
                    if pendingDeleteID == entry.id {
                        HStack(spacing: 8) {
                            Image(systemName: "trash.slash.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.red)
                            Text("Delete permanently?")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.primary)
                            Spacer(minLength: 4)
                        }
                        .padding(.trailing, 108)
                    } else {
                        VStack(alignment: .leading, spacing: 2.5) {
                            Text(entry.note.title)
                                .font(.system(size: 13, weight: .medium))
                                .lineLimit(1)

                            if let preview = previewLine(for: entry.note) {
                                Text(preview)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                            }

                            HStack(spacing: 5) {
                                Text(entry.workspaceName)
                                    .foregroundStyle(accent)
                                Text("·")
                                    .foregroundStyle(.tertiary)
                                Text(relativeDate(entry.deletedAt))
                                    .foregroundStyle(.secondary)
                            }
                            .font(.system(size: 10.5))
                            .lineLimit(1)
                        }
                        .padding(.trailing, 52)
                    }
                },
                trailing: { entry in
                    ZStack(alignment: .trailing) {
                        if pendingDeleteID == entry.id {
                            HStack(spacing: 6) {
                                Button("Cancel") { pendingDeleteID = nil }
                                    .foregroundStyle(.secondary)
                                Button("Delete") {
                                    store.deletePermanently(entry.id)
                                    pendingDeleteID = nil
                                }
                                .foregroundStyle(.red)
                            }
                            .font(.system(size: 11.5, weight: .semibold))
                            .buttonStyle(PointerButtonStyle())
                            .transition(.opacity)
                        } else {
                            HStack(spacing: 0) {
                                RowActionButton(
                                    systemImage: "arrow.uturn.backward",
                                    help: "Restore",
                                    tint: .secondary
                                ) {
                                    store.restore(entry.id)
                                    onClose()
                                }
                                RowActionButton(
                                    systemImage: "trash.slash",
                                    help: "Delete Permanently",
                                    tint: .secondary,
                                    isDestructive: true
                                ) {
                                    pendingDeleteID = entry.id
                                }
                            }
                            .transition(.opacity)
                        }
                    }
                    .animation(Theme.Motion.chrome(reduceMotion: reduceMotion), value: pendingDeleteID == entry.id)
                }
            )

            if !store.trash.isEmpty {
                Divider()
                HStack {
                    Text("Deleted notes are kept across launches.")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                    Spacer()
                    Button("Empty Trash…") {
                        confirmingEmpty = true
                    }
                    .buttonStyle(PointerButtonStyle())
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.red)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
        .frame(width: 380)
        .alert("Empty Trash?", isPresented: $confirmingEmpty) {
            Button("Cancel", role: .cancel) {}
            Button("Empty Trash", role: .destructive) {
                store.emptyTrash()
            }
        } message: {
            Text(
                String(
                    localized: "This permanently deletes \(LocalizedCount.notes(store.trashCount))."
                )
            )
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

    private func relativeDate(_ date: Date) -> String {
        Self.formatter.localizedString(for: date, relativeTo: Date())
    }

    private static let formatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter
    }()
}
