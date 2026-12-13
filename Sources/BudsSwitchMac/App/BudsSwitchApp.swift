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
        #if DEBUG
        MenuRender.runIfAsked()
        #endif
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
