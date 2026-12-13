import SwiftUI
import AppKit
import BudsProtocol

/// The panel that opens from the menu bar icon.
///
/// On macOS 26 each section is a Liquid Glass module, grouped in one GlassEffectContainer the way Control
/// Center groups its modules. On macOS 14 and 15 the same layout falls back to the system material.
struct MenuContent: View {
    @ObservedObject var monitor: BudsMonitor
    @StateObject private var login = LaunchAtLogin()
    @AppStorage(AppLog.debugKey) private var debug = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var state: BudsViewState { monitor.state }

    var body: some View {
        GlassGroup {
            VStack(spacing: Metrics.moduleSpacing) {
                header
                    .padding(.horizontal, 4)
                    .padding(.bottom, 2)

                if state.phase == .open {
                    batteries.module()
                    AutoSwitchModule(state: state).module()
                }

                settings.module()

                HStack {
                    Button("Show Log", action: showLog)
                    Spacer()
                    Button("Quit") { NSApplication.shared.terminate(nil) }
                }
                .glassButtons()
                .controlSize(.regular)
                .padding(.top, 2)
            }
        }
        .padding(Metrics.panelPadding)
        .frame(width: 300)
        .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: state)
    }

    // MARK: sections

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "earbuds")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(state.phase == .open ? Color.white : Color.secondary)
                .frame(width: 32, height: 32)
                .background(state.phase == .open ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.fill.tertiary), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(state.name ?? "Galaxy Buds").font(.headline).lineLimit(1)
                Text(phaseText).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    private var batteries: some View {
        HStack(alignment: .top, spacing: 0) {
            BatteryRing(side: "Left", level: state.batteryLeft, place: state.placeLeft)
                .frame(maxWidth: .infinity)
            BatteryRing(side: "Right", level: state.batteryRight, place: state.placeRight)
                .frame(maxWidth: .infinity)
        }
        .padding(.vertical, 2)
    }

    private var settings: some View {
        VStack(spacing: 10) {
            SwitchRow(title: "Open at login", isOn: Binding(get: { login.enabled }, set: { login.set($0) }))
            if let note = login.note {
                Text(note).font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider().opacity(0.6)
            SwitchRow(title: "Debug logging", isOn: $debug)
                .help("Also log raw Bluetooth chunks, the settings channel and every message the app doesn't understand.")
        }
    }

    private var phaseText: String {
        switch state.phase {
        case .noBuds: "No paired Galaxy Buds found"
        case .notConnected: "Not connected"
        case .opening: "Connecting…"
        case .open:
            switch state.ownsAudio {
            case true?: "Playing on this Mac"
            case false?: "Playing on another device"
            case nil: "Connected"
            }
        case .failed(let why): "Connected, but \(why)"
        }
    }

    private func showLog() {
        try? FileManager.default.createDirectory(at: AppLog.shared.directory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(AppLog.shared.directory)
    }
}

private enum Metrics {
    static let panelPadding: CGFloat = 12
    static let moduleSpacing: CGFloat = 10
    static let modulePadding: CGFloat = 12
    static let moduleRadius: CGFloat = 16
}

// MARK: - Glass

/// GlassEffectContainer on macOS 26, so neighbouring modules blend as one glass surface; nothing before.
private struct GlassGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: Metrics.moduleSpacing) { content }
        } else {
            content
        }
    }
}

private extension View {
    /// One Control Center style module: Liquid Glass on macOS 26, the regular material before it.
    @ViewBuilder
    func module() -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.moduleRadius, style: .continuous)
        let padded = self.padding(Metrics.modulePadding).frame(maxWidth: .infinity, alignment: .leading)
        if #available(macOS 26, *) {
            padded.glassEffect(.regular, in: shape)
        } else {
            padded
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(.white.opacity(0.08)))
        }
    }

    @ViewBuilder
    func glassButtons() -> some View {
        if #available(macOS 26, *) {
            self.buttonStyle(.glass)
        } else {
            self
        }
    }
}

// MARK: - Modules

/// A label and a switch, as in Control Center.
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
                .controlSize(.small)
        }
    }
}

/// One earbud as the macOS Batteries widget draws a device: a ring for the charge, where it is inside.
private struct BatteryRing: View {
    let side: String
    let level: Int?
    let place: Int?

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .stroke(.fill.tertiary, lineWidth: 4)
                Circle()
                    .trim(from: 0, to: CGFloat(min(level ?? 0, 100)) / 100)
                    .stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.primary)
            }
            .frame(width: 46, height: 46)

            Text(level.map { "\($0)%" } ?? "–")
                .font(.callout.weight(.semibold).monospacedDigit())
                .contentTransition(.numericText())
            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(side) earbud, \(level.map { "\($0) percent" } ?? "battery unknown"), \(placeName ?? "place unknown")")
    }

    private var color: Color {
        switch level ?? 100 {
        case ...10: .red
        case ...20: .orange
        default: .green
        }
    }

    private var symbol: String {
        switch place {
        case BudsProperties.placeInEar: "ear"
        case BudsProperties.placeInOpenCase, BudsProperties.placeInCase: "earbuds.case"
        default: "earbuds"
        }
    }

    private var placeName: String? {
        switch place {
        case BudsProperties.placeInEar: "In ear"
        case BudsProperties.placeOut: "Out"
        case BudsProperties.placeInOpenCase: "Case open"
        case BudsProperties.placeInCase: "In case"
        default: nil
        }
    }

    private var caption: String {
        placeName.map { "\(side) · \($0)" } ?? side
    }
}

/// What happened to the auto switch flag, shown like a Control Center toggle: a round glyph lit when on.
private struct AutoSwitchModule: View {
    let state: BudsViewState

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: status.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(status.lit ? Color.white : Color.secondary)
                .frame(width: 30, height: 30)
                .background(status.lit ? AnyShapeStyle(status.color) : AnyShapeStyle(.fill.tertiary), in: Circle())
                .contentTransition(.symbolEffect(.replace))
            VStack(alignment: .leading, spacing: 1) {
                Text("Auto switch \(status.title)").font(.body.weight(.medium))
                Text(status.detail).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var status: (title: String, detail: String, symbol: String, color: Color, lit: Bool) {
        let devices = state.connectedDevices.map { $0 == 1 ? "Only this Mac is connected." : "\($0) devices connected." } ?? ""
        let on = "arrow.triangle.2.circlepath"
        switch state.flagOutcome {
        case .waiting:
            return ("…", "Listening to the earbuds for a few seconds.", on, .secondary, false)
        case .alreadySet:
            return ("on", "The earbuds already allowed this Mac. \(devices)", on, .green, true)
        case .written(let previous):
            let time = state.flagWrittenAt.map { " at " + $0.formatted(date: .omitted, time: .shortened) } ?? ""
            if state.flag == Smep.autoSwitchEnabled {
                // The earlier value only matters when the earbuds actually reported one.
                let was = previous.map { " (was \($0))" } ?? ""
                return ("on", "Turned on\(time)\(was). \(devices)", on, .green, true)
            }
            return ("sent", "Waiting for the earbuds to confirm.", "hourglass", .orange, true)
        case .writeFailed:
            return ("off", "Couldn't write to the earbuds. See the log.", "exclamationmark.triangle.fill", .red, true)
        }
    }
}
