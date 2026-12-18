import SwiftUI

/// The floating formatting bar, shown while text is selected or pinned open from
/// the letter button. Mirrors the heading, character-style, list and appearance
/// controls into the note editor.
struct FormatToolbar: View {
    let controller: RichTextController
    @Binding var backgroundOpacity: Double
    @Binding var fontSize: Double
    let onDismiss: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            fullBar
            compactBar
        }
    }

    private var fullBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 0) {
                HeadingMenuButton(controller: controller)

                FormatIconButton(
                    systemImage: "bold",
                    help: String(localized: "Bold"),
                    shortcut: "⌘B",
                    isActive: controller.isBold
                ) {
                    controller.toggleBold()
                }

                FormatIconButton(
                    systemImage: "italic",
                    help: String(localized: "Italic"),
                    shortcut: "⌘I",
                    isActive: controller.isItalic
                ) {
                    controller.toggleItalic()
                }

                FormatIconButton(
                    systemImage: "chevron.left.forwardslash.chevron.right",
                    help: String(localized: "Code"),
                    shortcut: "⌘E",
                    isActive: controller.isCode
                ) {
                    controller.toggleCode()
                }

                LinkButton(controller: controller)

                separator

                FormatIconButton(
                    systemImage: "checklist",
                    help: String(localized: "Task List"),
                    shortcut: "⇧⌘9",
                    isActive: controller.listStyle == .task
                ) {
                    controller.setList(.task)
                }

                ListMenuButton(controller: controller)

                FormatIconButton(
                    systemImage: "text.quote",
                    help: String(localized: "Block Quote"),
                    shortcut: "⌘'",
                    isActive: controller.isBlockquote
                ) {
                    controller.toggleBlockquote()
                }

                separator

                FormatOverflowMenu(controller: controller)
            }
            .padding(3)
            .glassSurface(in: Capsule())

            dismissButton
        }
        .fixedSize()
    }

    private var compactBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 0) {
                HeadingMenuButton(controller: controller)

                FormatIconButton(
                    systemImage: "bold",
                    help: String(localized: "Bold"),
                    shortcut: "⌘B",
                    isActive: controller.isBold
                ) {
                    controller.toggleBold()
                }

                FormatIconButton(
                    systemImage: "italic",
                    help: String(localized: "Italic"),
                    shortcut: "⌘I",
                    isActive: controller.isItalic
                ) {
                    controller.toggleItalic()
                }

                LinkButton(controller: controller)

                FormatIconButton(
                    systemImage: "chevron.left.forwardslash.chevron.right",
                    help: String(localized: "Code"),
                    shortcut: "⌘E",
                    isActive: controller.isCode
                ) {
                    controller.toggleCode()
                }

                FormatOverflowMenu(controller: controller)
            }
            .padding(3)
            .glassSurface(in: Capsule())

            dismissButton
        }
        .fixedSize()
    }

    private var dismissButton: some View {
        Button {
            onDismiss()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 30, height: 30)
                .glassSurface(in: Circle(), interactive: true)
                .contentShape(Circle())
        }
        .buttonStyle(PointerButtonStyle())
        .help("Dismiss (esc)")
        .accessibilityLabel("Dismiss formatting bar")
    }

    private var separator: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.12))
            .frame(width: 1, height: 16)
            .padding(.horizontal, 4)
    }
}

// MARK: - Menu buttons

private struct HeadingMenuButton: View {
    let controller: RichTextController
    @State private var shown = false

    var body: some View {
        Button { shown.toggle() } label: {
            FormatMenuLabel(isActive: controller.heading != nil, isOpen: shown) {
                Text("H").font(.system(size: 14, weight: .semibold, design: .serif))
            }
        }
        .buttonStyle(PointerButtonStyle())
        .popover(isPresented: $shown, arrowEdge: .top) {
            VStack(spacing: 2) {
                ForEach(HeadingLevel.allCases) { level in
                    Button {
                        controller.setHeading(level)
                        shown = false
                    } label: {
                        FormatMenuRow(
                            title: level.title,
                            keys: level.shortcutKeys,
                            isActive: controller.heading == level
                        ) {
                            Text("H\(level.rawValue)")
                                .font(.system(size: CGFloat(15 - level.rawValue), weight: .bold, design: .serif))
                        }
                    }
                    .buttonStyle(PointerButtonStyle())
                }
            }
            .padding(6)
            .frame(width: 230)
        }
        .help("Heading")
        .accessibilityLabel("Heading")
    }
}

private struct ListMenuButton: View {
    let controller: RichTextController
    @State private var shown = false

    var body: some View {
        Button { shown.toggle() } label: {
            FormatMenuLabel(width: 46, isActive: controller.listStyle != nil, isOpen: shown) {
                Image(systemName: controller.listStyle?.systemImage ?? "list.bullet")
                    .font(.system(size: 13, weight: .medium))
            }
        }
        .buttonStyle(PointerButtonStyle())
        .popover(isPresented: $shown, arrowEdge: .top) {
            VStack(spacing: 2) {
                ForEach(ListStyle.allCases) { style in
                    Button {
                        controller.setList(style)
                        shown = false
                    } label: {
                        FormatMenuRow(
                            title: style.title,
                            keys: style.shortcutKeys,
                            isActive: controller.listStyle == style
                        ) {
                            Image(systemName: style.systemImage)
                                .font(.system(size: 13, weight: .medium))
                        }
                    }
                    .buttonStyle(PointerButtonStyle())
                }
            }
            .padding(6)
            .frame(width: 250)
        }
        .help("Lists")
        .accessibilityLabel("Lists")
    }
}

