import AppKit
import Observation
import SwiftUI

enum SettingsTab: Hashable {
    case appearance
    case editor
    case ai
    case meetings
    case about
}

@MainActor
@Observable
final class SettingsNavigation {
    static let shared = SettingsNavigation()
    var selectedTab: SettingsTab = .appearance
}

struct SettingsView: View {
    let aiService: AIService
    @AppStorage("alwaysOnTop") private var alwaysOnTop = true
    @State private var navigation = SettingsNavigation.shared

    var body: some View {
        TabView(selection: $navigation.selectedTab) {
            AppearanceSettingsView()
                .tabItem { Label("Appearance", systemImage: "paintpalette") }
                .tag(SettingsTab.appearance)
            EditorSettingsView()
                .tabItem { Label("Editor", systemImage: "textformat") }
                .tag(SettingsTab.editor)
            AISettingsView(service: aiService)
                .tabItem { Label("AI", systemImage: "sparkles") }
                .tag(SettingsTab.ai)
            MeetingsSettingsView()
                .tabItem { Label("Meetings", systemImage: "waveform") }
                .tag(SettingsTab.meetings)
            AboutSettingsView()
                .tabItem { Label("About", systemImage: "info.circle") }
                .tag(SettingsTab.about)
        }
        .frame(width: 540, height: 480)
        .background(SettingsWindowLevelAccessor(alwaysOnTop: alwaysOnTop))
    }
}

/// Keeps the Settings window above Jotlet when Jotlet is floating.
private struct SettingsWindowLevelAccessor: NSViewRepresentable {
    let alwaysOnTop: Bool

    func makeNSView(context: Context) -> LevelView {
        let view = LevelView()
        view.alwaysOnTop = alwaysOnTop
        return view
    }

    func updateNSView(_ view: LevelView, context: Context) {
        view.alwaysOnTop = alwaysOnTop
        view.applyLevel()
    }

    final class LevelView: NSView {
        var alwaysOnTop = true

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            applyLevel()
            if let window {
                DispatchQueue.main.async {
                    window.makeKeyAndOrderFront(nil)
                }
            }
        }

        func applyLevel() {
            guard let window else { return }
            window.level = alwaysOnTop
                ? NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
                : .normal
        }
    }
}

private struct AppearanceSettingsView: View {
    @AppStorage(Theme.accentPaletteKey) private var accentPalette: AccentPalette = Theme.defaultAccentPalette
    @AppStorage("fontSize") private var fontSize: Double = 16
    @AppStorage("backgroundOpacity") private var backgroundOpacity: Double = 0.75
    @AppStorage("alwaysOnTop") private var alwaysOnTop = true
    @AppStorage(EditorSettings.fontFamilyKey) private var fontFamily: EditorFontFamily = .system
    @AppStorage(GlobalHotKeyPreset.storageKey)
    private var hotKeyPreset: GlobalHotKeyPreset = .controlOptionB
    @State private var launchesAtLogin = LaunchAtLogin.isEnabled
    private let hotKey = GlobalHotKey.shared

