import SwiftUI

/// A keyboard-driven, filterable list shown inside a popover. Every panel in Jotlet
/// is built on this: a rounded search field, an optional section label, keyboard
/// selection, and a footer of keyboard affordances.
struct SearchPanel<Item: Identifiable, Row: View, Trailing: View>: View {
    let placeholder: String
    let emptyMessage: String
    let items: [Item]
    let rowHeight: CGFloat
    var listCaption: String? = nil
    var emptyIcon: String = "magnifyingglass"
    var footerHints: [PanelFooter.Hint] = PanelFooter.navigation
    let matches: (Item, String) -> Bool
    var isEnabled: (Item) -> Bool = { _ in true }
    var showsTrailing: (Item) -> Bool = { _ in false }
    var onQueryChange: ((String) -> Void)? = nil
    let onSelect: (Item) -> Void
    @ViewBuilder let row: (Item) -> Row
    @ViewBuilder let trailing: (Item) -> Trailing

    @State private var query = ""
    @State private var highlightedID: Item.ID?
    @State private var keyboardScrollID: Item.ID?
    @State private var hoveredID: Item.ID?
    @State private var suppressHoverUntil: Date = .distantPast
    @FocusState private var isSearchFocused: Bool
    @Environment(\.themeAccent) private var accent

    private static var maxListHeight: CGFloat { 320 }
    private static var listPadding: CGFloat { Theme.listPadding }

    private var filtered: [Item] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? items : items.filter { matches($0, trimmed) }
    }

    private var selectable: [Item] {
        filtered.filter(isEnabled)
    }

    private var captionText: String? {
        guard let listCaption else { return nil }
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, filtered.count != items.count else {
            return listCaption
        }
        return "\(filtered.count) / \(items.count)"
    }

    var body: some View {
        VStack(spacing: 0) {
            searchField

            if let captionText {
                SectionCaption(text: captionText)
            }

            if filtered.isEmpty {
                VStack(spacing: 0) {
                    Divider()
                    PanelEmptyState(systemImage: emptyIcon, message: emptyMessage)
                }
            } else {
                Divider()
                list
                Divider()
                PanelFooter(hints: footerHints)
            }
        }
        .onAppear {
            isSearchFocused = true
            highlightedID = selectable.first?.id
        }
        .onChange(of: query) { _, newValue in
            highlightedID = selectable.first?.id
            keyboardScrollID = highlightedID
            onQueryChange?(newValue)
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isSearchFocused ? accent : .secondary)
            TextField(placeholder, text: $query)
                .textFieldStyle(.plain)
                .focused($isSearchFocused)
                .onSubmit(selectHighlighted)
                .onKeyPress(.downArrow) { moveHighlight(by: 1); return .handled }
                .onKeyPress(.upArrow) { moveHighlight(by: -1); return .handled }
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(PointerButtonStyle())
                .accessibilityLabel("Clear search")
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
                .strokeBorder(accent.opacity(isSearchFocused ? 0.5 : 0), lineWidth: 1)
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, listCaption == nil ? 10 : 6)
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: Theme.rowSpacing) {
                    ForEach(filtered) { item in
                        let enabled = isEnabled(item)
                        Button {
                            onSelect(item)
                        } label: {
                            row(item)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                                .padding(.leading, 8)
                                .padding(.trailing, 8)
                                .frame(height: rowHeight)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PointerButtonStyle())
                        .disabled(!enabled)
                        .overlay(alignment: .trailing) {
                            let trailingVisible = hoveredID == item.id || highlightedID == item.id || showsTrailing(item)
                            trailing(item)
                                .padding(.trailing, 6)
                                .opacity(trailingVisible ? 1 : 0)
                                .allowsHitTesting(trailingVisible)
                        }
                        .background {
                            RoundedRectangle(cornerRadius: Theme.rowCornerRadius, style: .continuous)
                                .fill(
                                    item.id == highlightedID
                                        ? accent.opacity(0.15)
                                        : (item.id == hoveredID && enabled ? Color.primary.opacity(0.05) : .clear)
                                )
                        }
                        .opacity(enabled ? 1 : 0.4)
                        .onHover { hovering in
                            if hovering {
                                hoveredID = item.id
                                if enabled && Date() >= suppressHoverUntil {
                                    highlightedID = item.id
                                }
                            } else if hoveredID == item.id {
                                hoveredID = nil
                            }
                        }
                        .id(item.id)
                    }
                }
                .padding(Self.listPadding)
            }
            .scrollIndicators(.automatic)
            .frame(height: listHeight)
            .onChange(of: keyboardScrollID) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
    }

    private var listHeight: CGFloat {
        let rows = CGFloat(filtered.count)
        let content = rows * rowHeight + max(0, rows - 1) * Theme.rowSpacing + Self.listPadding * 2
        return min(content, Self.maxListHeight)
    }

    private func moveHighlight(by offset: Int) {
        let ids = selectable.map(\.id)
        guard !ids.isEmpty else { return }
        suppressHoverUntil = Date().addingTimeInterval(0.25)
        guard let current = highlightedID, let index = ids.firstIndex(of: current) else {
            highlightedID = ids.first
            keyboardScrollID = highlightedID
            return
        }
        highlightedID = ids[(index + offset + ids.count) % ids.count]
        keyboardScrollID = highlightedID
    }

    private func selectHighlighted() {
        guard let item = selectable.first(where: { $0.id == highlightedID }) ?? selectable.first else { return }
        onSelect(item)
    }
}

extension SearchPanel where Trailing == EmptyView {
    init(
        placeholder: String,
        emptyMessage: String,
        items: [Item],
        rowHeight: CGFloat,
        listCaption: String? = nil,
        emptyIcon: String = "magnifyingglass",
        footerHints: [PanelFooter.Hint] = PanelFooter.navigation,
        matches: @escaping (Item, String) -> Bool,
        isEnabled: @escaping (Item) -> Bool = { _ in true },
        onSelect: @escaping (Item) -> Void,
        @ViewBuilder row: @escaping (Item) -> Row
    ) {
        self.init(
            placeholder: placeholder,
            emptyMessage: emptyMessage,
            items: items,
            rowHeight: rowHeight,
            listCaption: listCaption,
            emptyIcon: emptyIcon,
            footerHints: footerHints,
            matches: matches,
            isEnabled: isEnabled,
            onSelect: onSelect,
            row: row,
            trailing: { _ in EmptyView() }
        )
    }
}
