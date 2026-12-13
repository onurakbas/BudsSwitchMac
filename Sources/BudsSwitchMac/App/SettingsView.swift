import SwiftUI
import AppKit

/// The Settings window. A grouped Form, which macOS draws in its own style on every version.
struct SettingsView: View {
    @StateObject private var login = LaunchAtLogin()
    @AppStorage(AppLog.debugKey) private var debug = false

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    var body: some View {
        Form {
            Section {
                Toggle("Open at login", isOn: Binding(get: { login.enabled }, set: { login.set($0) }))
                if let note = login.note {
                    Text(note).font(.callout).foregroundStyle(.secondary)
                }
            }

            Section {
                Toggle(isOn: $debug) {
                    Text("Debug logging")
                    Text("Also log raw Bluetooth data, the settings channel and every message the app doesn't understand.")
                }
                LabeledContent("Log") {
                    Button("Show in Finder") {
                        try? FileManager.default.createDirectory(at: AppLog.shared.directory, withIntermediateDirectories: true)
                        NSWorkspace.shared.activateFileViewerSelecting([AppLog.shared.fileURL])
                    }
                }
            } header: {
                Text("Troubleshooting")
            }

            Section {
                LabeledContent("Version", value: version)
                LabeledContent("Source") {
                    Link("github.com/onurakbas/BudsSwitchMac", destination: URL(string: "https://github.com/onurakbas/BudsSwitchMac")!)
                }
                HStack {
                    Spacer()
                    Button("Quit BudsSwitchMac") { NSApplication.shared.terminate(nil) }
                }
            } header: {
                Text("About")
            } footer: {
                Text("A macOS port of BudsSwitch by Furkan IŞIKAY. AGPL-3.0.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
    }
}