    var body: some View {
        Form {
            Section("Accent") {
                AccentSwatches(selection: $accentPalette)
                    .padding(.vertical, 2)
            }

            Section("Text") {
                TextSizeSlider(fontSize: $fontSize)

                Picker("Font", selection: $fontFamily) {
                    ForEach(EditorFontFamily.allCases) { family in
                        Text(family.title).tag(family)
                    }
                }
                .pickerStyle(.menu)
            }

            Section("Window") {
                Toggle("Float above other apps", isOn: $alwaysOnTop)
                Toggle("Launch at login", isOn: $launchesAtLogin)
                    .onChange(of: launchesAtLogin) { _, enabled in
                        do {
                            try LaunchAtLogin.set(enabled)
                        } catch {
                            launchesAtLogin = LaunchAtLogin.isEnabled
                        }
                    }
                Picker("Global shortcut", selection: $hotKeyPreset) {
                    ForEach(GlobalHotKeyPreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                .pickerStyle(.menu)
                .onChange(of: hotKeyPreset) { _, preset in
                    hotKey.register(preset)
                }

                if hotKey.registrationFailed {
                    Label(
                        "Shortcut unavailable — another app may already use it.",
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                }
            }

            Section("Background") {
                VStack(spacing: 6) {
                    HStack {
                        Text("Opacity")
                        Spacer()
                        Text("\(Int(backgroundOpacity * 100))%")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .contentTransition(.numericText())
                    }
                    Slider(value: $backgroundOpacity, in: 0...1)
                        .controlSize(.small)
                        .accessibilityLabel("Background opacity")
                    HStack {
                        Text("Glass")
                        Spacer()
                        Text("Solid")
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct EditorSettingsView: View {
    @AppStorage(EditorSettings.spellCheckingKey)
    private var checksSpelling = EditorSettings.checksSpellingDefault
    @AppStorage(EditorSettings.spellingCorrectionKey)
    private var correctsSpelling = EditorSettings.correctsSpellingDefault
    @AppStorage(EditorSettings.smartQuotesKey)
    private var usesSmartQuotes = EditorSettings.smartQuotesDefault
    @AppStorage(EditorSettings.smartDashesKey)
    private var usesSmartDashes = EditorSettings.smartDashesDefault
    @AppStorage(EditorSettings.textReplacementKey)
    private var usesTextReplacement = EditorSettings.textReplacementDefault
    @AppStorage(EditorSettings.linkDetectionKey)
    private var detectsLinks = EditorSettings.detectsLinksDefault
    @AppStorage(EditorSettings.formatBarOnSelectionKey)
    private var showsFormatBarOnSelection = EditorSettings.showsFormatBarOnSelectionDefault

    var body: some View {
        Form {
            Section("Spelling") {
                Toggle("Check spelling as you type", isOn: $checksSpelling)
                Toggle("Correct spelling automatically", isOn: $correctsSpelling)
                    .disabled(!checksSpelling)
            }

            Section("Substitutions") {
                Toggle("Smart quotes", isOn: $usesSmartQuotes)
                Toggle("Smart dashes", isOn: $usesSmartDashes)
                Toggle("Text replacement", isOn: $usesTextReplacement)
            }

            Section("Links") {
                Toggle("Detect web links automatically", isOn: $detectsLinks)
            }

            Section("Formatting") {
                Toggle("Show formatting bar when text is selected", isOn: $showsFormatBarOnSelection)
            }
        }
        .formStyle(.grouped)
    }
}

private struct AboutSettingsView: View {
    @State private var copiedPath = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.4.0"
    }

    private var notesURL: URL {
        NotesFileStorage.default.url
    }

    var body: some View {
        VStack(spacing: 18) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 72, height: 72)
                .accessibilityHidden(true)

            VStack(spacing: 4) {
                Text("Jotlet")
                    .font(.system(size: 20, weight: .semibold))
                Text("Version \(version)")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Text("A tiny, glassy, floating notes window for macOS.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            VStack(spacing: 8) {
                Text("Notes are stored in a single JSON file.")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)

                Text(notesURL.path)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)

                HStack(spacing: 8) {
                    Button("Reveal in Finder") {
                        revealNotesFile()
                    }
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(notesURL.path, forType: .string)
                        copiedPath = true
                        Task {
                            try? await Task.sleep(for: .seconds(1.5))
                            copiedPath = false
                        }
                    } label: {
                        Label(
                            copiedPath ? "Copied" : "Copy Path",
                            systemImage: copiedPath ? "checkmark" : "doc.on.doc"
                        )
                        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                    }
                    .animation(Theme.Motion.chrome(reduceMotion: reduceMotion), value: copiedPath)
                }
                .controlSize(.small)
            }
            .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    private func revealNotesFile() {
        if FileManager.default.fileExists(atPath: notesURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([notesURL])
        } else {
            NSWorkspace.shared.open(notesURL.deletingLastPathComponent())
        }
    }
}
