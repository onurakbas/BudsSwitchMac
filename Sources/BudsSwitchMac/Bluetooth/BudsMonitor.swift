import Foundation
import IOBluetooth
import BudsProtocol

/// What the menu shows.
struct BudsViewState: Equatable {
    enum Phase: Equatable {
        /// No paired device with "Buds" in its name.
        case noBuds
        /// Paired earbuds, not connected to this Mac.
        case notConnected
        /// Connected; the auto switch channel is being opened (or retried).
        case opening
        /// The auto switch channel is open.
        case open
        /// The channel keeps failing; waiting for the next Bluetooth event.
        case failed(String)
    }

    var name: String?
    var phase: Phase = .noBuds
    var batteryLeft: Int?
    var batteryRight: Int?
    var batteryCase: Int?
    /// `batteryCase` is the last value the earbuds reported, not a current one: they can't reach the case.
    var caseIsStale = false
    /// Only places seen on real earbuds (1–4); anything else is left out.
    var placeLeft: Int?
    var placeRight: Int?
    var flag: Int?
    var flagOutcome: FlagOutcome = .waiting
    var flagWrittenAt: Date?
    var ownsAudio: Bool?
    var connectedDevices: Int?
    var settingsChannelOpen = false
}

/// Watches for paired Galaxy Buds connecting to this Mac and runs one `BudsConnection` while they are.
/// No polling: IOBluetooth reports connections and disconnections on the main run loop.
final class BudsMonitor: NSObject, ObservableObject {
    @Published private(set) var state = BudsViewState()

    override init() {
        super.init()
    }

    #if DEBUG
    /// A monitor that never touches Bluetooth and shows a fixed state; used to render the menu.
    init(previewState: BudsViewState) {
        super.init()
        state = previewState
    }
    #endif

    private static let nameHint = "buds"
    // Values from BudsSwitch's BudsWatcher: the channel is not always ready the moment the link comes up.
    private static let connectDelay: TimeInterval = 1.5
    private static let retryBase: TimeInterval = 2
    private static let maxAttempts = 5
    private static let stableSeconds: TimeInterval = 60

    private var connectNote: IOBluetoothUserNotification?
    private var disconnectNotes: [String: IOBluetoothUserNotification] = [:]
    /// Addresses whose link is up, as the notifications report it. IOBluetoothDevice.isConnected()
    /// is not trusted alone: galaxy-buds-multipoint saw it say false during a working session.
    private var linkUp: Set<String> = []
    private var connection: BudsConnection?
    private var pending: DispatchWorkItem?
    private var attempt = 0
    private var hostTail: UInt16?
    private var flagWrittenAt: Date?
    private var playbackResume: PlaybackResume?

    func start() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        AppLog.shared.write("started, version \(version), macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        // The first IOBluetooth call waits until the Bluetooth permission prompt is answered
        // (galaxy-buds-multipoint saw the same). If the log stops here, answer the prompt.
        AppLog.shared.write("asking for Bluetooth access (if the log stops here, allow BudsSwitchMac in System Settings › Privacy › Bluetooth)")
        hostTail = Self.readHostTail()
        AppLog.shared.write(hostTail.map { "Bluetooth address of this Mac ends in \(String(format: "%04X", $0))" }
                            ?? "Bluetooth address of this Mac not known; the flag will be written on every connection")

        connectNote = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(deviceConnected(_:device:)))
        if connectNote == nil { AppLog.shared.write("ERROR: could not register for Bluetooth connect notifications") }

