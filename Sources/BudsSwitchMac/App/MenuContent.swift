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
    @AppStorage(PanelMotion.fadeKey) private var fadeOn = true
    @AppStorage(PanelMotion.revealKey) private var revealOn = true
    @AppStorage(PanelMotion.ringsKey) private var ringsOn = true
    @AppStorage(PanelMotion.liveKey) private var liveOn = true
    @AppStorage(PanelMotion.styleKey) private var style = PanelMotion.Style.soft

    /// Each animation as the user set it in Settings; all of them off when the system asks to reduce motion.
    private var motion: PanelMotion {
        PanelMotion(fade: fadeOn, reveal: revealOn, rings: ringsOn, live: liveOn, style: style, reduceMotion: reduceMotion)
    }

    /// False while the panel is closed; flips to true each time it opens, which plays the reveal.
    @State private var revealed = false

    private var state: BudsViewState { monitor.state }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header.reveal(revealed, step: 0, motion: motion)

            if state.phase == .open {
                HStack(spacing: 14) {
                    EarbudGauge(side: "L", level: state.batteryLeft, place: state.placeLeft, filled: ringsFilled, motion: motion.ringsOn)
                    EarbudGauge(side: "R", level: state.batteryRight, place: state.placeRight, filled: ringsFilled, motion: motion.ringsOn)
                    if let charge = state.batteryCase {
                        EarbudGauge(side: "C", level: charge, place: nil, caption: "Case",
                                    stale: state.caseIsStale, filled: ringsFilled, motion: motion.ringsOn)
                    }
                    Spacer(minLength: 0)
                }
                .reveal(revealed, step: 1, motion: motion, blur: false)
                AutoSwitchLine(state: state).reveal(revealed, step: 2, motion: motion)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: 288, alignment: .leading)
        .scaleEffect(revealed || !motion.revealOn ? 1 : motion.startScale, anchor: .top)
        .animation(motion.liveOn ? .smooth(duration: 0.3) : nil, value: state)
        .background(shortcuts)
        .background(PanelVisibility(fades: motion.fadeOn) { open in setRevealed(open) })
    }

    private var ringsFilled: Bool { revealed || !motion.ringsOn }

    /// Opening plays the reveal from the start; closing resets it out of sight, so the next open plays it again.
    private func setRevealed(_ open: Bool) {
        let plays = motion.revealOn || motion.ringsOn
        guard open, plays else {
            var reset = Transaction()
            reset.disablesAnimations = true
            withTransaction(reset) { revealed = open || !plays }
            return
        }
        var reset = Transaction()
        reset.disablesAnimations = true
        withTransaction(reset) { revealed = false }
        DispatchQueue.main.async {
            withAnimation(motion.settle) { revealed = true }
        }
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
    /// Shown under the percentage when there is no place to show.
    var caption: String?
    /// A last known value rather than a current one: drawn faded.
    var stale = false
    /// Drawn empty until the panel's reveal starts, then filled up to the level.
    var filled = true
    var motion = true

    var body: some View {
        HStack(spacing: 7) {
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 3)
                    .animation(nil, value: filled)
                Circle()
                    .trim(from: 0, to: filled ? CGFloat(min(level ?? 0, 100)) / 100 : 0)
                    .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    // Ease out with no overshoot: a spring would carry the arc past the real level and back.
                    .animation(motion && filled ? .easeOut(duration: 0.7).delay(0.12) : nil, value: filled)
                Text(side).font(.system(size: 9, weight: .bold, design: .rounded)).foregroundStyle(.secondary)
            }
            .frame(width: 24, height: 24)
            // Track and charge grow as one piece, with a little give, so the charge never leaves the track.
            .scaleEffect(filled ? 1 : 0.55)
            .animation(motion && filled ? .spring(response: 0.5, dampingFraction: 0.62).delay(0.06) : nil, value: filled)

            VStack(alignment: .leading, spacing: 0) {
                Text(level.map { "\($0)%" } ?? "–")
                    .font(.callout.weight(.semibold).monospacedDigit())
                    .contentTransition(.numericText())
                if let placeName = placeName ?? caption {
                    Text(placeName).font(.caption).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                }
            }
        }
        .opacity(stale ? 0.45 : 1)
        .help(stale ? "Last reported charge. The earbuds can't reach the case right now." : "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(side == "C" ? "Case" : side == "L" ? "Left earbud" : "Right earbud"), \(level.map { "\($0) percent" } ?? "battery unknown")\(stale ? ", last reported" : "")\(placeName.map { ", \($0)" } ?? "")")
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
        switch state.flagOutcome {
        case .waiting:
            return ("Checking auto switch…", "Listening to the earbuds for a few seconds.", "ellipsis", .secondary, false)
        case .alreadySet:
            return ("Auto switch on", "The earbuds already allowed this Mac.", "checkmark.circle.fill", .green, true)
        case .written(let previous):
            if state.flag == Smep.autoSwitchEnabled {
                let time = state.flagWrittenAt.map { " at " + $0.formatted(date: .omitted, time: .shortened) } ?? ""
                let was = previous.map { " (was \($0))" } ?? ""
                return ("Auto switch on", "Turned on\(time)\(was).", "checkmark.circle.fill", .green, true)
            }
            return ("Auto switch sent", "Waiting for the earbuds to confirm.", "clock", .orange, false)
        case .writeFailed:
            return ("Auto switch failed", "Couldn't write to the earbuds. See the log.", "exclamationmark.triangle.fill", .red, false)
        }
    }
}

