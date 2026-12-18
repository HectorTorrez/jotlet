import AppKit
import SwiftUI

struct AISettingsView: View {
    let service: AIService

    @AppStorage(AISettings.selectedProviderKey) private var selectedProviderRaw = ""

    private var activeCountText: String {
        let count = service.availableProviders.count
        if service.isDetecting && count == 0 {
            return String(localized: "Checking local agents…")
        }
        if count == 0 {
            return String(localized: "No active agents")
        }
        return count == 1
            ? String(localized: "1 agent ready")
            : String(localized: "\(count) agents ready")
    }

    var body: some View {
        Form {
            Section {
                Picker("Default agent", selection: $selectedProviderRaw) {
                    Text("Automatic (first ready)").tag("")
                    ForEach(AIProviderKind.allCases) { provider in
                        let status = service.statuses[provider] ?? .checking
                        Text(pickerTitle(for: provider, status: status))
                            .tag(provider.rawValue)
                    }
                }
                .pickerStyle(.menu)

                HStack(spacing: 8) {
                    Circle()
                        .fill(service.availableProviders.isEmpty ? Color.orange : Color.green)
                        .frame(width: 7, height: 7)
                    Text(activeCountText)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        Task { await service.detectProviders() }
                    } label: {
                        if service.isDetecting {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Label("Re-scan", systemImage: "arrow.clockwise")
                        }
                    }
                    .controlSize(.small)
                    .disabled(service.isDetecting)
                }
            } header: {
                Text("Overview")
            } footer: {
                Text("Jotlet connects directly to the AI subscriptions signed in on your Mac — no API keys required.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Section("Agents") {
                ForEach(AIProviderKind.allCases) { provider in
                    ProviderRow(
                        provider: provider,
                        status: service.statuses[provider] ?? .checking,
                        isEnabled: service.isProviderEnabled(provider),
                        isBusyAuth: service.busyAuthProvider == provider,
                        onToggleEnabled: { enabled in
                            service.setProviderEnabled(enabled, for: provider)
                        },
                        onSignIn: {
                            service.signIn(provider: provider)
                        },
                        onSignOut: {
                            Task { await service.signOut(provider: provider) }
                        },
                        onPathChanged: {
                            Task { await service.detectProviders() }
                        }
                    )
                }
            }
        }
        .formStyle(.grouped)
        .task {
            await service.detectProviders()
        }
    }

    private func pickerTitle(for provider: AIProviderKind, status: AIProviderStatus) -> String {
        switch status {
        case .ready: provider.displayName
        case .signedOut: "\(provider.displayName) (Signed out)"
        case .disabled: "\(provider.displayName) (Disabled)"
        case .notInstalled: "\(provider.displayName) (Not installed)"
        case .checking: provider.displayName
        }
    }
}

private struct ProviderRow: View {
    let provider: AIProviderKind
    let status: AIProviderStatus
    let isEnabled: Bool
    let isBusyAuth: Bool
    let onToggleEnabled: (Bool) -> Void
    let onSignIn: () -> Void
    let onSignOut: () -> Void
    let onPathChanged: () -> Void

    @State private var isExpanded = false
    @State private var copiedInstall = false
    @FocusState private var isPathFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage private var customPath: String
    @AppStorage private var model: String

