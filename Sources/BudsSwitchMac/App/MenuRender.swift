#if DEBUG
import SwiftUI
import AppKit
import BudsProtocol

/// Debug builds only: draws the menu panel with sample values into a PNG, for the README and for checking
/// a design change without earbuds.
///
///     .build/debug/BudsSwitchMac --render-menu out.png [light|dark] [connected|waiting|failed|away]
enum MenuRender {
    static func runIfAsked() {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: "--render-menu"), index + 1 < args.count else { return }
        let path = args[index + 1]
        let dark = args.contains("dark")
        let state = sample(args.contains("waiting") ? "waiting" : args.contains("failed") ? "failed" : args.contains("away") ? "away" : "connected")
        do {
            try render(state: state, dark: dark, to: URL(fileURLWithPath: path))
            print("rendered \(path)")
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("render failed: \(error)\n".utf8))
            exit(1)
        }
    }

    static func sample(_ kind: String) -> BudsViewState {
        var state = BudsViewState(name: "Galaxy Buds3", phase: .open)
        state.batteryLeft = 92
        state.batteryRight = 18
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

    static func render(state: BudsViewState, dark: Bool, to url: URL) throws {
        let view = MenuContent(monitor: BudsMonitor(previewState: state))
            .background(Color(nsColor: .windowBackgroundColor))
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let size = host.fittingSize
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = host.appearance
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        // Let SwiftUI finish its first pass before drawing.
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))

        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            throw CocoaError(.fileWriteUnknown)
        }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: url)
    }
}
#endif
