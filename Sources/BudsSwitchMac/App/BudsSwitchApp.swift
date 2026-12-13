import SwiftUI
import AppKit
import ServiceManagement
import BudsProtocol

@main
struct BudsSwitchApp: App {
    @StateObject private var monitor = BudsMonitor()

    init() {
        // LSUIElement keeps the bundled app out of the Dock; this does the same for `swift run`.
        NSApplication.shared.setActivationPolicy(.accessory)
    }

    var body: some Scene {
        MenuBarExtra {
            MenuContent(monitor: monitor)
        } label: {
            Image(systemName: monitor.state.phase == .open ? "earbuds" : "earbuds.case")
                .onAppear { monitor.startOnce() }
        }
        .menuBarExtraStyle(.window)
    }
}

extension BudsMonitor {
    private static var started = false

    /// SwiftUI may build the label more than once; Bluetooth registration must happen only once.
    func startOnce() {
        guard !Self.started else { return }
        Self.started = true
        start()
    }
}

/// The "Open at login" switch, backed by SMAppService.mainApp.
final class LaunchAtLogin: ObservableObject {
    @Published private(set) var enabled = SMAppService.mainApp.status == .enabled
    @Published private(set) var note: String?

    func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            note = nil
        } catch {
            note = "Couldn't change it: \(error.localizedDescription)"
            AppLog.shared.write("open at login \(on ? "on" : "off") failed: \(error)")
        }
        let status = SMAppService.mainApp.status
        enabled = status == .enabled
        if status == .requiresApproval {
            note = "Approve BudsSwitchMac in System Settings › General › Login Items."
        }
    }
}

struct MenuContent: View {
    @ObservedObject var monitor: BudsMonitor
    @StateObject private var login = LaunchAtLogin()
    @AppStorage(AppLog.debugKey) private var debug = false

    private var state: BudsViewState { monitor.state }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(state.name ?? "Galaxy Buds").font(.headline)
                Text(phaseText).font(.subheadline).foregroundStyle(.secondary)
            }

            if state.phase == .open {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                    earbudRow("Left", battery: state.batteryLeft, place: state.placeLeft)
                    earbudRow("Right", battery: state.batteryRight, place: state.placeRight)
                }
                .font(.callout.monospacedDigit())

                VStack(alignment: .leading, spacing: 2) {
                    Text("Auto switch: \(flagText)").font(.callout)
                    if let owns = state.ownsAudio {
                        Text(owns ? "Playing from this Mac" : "Playing from another device")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let devices = state.connectedDevices {
                        Text("Devices connected to the earbuds: \(devices)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            Divider()

            Toggle("Open at login", isOn: Binding(get: { login.enabled }, set: { login.set($0) }))
            if let note = login.note {
                Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Toggle("Debug logging", isOn: $debug)
                .help("Also log raw Bluetooth chunks, the settings channel and every message the app doesn't understand.")

            HStack {
                Button("Show Log") {
                    try? FileManager.default.createDirectory(at: AppLog.shared.directory, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(AppLog.shared.directory)
                }
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 280)
        .toggleStyle(.switch)
        .controlSize(.small)
    }

    @ViewBuilder
    private func earbudRow(_ side: String, battery: Int?, place: Int?) -> some View {
        GridRow {
            Text(side).foregroundStyle(.secondary)
            Text(battery.map { "\($0)%" } ?? "–")
            Text(place.map(Self.placeText) ?? "")
                .foregroundStyle(.secondary)
        }
    }

    private var phaseText: String {
        switch state.phase {
        case .noBuds: "No paired Galaxy Buds found"
        case .notConnected: "Not connected to this Mac"
        case .opening: "Connected · opening the channel…"
        case .open: state.settingsChannelOpen ? "Connected · both channels open" : "Connected · auto switch channel open"
        case .failed(let why): "Connected · \(why)"
        }
    }

    private var flagText: String {
        switch state.flagOutcome {
        case .waiting:
            return state.flag.map { "earbuds report \($0), deciding…" } ?? "listening for 4 s…"
        case .alreadySet:
            return "on (earbuds already had it)"
        case .written(let previous):
            let time = state.flagWrittenAt.map { " at " + $0.formatted(date: .omitted, time: .shortened) } ?? ""
            let confirmed = state.flag == Smep.autoSwitchEnabled ? ", confirmed" : ""
            return "set\(time) (was \(previous.map(String.init) ?? "unknown")\(confirmed))"
        case .writeFailed:
            return "write failed, see the log"
        }
    }

    static func placeText(_ place: Int) -> String {
        switch place {
        case BudsProperties.placeInEar: "in ear"
        case BudsProperties.placeOut: "out"
        case BudsProperties.placeInOpenCase: "in case, lid open"
        case BudsProperties.placeInCase: "in case"
        default: ""
        }
    }
}
