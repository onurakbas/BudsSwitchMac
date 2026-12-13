import SwiftUI
import AppKit
import BudsProtocol

/// The panel that opens from the menu bar icon.
struct MenuContent: View {
    @ObservedObject var monitor: BudsMonitor
    @StateObject private var login = LaunchAtLogin()
    @AppStorage(AppLog.debugKey) private var debug = false

    private var state: BudsViewState { monitor.state }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            if state.phase == .open {
                VStack(spacing: 8) {
                    EarbudRow(side: "Left", battery: state.batteryLeft, place: state.placeLeft)
                    EarbudRow(side: "Right", battery: state.batteryRight, place: state.placeRight)
                }
                .padding(10)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))

                AutoSwitchCard(state: state)
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                SwitchRow(title: "Open at login", isOn: Binding(get: { login.enabled }, set: { login.set($0) }))
                if let note = login.note {
                    Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                SwitchRow(title: "Debug logging", isOn: $debug)
                    .help("Also log raw Bluetooth chunks, the settings channel and every message the app doesn't understand.")
            }

            HStack {
                Button("Show Log") {
                    try? FileManager.default.createDirectory(at: AppLog.shared.directory, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(AppLog.shared.directory)
                }
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
            }
            .controlSize(.small)
        }
        .padding(14)
        .frame(width: 290)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "earbuds")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(state.phase == .open ? Color.white : Color.secondary)
                .frame(width: 30, height: 30)
                .background(state.phase == .open ? Color.accentColor : Color.secondary.opacity(0.18), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(state.name ?? "Galaxy Buds").font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(phaseText).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    private var phaseText: String {
        switch state.phase {
        case .noBuds: "No paired Galaxy Buds found"
        case .notConnected: "Not connected"
        case .opening: "Connecting…"
        case .open:
            switch (state.ownsAudio, state.connectedDevices) {
            case (true?, _): "Connected · playing on this Mac"
            case (false?, _): "Connected · playing on another device"
            default: "Connected"
            }
        case .failed(let why): "Connected · \(why)"
        }
    }
}

/// A label on the left and a switch on the right, as in Control Center.
private struct SwitchRow: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
        }
    }
}

/// One earbud: side, battery bar, percent and where it is.
private struct EarbudRow: View {
    let side: String
    let battery: Int?
    let place: Int?

    var body: some View {
        HStack(spacing: 8) {
            Text(side)
                .font(.callout)
                .frame(width: 38, alignment: .leading)
            BatteryBar(level: battery)
            Text(battery.map { "\($0)%" } ?? "–")
                .font(.callout.monospacedDigit())
                .frame(width: 38, alignment: .trailing)
            PlaceLabel(place: place)
                .frame(width: 70, alignment: .leading)
        }
    }
}

private struct BatteryBar: View {
    let level: Int?

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                if let level {
                    Capsule()
                        .fill(color(level))
                        .frame(width: max(4, geometry.size.width * CGFloat(min(level, 100)) / 100))
                }
            }
        }
        .frame(height: 6)
    }

    private func color(_ level: Int) -> Color {
        switch level {
        case ...10: .red
        case ...20: .orange
        default: .green
        }
    }
}

private struct PlaceLabel: View {
    let place: Int?

    var body: some View {
        if let (symbol, text) = describe(place) {
            HStack(spacing: 4) {
                Image(systemName: symbol).frame(width: 14)
                Text(text)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }

    private func describe(_ place: Int?) -> (String, String)? {
        switch place {
        case BudsProperties.placeInEar: ("ear", "In ear")
        case BudsProperties.placeOut: ("earbuds", "Out")
        case BudsProperties.placeInOpenCase: ("earbuds.case", "Case open")
        case BudsProperties.placeInCase: ("earbuds.case.fill", "In case")
        default: nil
        }
    }
}

/// What happened to the auto switch flag on this connection.
private struct AutoSwitchCard: View {
    let state: BudsViewState

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Circle()
                .fill(status.color)
                .frame(width: 8, height: 8)
                .padding(.top, 5)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("Auto switch").font(.callout.weight(.medium))
                    Spacer()
                    Text(status.title).font(.callout).foregroundStyle(.secondary)
                }
                Text(status.detail).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }

    private var status: (title: String, detail: String, color: Color) {
        let devices = state.connectedDevices.map { $0 == 1 ? "Only this Mac is connected." : "\($0) devices connected." } ?? ""
        switch state.flagOutcome {
        case .waiting:
            return ("Checking…", "Listening to the earbuds for a few seconds.", .secondary)
        case .alreadySet:
            return ("On", "The earbuds already allowed this Mac. \(devices)", .green)
        case .written(let previous):
            let time = state.flagWrittenAt.map { " at " + $0.formatted(date: .omitted, time: .shortened) } ?? ""
            if state.flag == Smep.autoSwitchEnabled {
                // The earlier value only matters when the earbuds actually reported one.
                let was = previous.map { " (was \($0))" } ?? ""
                return ("On", "Turned on\(time)\(was). \(devices)", .green)
            }
            return ("Sent", "Waiting for the earbuds to confirm.", .orange)
        case .writeFailed:
            return ("Failed", "Couldn't write to the earbuds. See the log.", .red)
        }
    }
}
