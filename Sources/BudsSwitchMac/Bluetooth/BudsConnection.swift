import Foundation
import IOBluetooth
import BudsProtocol

/// One connection to the earbuds: the auto switch channel, the settings channel once the flag is
/// decided, and the `AutoSwitchSession` that decides what to send.
final class BudsConnection: NSObject, AutoSwitchIO {
    let device: IOBluetoothDevice
    let name: String
    private(set) var session: AutoSwitchSession!
    private(set) var smepOpen = false
    private(set) var settingsOpen = false
    private(set) var openedAt: Date?

    /// Something the menu shows changed.
    var onChange: (() -> Void)?
    /// The auto switch channel is gone; `wasOpen` is false when it never opened.
    var onClosed: ((_ wasOpen: Bool) -> Void)?

    private var smep: RFCOMMLink?
    private var settings: RFCOMMLink?
    private var smepBuffer: [UInt8] = []
    private var settingsBuffer: [UInt8] = []
    private var settle: DispatchWorkItem?
    private var closed = false

    private static let knownAccountKey = "knownAccount"

    init(device: IOBluetoothDevice, hostTail: UInt16?) {
        self.device = device
        self.name = device.name ?? "Galaxy Buds"
        super.init()
        session = AutoSwitchSession(name: name, hostTail: hostTail,
                                    knownAccount: UserDefaults.standard.integer(forKey: Self.knownAccountKey), io: self)
    }

    func start() {
        let link = RFCOMMLink(kind: .smep, device: device, uuid: Smep.serviceUUID)
        smep = link
        link.onOpen = { [weak self] in self?.smepOpened() }
        link.onData = { [weak self] bytes in self?.smepData(bytes) }
        link.onClose = { [weak self] reason, wasOpen in self?.smepClosed(reason, wasOpen: wasOpen) }
        AppLog.shared.write("\(name): opening auto switch channel")
        link.open()
    }

    func stop(_ reason: String) {
        smep?.close(reason)
    }

    private func smepOpened() {
        smepOpen = true
        openedAt = Date()
        AppLog.shared.write("\(name): channel open")
        onChange?()
        let item = DispatchWorkItem { [weak self] in
            guard let self, !self.closed else { return }
            self.session.settleElapsed()
            self.onChange?()
        }
        settle = item
        DispatchQueue.main.asyncAfter(deadline: .now() + AutoSwitchSession.settleSeconds, execute: item)
    }

    private func smepData(_ bytes: [UInt8]) {
        AppLog.shared.debug("RX smep chunk \(bytes.count) B: \(Hex.string(bytes))")
        smepBuffer += bytes
        var discarded = 0
        let frames = Smep.take(from: &smepBuffer, discarded: &discarded)
        if discarded > 0 {
            // If the CRC or framing differed on this model, every byte would land here.
            AppLog.shared.write("\(name): \(discarded) byte(s) on the auto switch channel were not part of an intact frame")
        }
        var changed = false
        for frame in frames {
            AppLog.shared.write("RX smep \(Hex.string(frame))")
            changed = session.received(frame) || changed
        }
        if changed { onChange?() }
    }

    private func smepClosed(_ reason: String, wasOpen: Bool) {
        guard !closed else { return }
        closed = true
        settle?.cancel()
        smepOpen = false
        AppLog.shared.write(wasOpen ? "\(name): \(reason)" : "\(name): channel did not open: \(reason)")
        settings?.close("auto switch channel closed")
        onClosed?(wasOpen)
    }

    // MARK: AutoSwitchIO

    func send(_ frame: Outgoing) -> Bool {
        let link = frame.channel == .smep ? smep : settings
        let bytes = frame.bytes
        let ok = link?.write(bytes) ?? false
        AppLog.shared.write("TX \(frame.channel.rawValue) \(Hex.string(bytes)) (\(frame.label))\(ok ? "" : " FAILED")")
        return ok
    }

    func log(_ line: String) { AppLog.shared.write(line) }

    func debug(_ line: String) { AppLog.shared.debug(line) }

    func keepAccount(_ value: Int) {
        UserDefaults.standard.set(value, forKey: Self.knownAccountKey)
    }

    func openSettingsChannel() {
        guard !closed, settings == nil else { return }
        let link = RFCOMMLink(kind: .settings, device: device, uuid: SettingsChannel.serviceUUID)
        settings = link
        link.onOpen = { [weak self] in
            guard let self else { return }
            self.settingsOpen = true
            AppLog.shared.write("\(self.name): settings channel open")
            self.session.settingsChannelOpened()
            self.onChange?()
        }
        link.onData = { [weak self] bytes in self?.settingsData(bytes) }
        link.onClose = { [weak self] reason, wasOpen in
            guard let self else { return }
            self.settingsOpen = false
            self.session.settingsChannelClosed()
            // No second try, as in BudsSwitch: auto switch does not need this channel.
            AppLog.shared.write(wasOpen ? "\(self.name): settings channel closed (\(reason))"
                                        : "\(self.name): settings channel did not open: \(reason)")
            self.onChange?()
        }
        link.open()
    }

    private func settingsData(_ bytes: [UInt8]) {
        AppLog.shared.debug("RX settings chunk \(bytes.count) B: \(Hex.string(bytes))")
        settingsBuffer += bytes
        var discarded = 0
        let frames = SettingsChannel.take(from: &settingsBuffer, discarded: &discarded)
        if discarded > 0 {
            AppLog.shared.write("\(name): \(discarded) byte(s) on the settings channel were not part of an intact frame")
        }
        for frame in frames {
            // Debug only: Buds 3 stream long records here (messages 242 and 244) several times a second,
            // which buried the auto switch lines. Nothing on this channel decides anything in the MVP.
            AppLog.shared.debug("RX settings \(Hex.string(frame))")
            session.receivedSettings(frame)
        }
    }
}
