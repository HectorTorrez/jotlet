import AppKit
import CoreAudio
import Foundation
import UserNotifications

/// Detects when another app activates the microphone for a call/meeting
/// (Zoom, Meet in browser, Teams, Slack, Discord, FaceTime, Webex, etc.).
@MainActor
final class MeetingDetector {
    struct Signal: Equatable, Sendable {
        let appName: String
    }

    static let excludedDictationBundleIDs: Set<String> = [
        "com.superduper.superwhisper",
        "com.electron.wispr-flow",
        "com.wispr.flow",
        "com.apple.VoiceMemos",
        "com.goodsnooze.MacWhisper",
        "com.apple.QuickTimePlayerX"
    ]

    static let knownMeetingBundleIDs: [String: String] = [
        "us.zoom.xos": "Zoom",
        "com.microsoft.teams2": "Microsoft Teams",
        "com.microsoft.teams": "Microsoft Teams",
        "com.tinyspeck.slackmacgap": "Slack",
        "com.hnc.Discord": "Discord",
        "com.apple.FaceTime": "FaceTime",
        "com.cisco.webexmeetingsapp": "Webex",
        "com.webex.meetingmanager": "Webex",
        "com.loom.desktop": "Loom",
        "com.pop.pop.app": "Pop"
    ]

    static let browserBundleIDs: Set<String> = [
        "com.google.Chrome",
        "company.thebrowser.Browser",
        "com.apple.Safari",
        "com.brave.Browser",
        "com.microsoft.edgemac",
        "org.mozilla.firefox",
        "com.operasoftware.Opera",
        "app.zen-browser.zen"
    ]

    private var pollTask: Task<Void, Never>?
    private var dismissedForCurrentMicSession = false
    private var lastDetectedApp: String?

    func start(
        isEnabled: @escaping @MainActor () -> Bool,
        isRecording: @escaping @MainActor () -> Bool,
        onChange: @escaping @MainActor (Signal?) -> Void
    ) {
        stop()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled, let self else { break }
                self.check(isEnabled: isEnabled, isRecording: isRecording, onChange: onChange)
            }
        }
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
        lastDetectedApp = nil
    }

    func dismissCurrentSession() {
        dismissedForCurrentMicSession = true
        lastDetectedApp = nil
    }

    /// Pure matching helper so meeting app identification can be unit-tested.
    static func identifyMeetingApp(
        frontmostBundleID: String?,
        frontmostName: String?,
        runningBundleIDs: Set<String>
    ) -> String {
        if let frontmostBundleID, let known = knownMeetingBundleIDs[frontmostBundleID] {
            return known
        }
        if let frontmostBundleID, browserBundleIDs.contains(frontmostBundleID) {
            return frontmostName ?? "Browser Call"
        }
        for (bundleID, name) in knownMeetingBundleIDs where runningBundleIDs.contains(bundleID) {
            return name
        }
        return String(localized: "Meeting")
    }

    private func check(
        isEnabled: () -> Bool,
        isRecording: () -> Bool,
        onChange: (Signal?) -> Void
    ) {
        guard isEnabled(), !isRecording() else {
            if lastDetectedApp != nil {
                lastDetectedApp = nil
                onChange(nil)
            }
            return
        }

        let micActive = Self.isDefaultInputDeviceRunning()
        if !micActive {
            dismissedForCurrentMicSession = false
            if lastDetectedApp != nil {
                lastDetectedApp = nil
                onChange(nil)
            }
            return
        }

        guard !dismissedForCurrentMicSession else { return }

        let frontmost = NSWorkspace.shared.frontmostApplication
        if let frontmostID = frontmost?.bundleIdentifier,
           Self.excludedDictationBundleIDs.contains(frontmostID) {
            return
        }
        let runningIDs = Set(
            NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        )
        let appName = Self.identifyMeetingApp(
            frontmostBundleID: frontmost?.bundleIdentifier,
            frontmostName: frontmost?.localizedName,
            runningBundleIDs: runningIDs
        )

        if lastDetectedApp != appName {
            let isNewDetection = lastDetectedApp == nil
            lastDetectedApp = appName
            onChange(Signal(appName: appName))
            if isNewDetection, !NSApp.isActive {
                postBackgroundNotification(appName: appName)
            }
        }
    }

    private func postBackgroundNotification(appName: String) {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        Task { @MainActor in
            let center = UNUserNotificationCenter.current()
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else {
                return
            }
            let content = UNMutableNotificationContent()
            content.title = String(localized: "\(appName) call detected")
            content.body = String(localized: "Open Jotlet to record and auto-summarize this meeting.")
            content.sound = .default
            let request = UNNotificationRequest(
                identifier: "jotlet.meeting.detected",
                content: content,
                trigger: nil
            )
            try? await center.add(request)
        }
    }

    private static func isDefaultInputDeviceRunning() -> Bool {
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        let deviceStatus = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        guard deviceStatus == noErr, deviceID != kAudioObjectUnknown else {
            return false
        }

        var isRunning: UInt32 = 0
        var runningSize = UInt32(MemoryLayout<UInt32>.size)
        var runningAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        let status = AudioObjectGetPropertyData(
            deviceID,
            &runningAddress,
            0,
            nil,
            &runningSize,
            &isRunning
        )
        return status == noErr && isRunning != 0
    }
}
