import SwiftUI
import AppKit
import BudsProtocol

/// The panel that opens from the menu bar icon: status only, nothing to configure.
///
/// On macOS 26 a `.window` MenuBarExtra already sits on the system's Liquid Glass panel, and that panel is
/// the only glass surface here. Glass applied to cards inside it renders as flat grey slabs (glass over
/// glass), so the content sits directly on the panel with no boxes, the way Control Center's own panels do.
/// Settings live in the Settings window: press Command-comma while the panel is open, or open the app
/// again from Finder or Spotlight.
struct MenuContent: View {
    @ObservedObject var monitor: BudsMonitor
    @Environment(\.openSettings) private var openSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var state: BudsViewState { monitor.state }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            if state.phase == .open {
                HStack(spacing: 18) {
                    EarbudGauge(side: "L", level: state.batteryLeft, place: state.placeLeft)
                    EarbudGauge(side: "R", level: state.batteryRight, place: state.placeRight)
                    Spacer(minLength: 0)
                }
                AutoSwitchLine(state: state)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: 272, alignment: .leading)
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: state)
        .background(shortcuts)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(state.name ?? "Galaxy Buds").font(.headline).lineLimit(1)
            Text(phaseText).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    /// Invisible buttons that give the panel the shortcuts every Mac app has.
    private var shortcuts: some View {
        ZStack {
            Button("Settings…") { SettingsOpener.open(openSettings) }
                .keyboardShortcut(",", modifiers: .command)
            Button("Quit") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q", modifiers: .command)
        }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var phaseText: String {
        switch state.phase {
        case .noBuds: "No paired Galaxy Buds"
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
}

/// One earbud in a single line: a small charge ring with the side inside, the percentage, where it is.
private struct EarbudGauge: View {
    let side: String
    let level: Int?
    let place: Int?

    var body: some View {
        HStack(spacing: 7) {
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 3)
                Circle()
                    .trim(from: 0, to: CGFloat(min(level ?? 0, 100)) / 100)
                    .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(side).font(.system(size: 9, weight: .bold, design: .rounded)).foregroundStyle(.secondary)
            }
            .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 0) {
                Text(level.map { "\($0)%" } ?? "–")
                    .font(.callout.weight(.semibold).monospacedDigit())
                    .contentTransition(.numericText())
                if let placeName {
                    Text(placeName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(side == "L" ? "Left" : "Right") earbud, \(level.map { "\($0) percent" } ?? "battery unknown")\(placeName.map { ", \($0)" } ?? "")")
    }

    private var color: Color {
        switch level ?? 100 {
        case ...10: .red
        case ...20: .orange
        default: .green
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
}

/// What happened to the auto switch flag, in one line.
private struct AutoSwitchLine: View {
    let state: BudsViewState

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: status.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(status.color)
                .frame(width: 24)
                .contentTransition(.symbolEffect(.replace))
            Text(status.text)
                .font(.callout)
                .foregroundStyle(status.isGood ? .primary : .secondary)
                .lineLimit(1)
        }
        .help(status.detail)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(status.text). \(status.detail)")
    }

    private var status: (text: String, detail: String, symbol: String, color: Color, isGood: Bool) {
        let devices = state.connectedDevices.map { $0 == 1 ? "Only this Mac is connected." : "\($0) devices connected." } ?? ""
        switch state.flagOutcome {
        case .waiting:
            return ("Checking auto switch…", "Listening to the earbuds for a few seconds.", "ellipsis", .secondary, false)
        case .alreadySet:
            return ("Auto switch on", "The earbuds already allowed this Mac. \(devices)", "checkmark.circle.fill", .green, true)
        case .written(let previous):
            if state.flag == Smep.autoSwitchEnabled {
                let time = state.flagWrittenAt.map { " at " + $0.formatted(date: .omitted, time: .shortened) } ?? ""
                let was = previous.map { " (was \($0))" } ?? ""
                return ("Auto switch on", "Turned on\(time)\(was). \(devices)", "checkmark.circle.fill", .green, true)
            }
            return ("Auto switch sent", "Waiting for the earbuds to confirm.", "clock", .orange, false)
        case .writeFailed:
            return ("Auto switch failed", "Couldn't write to the earbuds. See the log.", "exclamationmark.triangle.fill", .red, false)
        }
    }
}

/// Opens the Settings window in front. A menu bar app is never the active app on its own, so the window
/// would otherwise open behind whatever the user is working in.
enum SettingsOpener {
    static func open(_ action: OpenSettingsAction) {
        NSApplication.shared.activate(ignoringOtherApps: true)
        action()
    }

    /// For AppKit callers that have no SwiftUI environment.
    static func openFromAppKit() {
        NSApplication.shared.activate(ignoringOtherApps: true)
        NSApplication.shared.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
    }
}