/// The panel's animations, each one switched on or off in Settings.
struct PanelMotion {
    static let fadeKey = "animateFade"
    static let revealKey = "animateRows"
    static let ringsKey = "animateRings"
    static let liveKey = "animateChanges"
    // TEMPORARY: compares two ways of opening the panel; goes away once one is picked.
    static let styleKey = "animateStyleTest"

    enum Style: String, CaseIterable {
        /// Fades the window in, then eases the rows in slowly.
        case soft
        /// The opening before the fade: quicker rows, the window shown at once.
        case previous
    }

    var fade: Bool, reveal: Bool, rings: Bool, live: Bool
    var style: Style
    var reduceMotion: Bool

    var fadeOn: Bool { fade && style == .soft && !reduceMotion }
    var revealOn: Bool { reveal && !reduceMotion }
    var ringsOn: Bool { rings && !reduceMotion }
    var liveOn: Bool { live && !reduceMotion }

    /// Critically damped: rows settle into place without bouncing past it.
    var settle: Animation { .spring(response: style == .soft ? 0.55 : 0.42, dampingFraction: 1) }
    var stagger: Double { style == .soft ? 0.07 : 0.055 }
    var startScale: CGFloat { style == .soft ? 0.96 : 0.97 }

    /// How long the panel window takes to fade in.
    static let fadeIn = 0.26
}

private extension View {
    /// Fades and lifts a row into place, each step a little after the one above it.
    func reveal(_ shown: Bool, step: Int, motion: PanelMotion, blur: Bool = true) -> some View {
        modifier(RevealStep(shown: shown || !motion.revealOn, step: step, motion: motion, blur: blur))
    }
}

private struct RevealStep: ViewModifier {
    let shown: Bool
    let step: Int
    let motion: PanelMotion
    /// Off for the battery rings: blurred, the thin coloured arc bleeds past its grey track.
    let blur: Bool

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 6)
            .blur(radius: shown || !blur ? 0 : 3)
            .animation(
                motion.revealOn && shown ? motion.settle.delay(Double(step) * motion.stagger) : nil,
                value: shown)
    }
}

/// Reports when the window holding this view opens or closes. A MenuBarExtra keeps its SwiftUI view alive
/// between opens, so `onAppear` alone fires only the first time; the panel becoming key marks every open.
///
/// With `fades` on it also fades the window in. The system shows the panel at full opacity in one frame, so
/// the window is left transparent when it closes and brought up to full opacity when it next appears.
private struct PanelVisibility: NSViewRepresentable {
    var fades: Bool
    let changed: (Bool) -> Void

    func makeNSView(context: Context) -> WatcherView { WatcherView(fades: fades, changed: changed) }
    func updateNSView(_ view: WatcherView, context: Context) {
        view.changed = changed
        view.fades = fades
    }

    final class WatcherView: NSView {
        var changed: (Bool) -> Void
        var fades: Bool {
            didSet { if !fades { window?.alphaValue = 1 } }
        }
        private var tokens: [NSObjectProtocol] = []

        init(fades: Bool, changed: @escaping (Bool) -> Void) {
            self.fades = fades
            self.changed = changed
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            tokens.forEach(NotificationCenter.default.removeObserver)
            tokens = []
            guard let window else { return }
            let center = NotificationCenter.default
            tokens.append(center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
                self?.opened()
            })
            tokens.append(center.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
                self?.closed()
            })
            // A safety net: whenever the window is on screen it must end up opaque, even if it never became key.
            tokens.append(center.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in
                guard let self, let window = self.window, window.occlusionState.contains(.visible), window.alphaValue < 1 else { return }
                self.fadeIn()
            })
            if window.isKeyWindow { DispatchQueue.main.async { [weak self] in self?.opened() } }
        }

        private func opened() {
            changed(true)
            fadeIn()
        }

        private func closed() {
            changed(false)
            // Only once the panel is really gone, so a panel that stays open never goes transparent.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self, self.fades, let window = self.window, !window.isKeyWindow else { return }
                if !window.isVisible || !window.occlusionState.contains(.visible) { window.alphaValue = 0 }
            }
        }

        private func fadeIn() {
            guard let window, window.alphaValue < 1 else { return }
            guard fades else { window.alphaValue = 1; return }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = PanelMotion.fadeIn
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                window.animator().alphaValue = 1
            }
        }

        deinit { tokens.forEach(NotificationCenter.default.removeObserver) }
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