private struct LinkButton: View {
    let controller: RichTextController
    @Environment(\.themeAccent) private var accent
    @AppStorage(Theme.accentPaletteKey) private var accentPalette: AccentPalette = Theme.defaultAccentPalette
    @State private var shown = false
    @State private var isHovering = false
    @State private var url = ""
    @FocusState private var isURLFocused: Bool

    var body: some View {
        Button {
            url = controller.link ?? ""
            shown.toggle()
        } label: {
            Image(systemName: "link")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(linkColor)
                .frame(width: 30, height: 26)
                .background {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(
                            controller.link != nil
                                ? accent.opacity(0.18)
                                : (isHovering && controller.hasSelection ? Color.primary.opacity(0.08) : .clear)
                        )
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PointerButtonStyle())
        .onHover { isHovering = $0 }
        .animation(Theme.Motion.hover, value: isHovering)
        .disabled(!controller.hasSelection)
        .popover(isPresented: $shown, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Link")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                TextField("https://example.com", text: $url)
                    .textFieldStyle(.roundedBorder)
                    .focused($isURLFocused)
                    .onSubmit(apply)
                HStack {
                    if controller.link != nil {
                        Button("Remove", role: .destructive) {
                            controller.applyLink(nil)
                            shown = false
                        }
                        .controlSize(.small)
                    }
                    Spacer()
                    Button("Apply", action: apply)
                        .buttonStyle(.borderedProminent)
                        .tint(accentPalette.prominentTint)
                        .controlSize(.small)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(12)
            .frame(width: 260)
            .onAppear { isURLFocused = true }
        }
        .help(controller.hasSelection ? "Link" : "Select text to add a link")
        .accessibilityLabel("Link")
    }

    private var linkColor: Color {
        if !controller.hasSelection { return .secondary }
        return controller.link != nil ? accent : .primary
    }

    private func apply() {
        controller.applyLink(url)
        shown = false
    }
}

// MARK: - Building blocks

/// Compact overflow for the controls that do not fit in a narrow window.
private struct FormatOverflowMenu: View {
    let controller: RichTextController

    private static let alignments: [(title: String, value: NSTextAlignment, symbol: String)] = [
        (String(localized: "Left"), .left, "text.alignleft"),
        (String(localized: "Center"), .center, "text.aligncenter"),
        (String(localized: "Right"), .right, "text.alignright"),
        (String(localized: "Justify"), .justified, "text.justify"),
    ]

    var body: some View {
        Menu {
            Toggle(
                "Underline",
                isOn: Binding(
                    get: { controller.isUnderlined },
                    set: { _ in controller.toggleUnderline() }
                )
            )
            Toggle(
                "Strikethrough",
                isOn: Binding(
                    get: { controller.isStruckThrough },
                    set: { _ in controller.toggleStrikethrough() }
                )
            )
            Toggle(
                "Block Quote",
                isOn: Binding(
                    get: { controller.isBlockquote },
                    set: { _ in controller.toggleBlockquote() }
                )
            )

            Divider()

            Menu("Alignment") {
                ForEach(Self.alignments, id: \.title) { option in
                    Toggle(
                        option.title,
                        isOn: Binding(
                            get: { controller.alignment == option.value },
                            set: { _ in controller.setAlignment(option.value) }
                        )
                    )
                }
            }

            Menu("List") {
                ForEach(ListStyle.allCases) { style in
                    Toggle(
                        style.title,
                        isOn: Binding(
                            get: { controller.listStyle == style },
                            set: { _ in controller.setList(style) }
                        )
                    )
                }
            }

            Button("Toggle Checklist", systemImage: "checklist") {
                controller.toggleChecklist()
            }
            .disabled(!controller.isChecklist)

            Divider()

            Button("Clear Formatting", systemImage: "eraser") {
                controller.clearFormatting()
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: 30, height: 26)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .pointerCursor()
        .help("More formatting")
        .accessibilityLabel("More formatting")
    }
}

private struct FormatMenuLabel<Glyph: View>: View {
    var width: CGFloat = 44
    var isActive = false
    var isOpen = false
    @ViewBuilder let glyph: () -> Glyph

    @Environment(\.themeAccent) private var accent
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 3) {
            glyph()
            Image(systemName: "chevron.down")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(.secondary)
        }
        .frame(width: width, height: 26)
        .background {
            RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                .fill(hovering || isOpen ? accent.opacity(0.15) : (isActive ? accent.opacity(0.10) : .clear))
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .animation(Theme.Motion.hover, value: hovering)
    }
}

private struct FormatIconButton: View {
    let systemImage: String
    let help: String
    var shortcut: String? = nil
    var isActive = false
    let action: () -> Void

    @Environment(\.themeAccent) private var accent
    @State private var hovering = false

    private var tooltip: String {
        if let shortcut {
            return "\(help) (\(shortcut))"
        }
        return help
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isActive ? accent : .primary)
                .frame(width: 30, height: 26)
                .background {
                    RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                        .fill(hovering || isActive ? accent.opacity(isActive ? 0.18 : 0.12) : .clear)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PointerButtonStyle())
        .onHover { hovering = $0 }
        .animation(Theme.Motion.hover, value: hovering)
        .help(tooltip)
        .accessibilityLabel(help)
    }
}

private struct FormatMenuRow<Leading: View>: View {
    let title: String
    let keys: [String]
    var isActive = false
    @ViewBuilder let leading: () -> Leading

    @Environment(\.themeAccent) private var accent
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            leading()
                .frame(width: 22, height: 18)
            Text(title)
                .font(.system(size: 13, weight: .medium))
            Spacer(minLength: 16)
            if !keys.isEmpty {
                KeyCaps(keys: keys)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 34)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                .fill(hovering || isActive ? accent.opacity(0.15) : .clear)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .animation(Theme.Motion.hover, value: hovering)
    }
}
