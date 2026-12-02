import AppKit
import Carbon.HIToolbox
import Observation

/// Supported system-wide shortcut presets for toggling the Jotlet window.
enum GlobalHotKeyPreset: String, CaseIterable, Identifiable {
    case controlOptionB = "ctrl_opt_b"
    case controlOptionN = "ctrl_opt_n"
    case optionSpace = "opt_space"
    case controlShiftB = "ctrl_shift_b"
    case disabled = "disabled"

    static let storageKey = "globalHotKeyPreset"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .controlOptionB: "⌃⌥B"
        case .controlOptionN: "⌃⌥N"
        case .optionSpace: "⌥Space"
        case .controlShiftB: "⌃⇧B"
        case .disabled: String(localized: "Off")
        }
    }

    var keySpec: (keyCode: UInt32, modifiers: UInt32)? {
        switch self {
        case .controlOptionB:
            (UInt32(kVK_ANSI_B), UInt32(controlKey | optionKey))
        case .controlOptionN:
            (UInt32(kVK_ANSI_N), UInt32(controlKey | optionKey))
        case .optionSpace:
            (UInt32(kVK_Space), UInt32(optionKey))
        case .controlShiftB:
            (UInt32(kVK_ANSI_B), UInt32(controlKey | shiftKey))
        case .disabled:
            nil
        }
    }

    static var current: GlobalHotKeyPreset {
        guard let raw = UserDefaults.standard.string(forKey: storageKey),
              let preset = GlobalHotKeyPreset(rawValue: raw) else {
            return .controlOptionB
        }
        return preset
    }
}

/// Registers a system-wide shortcut that toggles the note window.
@MainActor
@Observable
final class GlobalHotKey {
    static let shared = GlobalHotKey()

    @ObservationIgnored var action: (() -> Void)?
    private(set) var preset: GlobalHotKeyPreset = .current
    private(set) var registrationFailed = false

    @ObservationIgnored nonisolated(unsafe) private var hotKeyRef: EventHotKeyRef?
    @ObservationIgnored nonisolated(unsafe) private var eventHandler: EventHandlerRef?

    func register(_ newPreset: GlobalHotKeyPreset = .current) {
        unregister()
        preset = newPreset

        guard let spec = newPreset.keySpec else {
            registrationFailed = false
            return
        }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let userData = Unmanaged.passUnretained(self).toOpaque()

        let handlerStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData in
                guard let userData else { return noErr }
                let hotKey = Unmanaged<GlobalHotKey>
                    .fromOpaque(userData)
                    .takeUnretainedValue()
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        hotKey.action?()
                    }
                }
                return noErr
            },
            1,
            &eventType,
            userData,
            &eventHandler
        )

        guard handlerStatus == noErr else {
            unregister()
            registrationFailed = true
            return
        }

        let hotKeyID = EventHotKeyID(signature: OSType(0x424C4E4B), id: 1)
        let registerStatus = RegisterEventHotKey(
            spec.keyCode,
            spec.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )

        if registerStatus != noErr {
            unregister()
            registrationFailed = true
        } else {
            registrationFailed = false
        }
    }

    func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let eventHandler {
            RemoveEventHandler(eventHandler)
            self.eventHandler = nil
        }
    }

    deinit {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
        }
        if let eventHandler {
            RemoveEventHandler(eventHandler)
        }
    }
}
