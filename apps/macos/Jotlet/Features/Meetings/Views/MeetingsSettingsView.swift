import AppKit
import SwiftUI

struct MeetingsSettingsView: View {
    @AppStorage(MeetingSettings.autoDetectKey) private var autoDetectMeetings = MeetingSettings.autoDetectDefault
    @AppStorage(MeetingSettings.captureSystemAudioKey) private var captureSystemAudio = MeetingSettings.captureSystemAudioDefault
    @AppStorage(MeetingSettings.localeIdentifierKey) private var meetingLocale = ""
    @AppStorage(MeetingSettings.includeTranscriptKey) private var includeTranscript = MeetingSettings.includeTranscriptDefault
    @AppStorage(MeetingSettings.autoSummarizeKey) private var autoSummarize = MeetingSettings.autoSummarizeDefault

    var body: some View {
        Form {
            Section {
                Toggle("Detect active calls automatically", isOn: $autoDetectMeetings)
                Text("Shows a discreet banner when Zoom, Meet, Teams, Slack, or FaceTime starts using your microphone.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } header: {
                Text("Call Detection")
            }

            Section {
                Toggle("Capture system audio (other participants)", isOn: $captureSystemAudio)
                Picker("Transcription language", selection: $meetingLocale) {
                    ForEach(MeetingLocaleOption.allCases) { option in
                        Text(option.title).tag(option.rawValue)
                    }
                }
                .pickerStyle(.menu)
                Text("Audio is transcribed 100% locally on your Mac using Apple Speech — nothing is uploaded until you summarize with your chosen AI agent.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } header: {
                Text("Audio & Transcription")
            }

            Section {
                Toggle("Auto-summarize with local AI CLI after stopping", isOn: $autoSummarize)
                Toggle("Append raw transcript below summary", isOn: $includeTranscript)
                    .disabled(!autoSummarize)
                Text("When turned off, Jotlet saves only your local on-device transcript and manual notes — zero cloud AI requests.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                HStack {
                    Text("Manage Microphone, Speech & Audio permissions")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Privacy Settings…") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .controlSize(.small)
                }
            } header: {
                Text("Summary & Permissions")
            }
        }
        .formStyle(.grouped)
    }
}