        let buds = pairedBuds()
        AppLog.shared.write("paired earbuds found: \(buds.count)\(buds.isEmpty ? "" : " (" + buds.map { $0.name ?? "?" }.joined(separator: ", ") + ")")")
        var next = state
        next.name = buds.first?.name
        next.phase = buds.isEmpty ? .noBuds : .notConnected
        state = next
        // The register call above reports already connected devices too; this covers the case where it does not.
        for device in buds where device.isConnected() {
            linkCameUp(device)
        }
    }

    // MARK: notifications

    @objc private func deviceConnected(_ note: IOBluetoothUserNotification?, device: IOBluetoothDevice?) {
        guard let device, Self.isBuds(device) else { return }
        linkCameUp(device)
    }

    @objc private func deviceDisconnected(_ note: IOBluetoothUserNotification?, device: IOBluetoothDevice?) {
        guard let device else { return }
        let key = Self.key(device)
        note?.unregister()
        disconnectNotes[key] = nil
        linkUp.remove(key)
        AppLog.shared.write("link down: \(device.name ?? "?")")
        if let connection, Self.key(connection.device) == key {
            connection.stop("link down")
        } else if let pendingDevice = pendingKey, pendingDevice == key {
            // The channel usually closes a moment before the link-down notice arrives, so a retry is often queued.
            AppLog.shared.write("\(device.name ?? "?"): retry cancelled, the earbuds are gone")
            pending?.cancel()
            pending = nil
            pendingKey = nil
            update { $0 = BudsViewState(name: device.name, phase: .notConnected) }
        }
    }

    private var pendingKey: String?

    private func linkCameUp(_ device: IOBluetoothDevice) {
        let key = Self.key(device)
        if disconnectNotes[key] == nil {
            disconnectNotes[key] = device.register(forDisconnectNotification: self, selector: #selector(deviceDisconnected(_:device:)))
        }
        let wasUp = linkUp.contains(key)
        linkUp.insert(key)
        if !wasUp { AppLog.shared.write("link up: \(device.name ?? "?")") }
        // ponytail: one pair at a time; a second connected pair waits until the first is gone.
        guard connection == nil, pendingKey == nil else { return }
        attempt = 0
        connectSoon(device, after: Self.connectDelay)
    }

    private func connectSoon(_ device: IOBluetoothDevice, after delay: TimeInterval) {
        let key = Self.key(device)
        pendingKey = key
        update {
            $0 = BudsViewState(name: device.name, phase: .opening)
        }
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.pendingKey == key else { return }
            self.pendingKey = nil
            self.pending = nil
            self.startConnection(device)
        }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func startConnection(_ device: IOBluetoothDevice) {
        let connection = BudsConnection(device: device, hostTail: hostTail)
        self.connection = connection
        flagWrittenAt = nil
        playbackResume = device.addressString.map { PlaybackResume(address: $0, name: device.name ?? "earbuds") }
        playbackResume?.onPlayingChanged = { [weak connection] playing in
            guard UserDefaults.standard.object(forKey: Self.announcePlaybackKey) as? Bool ?? true else { return }
            connection?.session?.playbackChanged(playing: playing)
        }
        connection.onChange = { [weak self, weak connection] in
            guard let self, let connection, self.connection === connection else { return }
            self.refresh(from: connection)
        }
        connection.onClosed = { [weak self, weak connection] wasOpen in
            guard let self, let connection, self.connection === connection else { return }
            self.connectionClosed(connection, wasOpen: wasOpen)
        }
        connection.start()
    }

    private func connectionClosed(_ connection: BudsConnection, wasOpen: Bool) {
        self.connection = nil
        playbackResume = nil
        let device = connection.device
        guard linkUp.contains(Self.key(device)) else {
            update { $0 = BudsViewState(name: device.name, phase: .notConnected) }
            return
        }
        // Still connected but the channel is gone: try again a few times, then wait for the next event.
        if wasOpen, let opened = connection.openedAt, Date().timeIntervalSince(opened) >= Self.stableSeconds { attempt = 0 }
        if attempt >= Self.maxAttempts {
            AppLog.shared.write("\(connection.name): channel keeps failing; waiting for the next Bluetooth event")
            update { $0 = BudsViewState(name: device.name, phase: .failed("the channel keeps failing")) }
            linkUp.remove(Self.key(device))
            return
        }
        let delay = Self.retryBase * pow(2, Double(attempt))
        attempt += 1
        AppLog.shared.write("\(connection.name): retrying in \(Int(delay)) s (attempt \(attempt) of \(Self.maxAttempts))")
        connectSoon(device, after: delay)
    }

    /// Settings switch for telling the earbuds when this Mac starts and stops playing.
    static let announcePlaybackKey = "announcePlayback"

    /// The case's last reported charge, kept across launches so the panel can show it faded.
    static let lastCaseBatteryKey = "lastCaseBattery"

    private func refresh(from connection: BudsConnection) {
        let session = connection.session!
        if case .written = session.flagOutcome, flagWrittenAt == nil { flagWrittenAt = Date() }
        let props = session.properties
        if state.ownsAudio == false, session.ownsAudio == true { playbackResume?.audioMovedHere() }
        update {
            $0.name = connection.name
            $0.phase = connection.smepOpen ? .open : .opening
            $0.batteryLeft = props.batteryLeft
            $0.batteryRight = props.batteryRight
            if let charge = props.caseBattery {
                UserDefaults.standard.set(charge, forKey: Self.lastCaseBatteryKey)
                $0.batteryCase = charge
                $0.caseIsStale = false
            } else {
                $0.batteryCase = UserDefaults.standard.object(forKey: Self.lastCaseBatteryKey) as? Int
                $0.caseIsStale = true
            }
            $0.placeLeft = props.placeLeft.flatMap { BudsProperties.knownPlaces.contains($0) ? $0 : nil }
            $0.placeRight = props.placeRight.flatMap { BudsProperties.knownPlaces.contains($0) ? $0 : nil }
            $0.flag = session.flag
            $0.flagOutcome = session.flagOutcome
            $0.flagWrittenAt = flagWrittenAt
            $0.ownsAudio = session.ownsAudio
            $0.connectedDevices = props.connectedDevices
            $0.settingsChannelOpen = connection.settingsOpen
        }
    }

    private func update(_ change: (inout BudsViewState) -> Void) {
        var next = state
        change(&next)
        if next != state { state = next }
    }

    // MARK: helpers

    private func pairedBuds() -> [IOBluetoothDevice] {
        ((IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []).filter(Self.isBuds)
    }

    private static func isBuds(_ device: IOBluetoothDevice) -> Bool {
        (device.name ?? "").lowercased().contains(nameHint)
    }

    /// IOBluetooth writes addresses as aa-bb-…, others as AA:BB:…; compare without separators.
    private static func key(_ device: IOBluetoothDevice) -> String {
        (device.addressString ?? "").lowercased().filter { $0.isHexDigit }
    }

    /// The last two bytes of this Mac's Bluetooth address, as the earbuds' state records list it.
    private static func readHostTail() -> UInt16? {
        guard let text = IOBluetoothHostController.default()?.addressAsString() else { return nil }
        let digits = text.filter { $0.isHexDigit }
        guard digits.count == 12, let bytes = Hex.bytes(digits) else { return nil }
        return (UInt16(bytes[4]) << 8) | UInt16(bytes[5])
    }
}
