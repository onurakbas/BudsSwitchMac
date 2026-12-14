#if DEBUG
import SwiftUI
import AppKit
import BudsProtocol

/// Debug builds only: shows the menu panel with sample values, for the README and for checking a design
/// change without earbuds.
///
///     scripts/preview-menu.sh [light|dark] [connected|waiting|failed|away] [seconds]
///
/// Liquid Glass is drawn by the window server, so an offscreen render can't show it. This puts a real
/// window on screen, over a backdrop window of its own so the blur never picks up what else is on screen,
/// and prints the panel's window number for `screencapture -l`.
enum MenuRender {
    static func runIfAsked() {
        let args = CommandLine.arguments
        if args.contains("--show-settings") { showSettings() }
        guard args.contains("--show-menu") else { return }
        let dark = args.contains("dark")
        let kind = ["waiting", "failed", "away"].first(where: args.contains) ?? "connected"
        let seconds = args.compactMap(Double.init).first ?? 3
        var state = sample(kind)
        state.caseIsStale = args.contains("stale")
        show(state: state, dark: dark, seconds: seconds, replay: args.contains("replay"))
    }

    static func sample(_ kind: String) -> BudsViewState {
        var state = BudsViewState(name: "Galaxy Buds3", phase: .open)
        state.batteryLeft = 92
        state.batteryRight = 18
        state.batteryCase = 64
        state.placeLeft = BudsProperties.placeInEar
        state.placeRight = BudsProperties.placeInOpenCase
        state.connectedDevices = 2
        state.ownsAudio = false
        state.settingsChannelOpen = true
        switch kind {
        case "waiting":
            state.flagOutcome = .waiting
        case "failed":
            state.flagOutcome = .writeFailed
        case "away":
            state = BudsViewState(name: "Galaxy Buds3", phase: .notConnected)
        default:
            state.flag = 2
            state.flagOutcome = .written(previous: nil)
            state.flagWrittenAt = Calendar.current.date(bySettingHour: 22, minute: 52, second: 14, of: Date())
        }
        return state
    }

    /// Shows the Settings form in a plain window and prints its window number for `screencapture -l`.
    private static func showSettings() {
        let app = NSApplication.shared
        let host = NSHostingView(rootView: SettingsView())
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "Settings"
        window.contentView = host
        window.center()
        app.setActivationPolicy(.accessory)
        app.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        print("settings window \(window.windowNumber)")
        fflush(stdout)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { exit(0) }
        app.run()
    }

    /// With `replay`, the panel closes after 1.5 s and opens again 0.5 s later, so a screen recording
    /// started after launch still catches the opening animation.
    private static func show(state: BudsViewState, dark: Bool, seconds: Double, replay: Bool) {
        let app = NSApplication.shared
        app.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)

        let host = NSHostingView(rootView: MenuContent(monitor: BudsMonitor(previewState: state)))
        let size = host.fittingSize
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = NSPoint(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2)

        // A colourful backdrop for the glass to sample, larger than the panel.
        let backdropFrame = NSRect(x: origin.x - 120, y: origin.y - 120, width: size.width + 240, height: size.height + 240)
        let backdrop = NSWindow(contentRect: backdropFrame, styleMask: [.borderless], backing: .buffered, defer: false)
        backdrop.contentView = NSHostingView(rootView: Backdrop(dark: dark))
        backdrop.level = .floating
        backdrop.orderFrontRegardless()

        // The panel itself: the menu material a MenuBarExtra window uses, rounded like one.
        let panel = KeyPanel(contentRect: NSRect(origin: origin, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // A borderless window's shadow follows its square frame, not the rounded glass inside it.
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        // On macOS 26 the real panel is system Liquid Glass; NSGlassEffectView is the AppKit form of it.
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView(frame: NSRect(origin: .zero, size: size))
            glass.cornerRadius = 20
            host.frame = glass.bounds
            glass.contentView = host
            // Inside a clear container: as the window's own content view the glass also tints the corners.
            let container = NSView(frame: glass.frame)
            container.wantsLayer = true
            container.layer?.backgroundColor = .clear
            container.addSubview(glass)
            panel.contentView = container
        } else {
            let effect = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
            effect.material = .popover
            effect.blendingMode = .behindWindow
            effect.state = .active
            effect.maskImage = NSImage(size: size, flipped: false) { rect in
                NSBezierPath(roundedRect: rect, xRadius: 12, yRadius: 12).fill()
                return true
            }
            host.frame = effect.bounds
            host.autoresizingMask = [.width, .height]
            effect.addSubview(host)
            panel.contentView = effect
        }
        // Key and active, so controls draw as they do in the real menu rather than dimmed.
        app.setActivationPolicy(.accessory)
        app.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)

        // The backdrop rectangle in screencapture's top-left coordinates, for `screencapture -R`.
        let height = NSScreen.screens.first?.frame.height ?? screen.maxY
        let r = backdropFrame.insetBy(dx: 60, dy: 60)
        print("panel window \(panel.windowNumber) rect \(Int(r.minX)),\(Int(height - r.maxY)),\(Int(r.width)),\(Int(r.height))")
        fflush(stdout)
        if replay {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { panel.orderOut(nil); panel.resignKey() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { panel.makeKeyAndOrderFront(nil) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { exit(0) }
        app.run()
    }
}

private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

private struct Backdrop: View {
    let dark: Bool

    var body: some View {
        LinearGradient(
            colors: dark ? [Color(red: 0.10, green: 0.14, blue: 0.32), Color(red: 0.36, green: 0.16, blue: 0.40), Color(red: 0.05, green: 0.30, blue: 0.35)]
                         : [Color(red: 0.55, green: 0.75, blue: 1.0), Color(red: 0.98, green: 0.72, blue: 0.62), Color(red: 0.70, green: 0.92, blue: 0.80)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
#endif
