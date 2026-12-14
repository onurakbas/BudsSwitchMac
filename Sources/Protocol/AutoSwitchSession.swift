// What happens on one connection to the earbuds, ported from BudsSwitch's BudsWatcher.ReadChannel,
// WriteAccount and SendClass. No Bluetooth and no clock here: the Bluetooth layer calls the event
// methods, and everything goes out through `AutoSwitchIO`, so the tests can drive a whole connection.

/// What the session needs from the outside world.
public protocol AutoSwitchIO: AnyObject {
    /// Sends one frame. Returns whether the whole frame was written.
    func send(_ frame: Outgoing) -> Bool
    func log(_ line: String)
    func debug(_ line: String)
    /// Remembers the account value of a device seen alongside, for later connections.
    func keepAccount(_ value: Int)
    /// Opens the settings channel; it answers with `settingsChannelOpened()` or nothing.
    func openSettingsChannel()
}

/// What happened to the auto switch flag on this connection, for the menu.
public enum FlagOutcome: Equatable, Sendable {
    /// The first four seconds are not over yet.
    case waiting
    /// The earbuds already reported 2; nothing was written.
    case alreadySet
    /// The flag frame was written; `previous` is what the earbuds reported before (nil: nothing).
    case written(previous: Int?)
    /// The write failed.
    case writeFailed
}

public final class AutoSwitchSession {
    /// The earbuds push a state frame shortly after the channel opens; BudsSwitch waits this long before writing.
    public static let settleSeconds: Double = 4

    public let name: String
    private let hostTail: UInt16?
    private unowned let io: AutoSwitchIO

    /// The account value last seen on a device alongside (kept between connections); 0 when none was seen.
    public private(set) var knownAccount: Int

    /// The flag the earbuds last reported for this Mac; nil until a state frame listing this Mac came.
    public private(set) var flag: Int?
    public private(set) var flagOutcome: FlagOutcome = .waiting
    public private(set) var ownsAudio: Bool?
    public private(set) var properties = BudsProperties()
    /// The account value the earbuds hold for this Mac, and how many devices they report connected.
    public private(set) var account = 0
    public private(set) var devices = 0
    public private(set) var settingsOpen = false
    public private(set) var classSent = false
    /// Set once the four seconds are over and the flag has been decided.
    public private(set) var written = false
    /// What this Mac last told the earbuds about its playback; nil until it said anything.
    public private(set) var announcedPlaying: Bool?
    private var accountWritten = false
    private var reportedAccount: Int?
    private var sawState = false
    private var warnedNotListed = false

    public init(name: String, hostTail: UInt16?, knownAccount: Int, io: AutoSwitchIO) {
        self.name = name
        self.hostTail = hostTail
        self.knownAccount = knownAccount
        self.io = io
    }

    /// Called `settleSeconds` after the auto switch channel opened.
    public func settleElapsed() {
        guard !written else { return }
        written = true
        if flag != Smep.autoSwitchEnabled {
            let previous = flag
            if send(.enableAutoSwitch, done: "auto-switch flag written (was: \(previous.map(String.init) ?? "unknown"))",
                    failed: "auto-switch flag NOT written") {
                flagOutcome = .written(previous: previous)
            } else {
                flagOutcome = .writeFailed
            }
            // The short frame that sets the flag clears the account value (BudsSwitch, 12-11).
            account = 0
        } else {
            flagOutcome = .alreadySet
            io.log("\(name): auto-switch flag already 2, not written")
        }
        if !sawState {
            io.log("\(name): no state frame listing this Mac in the first \(Int(Self.settleSeconds)) s")
        }
        // Not left to the next state frame: earbuds taken out of the case sent none after this point (BudsSwitch, 12-11).
        writeAccount()
        // Earbuds already connected say nothing until something changes. Asked after the flag,
        // so that the flag never depends on how they take the question.
        _ = send(.readStates, done: "state read requested", failed: "state read NOT requested")
        // Opened only now, so that auto switch never waits for the second channel.
        io.openSettingsChannel()
    }

    /// Takes one intact frame from the auto switch channel.
    /// - Returns: whether something the menu shows changed.
    @discardableResult
    public func received(_ frame: [UInt8]) -> Bool {
        if let tail = hostTail, let state = Smep.readHostState(frame, hostTail: tail) {
            return receivedState(state)
        }
        if Smep.isState(frame) {
            // A state frame, but this Mac is not in it: either the address tail is wrong or the layout differs.
            if !warnedNotListed {
                warnedNotListed = true
                let tails = Smep.recordTails(frame).map { Hex.word(Int($0)) }.joined(separator: ", ")
                io.log("\(name): state frame does not list this Mac (host tail \(hostTail.map { Hex.word(Int($0)) } ?? "unknown"), records: \(tails.isEmpty ? "none" : tails))")
            }
            return false
        }
        if Smep.looksLikeOtherStateLayout(frame) {
            io.log("\(name): state-like frame with an unknown layout (length byte \(Hex.byteHex(frame[7])) instead of 4C); flag not read")
            return false
        }
        return receivedProperties(frame)
    }