    init(
        provider: AIProviderKind,
        status: AIProviderStatus,
        isEnabled: Bool,
        isBusyAuth: Bool,
        onToggleEnabled: @escaping (Bool) -> Void,
        onSignIn: @escaping () -> Void,
        onSignOut: @escaping () -> Void,
        onPathChanged: @escaping () -> Void
    ) {
        self.provider = provider
        self.status = status
        self.isEnabled = isEnabled
        self.isBusyAuth = isBusyAuth
        self.onToggleEnabled = onToggleEnabled
        self.onSignIn = onSignIn
        self.onSignOut = onSignOut
        self.onPathChanged = onPathChanged
        self._customPath = AppStorage(wrappedValue: "", provider.customPathKey)
        self._model = AppStorage(wrappedValue: "", provider.modelKey)
    }

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 10) {
                if case .notInstalled = status {
                    installGuide
                } else {
                    accountControls
                    modelPicker
                }
                pathField
            }
            .padding(.top, 6)
            .padding(.bottom, 2)
        } label: {
            HStack(spacing: 10) {
                IconTile(
                    systemName: provider.systemImage,
                    tint: isEnabled && status.isInstalled ? provider.tint : .gray.opacity(0.6),
                    size: 26
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(provider.displayName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isEnabled ? .primary : .secondary)
                    statusSubtitle
                }

                Spacer(minLength: 8)

                if case .signedOut = status {
                    Button("Sign In") {
                        onSignIn()
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                }

                Toggle("", isOn: Binding(
                    get: { isEnabled },
                    set: { onToggleEnabled($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(!status.isInstalled)
                .help(isEnabled ? "Disable \(provider.displayName)" : "Enable \(provider.displayName)")
            }
            .padding(.vertical, 2)
        }
    }

    @ViewBuilder
    private var statusSubtitle: some View {
        switch status {
        case .checking:
            HStack(spacing: 5) {
                ProgressView()
                    .controlSize(.mini)
                Text("Checking…")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        case .ready(_, let account):
            HStack(spacing: 5) {
                Circle()
                    .fill(.green)
                    .frame(width: 6, height: 6)
                Text(account?.summary ?? provider.subscriptionHint)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        case .signedOut:
            HStack(spacing: 5) {
                Circle()
                    .fill(.orange)
                    .frame(width: 6, height: 6)
                Text("Not signed in")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.orange)
            }
        case .disabled:
            Text("Disabled")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        case .notInstalled:
            Text("Not installed")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        }
    }

    @ViewBuilder
    private var accountControls: some View {
        HStack(spacing: 8) {
            Text("Session")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Spacer()
            if isBusyAuth {
                ProgressView()
                    .controlSize(.small)
            } else if case .signedOut = status {
                Button("Sign In in Terminal") {
                    onSignIn()
                }
                .controlSize(.small)
            } else if case .ready = status {
                Button("Re-authenticate") {
                    onSignIn()
                }
                .controlSize(.small)
                if provider.supportsLogout {
                    Button("Sign Out", role: .destructive) {
                        onSignOut()
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    private var modelPicker: some View {
        HStack(spacing: 6) {
            Text("Model")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Spacer()
            TextField("Default", text: $model)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .frame(width: 165)

            Menu {
                Button("Default") { model = "" }
                Divider()
                ForEach(provider.suggestedModels, id: \.self) { suggested in
                    Button {
                        model = suggested
                    } label: {
                        if model == suggested {
                            Label(suggested, systemImage: "checkmark")
                        } else {
                            Text(suggested)
                        }
                    }
                }
            } label: {
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
            }
            .controlSize(.small)
            .fixedSize()
            .help("Suggested models")
        }
    }

    private var pathField: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("CLI Path")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
                TextField("Auto (\(provider.binaryName))", text: $customPath)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .frame(width: 165)
                    .focused($isPathFocused)
                    .onSubmit(onPathChanged)
                    .onChange(of: isPathFocused) { _, focused in
                        if !focused { onPathChanged() }
                    }
                Button("Browse…") {
                    chooseBinaryPath()
                }
                .controlSize(.small)
                if !customPath.isEmpty {
                    Button("Reset") {
                        customPath = ""
                        onPathChanged()
                    }
                    .controlSize(.small)
                }
            }

            if let resolved = status.resolvedPath {
                Text(resolved)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
        }
    }

    private var installGuide: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Install via Terminal, then sign in with your subscription:")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            HStack(spacing: 6) {
                Text(provider.installCommand)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                    )
                    .textSelection(.enabled)

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(provider.installCommand, forType: .string)
                    copiedInstall = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        copiedInstall = false
                    }
                } label: {
                    Label(
                        copiedInstall ? "Copied" : "Copy",
                        systemImage: copiedInstall ? "checkmark" : "doc.on.doc"
                    )
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                }
                .animation(Theme.Motion.chrome(reduceMotion: reduceMotion), value: copiedInstall)
                .controlSize(.small)
            }
        }
    }

    private func chooseBinaryPath() {
        let panel = NSOpenPanel()
        panel.title = "Locate \(provider.displayName) CLI"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        if panel.runModal() == .OK, let url = panel.url {
            customPath = url.path
            onPathChanged()
        }
    }
}
