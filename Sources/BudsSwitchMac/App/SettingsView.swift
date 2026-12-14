import SwiftUI
import AppKit

/// The Settings window. A grouped Form, which macOS draws in its own style on every version.
struct SettingsView: View {
    @StateObject private var login = LaunchAtLogin()
    @AppStorage(AppLog.debugKey) private var debug = false
    @AppStorage(DockIcon.key) private var showInDock = false
    @AppStorage(PlaybackResume.enabledKey) private var resumeAfterSwitch = true
    @AppStorage(BudsMonitor.announcePlaybackKey) private var announcePlayback = true
    @AppStorage(PanelMotion.fadeKey) private var animateFade = true
    @AppStorage(PanelMotion.revealKey) private var animateRows = true
    @AppStorage(PanelMotion.ringsKey) private var animateRings = true
    @AppStorage(PanelMotion.liveKey) private var animateChanges = true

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
                Toggle(isOn: $showInDock) {
                    Text("Show in Dock")
                    Text("Right-click the icon and choose Options › Keep in Dock to keep it there. Clicking it opens Settings.")
                }
                .onChange(of: showInDock) { _, show in DockIcon.apply(show) }
                Toggle(isOn: $announcePlayback) {
                    Text("Take the audio when this Mac plays")
                    Text("Tells the earbuds when this Mac starts playing, as a Samsung phone does, so the audio moves here at once.")
                }
                Toggle(isOn: $resumeAfterSwitch) {
                    Text("Keep playing after a switch")
                    Text("When the earbuds pause this Mac as they take the audio from another device, start playing again.")
                }
            }

            Section {
                Toggle(isOn: $animateFade) {
                    Text("Fade the panel in")
                    Text("The panel appears gradually instead of all at once.")
                }
                Toggle("Ease the rows in", isOn: $animateRows)
                Toggle("Fill the battery rings", isOn: $animateRings)
                Toggle(isOn: $animateChanges) {
                    Text("Animate updates")
                    Text("Battery levels and status change smoothly while the panel is open.")
                }
            } header: {
                Text("Animations")
            } footer: {
                Text("All animations are off while Reduce Motion is on in Accessibility settings.")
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