    private func receivedState(_ state: HostState) -> Bool {
        sawState = true
        var changed = false
        if state.otherAccount != 0 && state.otherAccount != knownAccount {
            knownAccount = state.otherAccount
            io.keepAccount(state.otherAccount)
            io.log("\(name): account value of a device alongside kept")
        }
        if state.account != reportedAccount {
            reportedAccount = state.account
            io.log("\(name): account value: \(state.account != 0 ? "held" : "none")")
        }
        // A report of none after this Mac wrote the value may be older than the write.
        if state.account != 0 || !accountWritten { account = state.account }
        if written { writeAccount() }
        sendClass()
        if state.autoSwitchVersion != flag {
            flag = state.autoSwitchVersion
            io.log("\(name): auto-switch flag: \(state.autoSwitchVersion)")
            changed = true
        }
        if state.ownsAudio != ownsAudio {
            io.log("\(name): audio owner: \(state.ownsAudio ? "this Mac" : "other device")")
            ownsAudio = state.ownsAudio
            changed = true
        }
        return changed
    }

    private func receivedProperties(_ frame: [UInt8]) -> Bool {
        let before = properties
        let changed = Smep.readProperties(frame, into: &properties)
        io.debug(Smep.describe(frame))
        if !Smep.isKnownKind(frame) {
            io.debug("unknown SMEP message: \(Hex.string(frame))")
        }
        let unknown = Smep.unknownProperties(frame)
        if !unknown.isEmpty { io.debug("unknown properties: \(unknown.joined(separator: ", "))") }

        if properties.connectedDevices != before.connectedDevices {
            io.log("\(name): connected devices: \(properties.connectedDevices.map(String.init) ?? "-")")
            devices = properties.connectedDevices ?? 0
            sendClass()
        }
        if (properties.batteryLeft, properties.batteryRight) != (before.batteryLeft, before.batteryRight) {
            io.log("\(name): battery left \(properties.batteryLeft.map(String.init) ?? "-"), right \(properties.batteryRight.map(String.init) ?? "-")")
        }
        if (properties.placeLeft, properties.placeRight) != (before.placeLeft, before.placeRight) {
            io.log("\(name): left \(Self.placeName(properties.placeLeft)), right \(Self.placeName(properties.placeRight))")
        }
        return changed
    }

    public func settingsChannelOpened() {
        settingsOpen = true
        sendClass()
    }

    public func settingsChannelClosed() {
        settingsOpen = false
    }

    /// Takes one intact frame from the settings channel. The MVP reads nothing there; it only logs.
    public func receivedSettings(_ frame: [UInt8]) {
        guard let message = SettingsChannel.message(frame) else { return }
        let payload = SettingsChannel.payload(frame)
        // The hex of every settings frame is in the debug log already; this adds which message it was.
        io.debug("settings message \(message), \(payload.count) bytes")
    }

    /// Once per connection, after the flag is settled. Taken as held from the write on, so the
    /// device class does not wait for the earbuds to report the value back.
    private func writeAccount() {
        guard !accountWritten, knownAccount != 0, account != knownAccount else { return }
        accountWritten = true
        if send(.account(UInt16(truncatingIfNeeded: knownAccount)), done: "account value written", failed: "account value NOT written") {
            account = knownAccount
        }
    }

    /// Tells the earbuds this Mac is of the "phone" class, so that they keep it next to another computer.
    /// Waits until this Mac holds an account value and is the only device connected.
    private func sendClass() {
        guard !classSent, account != 0, devices == 1, settingsOpen else { return }
        classSent = true
        _ = send(.deviceClassPhone, done: "device class sent: phone", failed: "device class NOT sent")
    }

    /// This Mac started or stopped playing to the earbuds. Passed on the way a Samsung phone announces
    /// its own playback, so the earbuds hand over the audio instead of pausing the Mac first. Waits until
    /// the flag has been dealt with, and says each change once.
    public func playbackChanged(playing: Bool) {
        guard written, announcedPlaying != playing else { return }
        announcedPlaying = playing
        // A phone taking the audio from a device that is playing asks first (message 0x71).
        if playing, ownsAudio == false {
            _ = send(.takeAudio, done: "asked the earbuds for the audio", failed: "audio request NOT sent")
        }
        _ = send(.playback(playing: playing), done: playing ? "told the earbuds this Mac is playing" : "told the earbuds this Mac stopped",
                 failed: "playback state NOT sent")
    }

    private func send(_ frame: Outgoing, done: String, failed: String) -> Bool {
        let ok = io.send(frame)
        io.log("\(name): \(ok ? done : failed)")
        return ok
    }

    public static func placeName(_ place: Int?) -> String {
        switch place {
        case BudsProperties.placeInEar: "in ear"
        case BudsProperties.placeOut: "out"
        case BudsProperties.placeInOpenCase: "in open case"
        case BudsProperties.placeInCase: "in case"
        case nil: "-"
        case let other?: "state \(other)"
        }
    }
}
