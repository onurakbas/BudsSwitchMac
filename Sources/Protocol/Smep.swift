// The auto switch channel (SMEP, "SPPSERVICE4"). Ported from BudsSwitch's Smep.cs (AGPL-3.0).
// Every layout here was worked out by BudsSwitch on Galaxy Buds2 Pro; none of it has been seen on
// Buds 3 yet (docs/BUDS3-NOTES.md). The parsers therefore check every index and give up quietly.

/// What the earbuds report about this Mac in a state frame.
public struct HostState: Equatable, Sendable {
    /// The auto switch flag the earbuds hold for this Mac; 2 means enabled.
    public var autoSwitchVersion: Int
    /// Whether the earbuds are playing this Mac's audio.
    public var ownsAudio: Bool
    /// The account value the earbuds hold for this Mac; 0 when they hold none.
    public var account: Int = 0
    /// The account value of a device connected alongside; 0 when there is none.
    public var otherAccount: Int = 0
    /// What that device's record holds next to its account value (the id the earbuds broadcast for phones).
    public var ownerId: Int = 0

    public init(autoSwitchVersion: Int, ownsAudio: Bool, account: Int = 0, otherAccount: Int = 0, ownerId: Int = 0) {
        self.autoSwitchVersion = autoSwitchVersion
        self.ownsAudio = ownsAudio
        self.account = account
        self.otherAccount = otherAccount
        self.ownerId = ownerId
    }
}

/// Values the earbuds report in property frames. Nil until the earbuds have sent them.
public struct BudsProperties: Equatable, Sendable {
    public private(set) var batteryLeft: Int?
    public private(set) var batteryRight: Int?
    /// The case's charge. The earbuds send 255 when they can't reach the case (seen on Buds3 with the
    /// earbuds out and the lid closed), so anything above 100 counts as unknown.
    public private(set) var caseBattery: Int?
    public private(set) var connectedDevices: Int?
    /// Where each earbud is: one of the `place*` values, or a number nobody has seen yet.
    public private(set) var placeLeft: Int?
    public private(set) var placeRight: Int?
    public private(set) var noiseCancelling: Bool?
    public private(set) var ambient: Bool?

    // Seen by BudsSwitch on Buds2 Pro (12-10): 3 from an earbud charging in the open case,
    // 4 only in the second before the lid closed.
    public static let placeInEar = 1, placeOut = 2, placeInOpenCase = 3, placeInCase = 4
    public static let knownPlaces = 1...4

    public static let propertyPlaceLeft = 0x0206
    public static let propertyPlaceRight = 0x0207
    public static let propertyBatteryLeft = 0x0208
    public static let propertyBatteryRight = 0x0209
    public static let propertyCaseBattery = 0x020A
    public static let propertyNoiseCancelling = 0x020C
    public static let propertyAmbient = 0x020D
    public static let propertyConnectedDevices = 0x021F
    /// Ids this app reads; any other id is "unknown" for the debug log.
    public static let readIds: Set<Int> = [
        propertyPlaceLeft, propertyPlaceRight, propertyBatteryLeft, propertyBatteryRight,
        propertyCaseBattery, propertyNoiseCancelling, propertyAmbient, propertyConnectedDevices,
    ]
    static let maxBatteryPercent = 100

    public init() {}

    /// Stores one reported property and returns whether a known value changed.
    public mutating func set(id: Int, value: UInt8) -> Bool {
        // 0 is taken as "not there": an earbud at 0 % has switched itself off anyway (BudsSwitch).
        let level: Int? = value == 0 ? nil : Int(value)
        let flag = value != 0
        switch id {
        case Self.propertyBatteryLeft where Int(value) <= Self.maxBatteryPercent && level != batteryLeft:
            batteryLeft = level
        case Self.propertyBatteryRight where Int(value) <= Self.maxBatteryPercent && level != batteryRight:
            batteryRight = level
        case Self.propertyCaseBattery where (Int(value) <= Self.maxBatteryPercent ? level : nil) != caseBattery:
            caseBattery = Int(value) <= Self.maxBatteryPercent ? level : nil
        case Self.propertyConnectedDevices where Int(value) != connectedDevices:
            connectedDevices = Int(value)
        case Self.propertyPlaceLeft where Int(value) != placeLeft:
            placeLeft = Int(value)
        case Self.propertyPlaceRight where Int(value) != placeRight:
            placeRight = Int(value)
        case Self.propertyNoiseCancelling where flag != noiseCancelling:
            noiseCancelling = flag
        case Self.propertyAmbient where flag != ambient:
            ambient = flag
        default:
            return false
        }
        return true
    }
}

public enum Smep {
    /// RFCOMM service UUID of the auto switch channel.
    public static let serviceUUID = "f8620674-a1ed-41ab-a8b9-de9ad655729d"
    /// SDP service name Galaxy Buds2 Pro advertise for it (galaxy-buds-multipoint).
    public static let serviceName = "SPPSERVICE4"

    public static let frameStart: UInt8 = 0xFC
    public static let frameEnd: UInt8 = 0xCC

    /// Flag value that makes the earbuds keep this Mac connected next to a phone.
    public static let autoSwitchEnabled = 2

    static let idSmep: UInt8 = 0x01
    public static let typeSet: UInt8 = 0x43
    public static let typeRead: UInt8 = 0x44
    public static let typeNotify: UInt8 = 0x45

    static let firstRecordOffset = 19
    static let recordLength = 30
    static let accountOffset = 19
    static let ownerIdOffset = 16
    // The firmware only asks that this is not 0 (BudsSwitch, from firmware R510XXU0AZD1).
    static let accountSelector: UInt8 = 1

    /// MDE_VERSION with the flag set to 2, without the account fields. Captured from a Samsung phone
    /// (GalaxyBudsClient pull request 729); the only frame that changes anything on its own.
    public static let enableAutoSwitchFrame: [UInt8] =
        [0xFC, 0x0B, 0x00, 0x01, 0x43, 0x04, 0x03, 0x04, 0x00, 0x00, 0x0B, 0x02, 0x1E, 0xAF, 0xCC]

    /// Tells the earbuds this host started (true) or stopped (false) playing: MDE key 0x0C, 1 or 2.
    /// Not in BudsSwitch. Captured from a Samsung phone on Buds3 (docs/BUDS3-NOTES.md): the phone sends
    /// exactly this on every play and pause, and the earbuds hand it the audio about 0.4 s later.
    public static func playbackFrame(playing: Bool) -> [UInt8] {
        frame(type: typeSet, payload: [0x04, 0x03, 0x04, 0x00, 0x00, playbackKey, playing ? 1 : 2])
    }

    static let playbackKey: UInt8 = 0x0C

    /// Message 0x71 with no payload. Captured from a Samsung phone on Buds3: sent 90 to 230 ms before its
    /// playback frame when another device was playing, and never when nothing was. Taken to be a request
    /// to interrupt the device that has the audio; without it the earbuds keep that device.
    public static let takeAudioFrame: [UInt8] = frame(type: typeTakeAudio, payload: [])

    static let typeTakeAudio: UInt8 = 0x71

    /// Asks the earbuds for their current values. It changes nothing in them.
    public static let readStatesFrame: [UInt8] = frame(type: typeRead, payload: [0x00, 0x02])

    /// Wraps a message of the given type in a frame.
    public static func frame(type: UInt8, payload: [UInt8]) -> [UInt8] {
        Frame.build(start: frameStart, end: frameEnd, head: [idSmep, type], payload: payload)
    }

    /// MDE_VERSION with the flag at 2 and the account value of a device connected alongside.
    /// The earbuds store the two bytes in the opposite order to the frame (BudsSwitch, 12-11).
    public static func accountFrame(account: UInt16) -> [UInt8] {
        frame(type: typeSet, payload: [0x04, 0x03, 0x07, 0x00, 0x00, 0x0B, UInt8(autoSwitchEnabled), accountSelector,
                                       UInt8(account >> 8), UInt8(account & 0xFF)])
    }

    public static func isIntact(_ frame: [UInt8]) -> Bool {
        Frame.isIntact(frame, start: frameStart, end: frameEnd)
    }

    public static func take(from buffer: inout [UInt8], discarded: inout Int) -> [[UInt8]] {
        Frame.take(from: &buffer, start: frameStart, end: frameEnd, discarded: &discarded)
    }

    static func isNotify(_ frame: [UInt8]) -> Bool {
        frame.count >= 9 && frame[3] == idSmep && frame[4] == typeNotify
    }

    /// A state frame: notify whose payload starts with 02 05 4C 0B (MDE_VERSION records).
    public static func isState(_ frame: [UInt8]) -> Bool {
        isNotify(frame) && frame[5] == 0x02 && frame[6] == 0x05 && frame[7] == 0x4C && frame[8] == 0x0B
    }

    /// Looks like a state frame from a different layout: notify, payload starts 02 05 ?? 0B, but not the Buds2 Pro length.
    public static func looksLikeOtherStateLayout(_ frame: [UInt8]) -> Bool {
        isNotify(frame) && frame[5] == 0x02 && frame[6] == 0x05 && frame[8] == 0x0B && frame[7] != 0x4C
    }

    /// Reads this Mac's entry out of a state frame.
    /// - Parameter hostTail: the last two bytes of this Mac's Bluetooth address.
    /// - Returns: nil when the frame is not a state frame or does not list this Mac.
    public static func readHostState(_ frame: [UInt8], hostTail: UInt16) -> HostState? {
        guard isState(frame), frame.count > firstRecordOffset else { return nil }
        let frameVersion = Int(frame[11])
        let audioOwnerIndex = frame[12]
        var state: HostState?
        var otherAccount = 0, ownerId = 0
        var p = firstRecordOffset
        // One 30-byte record per connected device: FF FF FF FF | address tail | index | flag | ...
        while p + 7 < frame.count && frame[p] == 0xFF && frame[p + 3] == 0xFF {
            let account = p + accountOffset + 1 < frame.count
                ? (Int(frame[p + accountOffset + 1]) << 8) | Int(frame[p + accountOffset]) : 0
            let tail = (UInt16(frame[p + 4]) << 8) | UInt16(frame[p + 5])
            if tail != hostTail {
                if account != 0 {
                    otherAccount = account
                    // A PC that copied a phone's account value has no id (BudsSwitch, 12-11); the last phone's is kept.
                    let id = (Int(frame[p + ownerIdOffset + 1]) << 8) | Int(frame[p + ownerIdOffset])
                    if id != 0 { ownerId = id }
                }
            } else {
                // The flag counts as set only when both the frame header and this host's own record say so.
                state = HostState(autoSwitchVersion: min(frameVersion, Int(frame[p + 7])),
                                  ownsAudio: audioOwnerIndex == frame[p + 6], account: account)
            }
            p += recordLength
        }
        guard var found = state else { return nil }
        found.otherAccount = otherAccount
        found.ownerId = ownerId
        return found
    }

    /// The address tails of every record in a state frame, for the debug log when this Mac is not among them.
    public static func recordTails(_ frame: [UInt8]) -> [UInt16] {
        guard isState(frame) else { return [] }
        var tails: [UInt16] = []
        var p = firstRecordOffset
        while p + 7 < frame.count && frame[p] == 0xFF && frame[p + 3] == 0xFF {
            tails.append((UInt16(frame[p + 4]) << 8) | UInt16(frame[p + 5]))
            p += recordLength
        }
        return tails
    }

    /// Where the properties start; past the end for a frame that holds none this app reads.
    static func firstProperty(_ frame: [UInt8]) -> Int {
        // No piece of a split message has been captured; where its properties start is not known.
        if isState(frame) || frame.count < 9 || frame[3] != idSmep || Frame.isFragment(frame) { return frame.count }
        switch frame[4] {
        case typeNotify: return 5
        // An answer repeats the id that was asked for before the properties.
        case typeRead: return 7
        default: return frame.count
        }
    }

    /// Reads a property frame (id, length, value triples) into `properties`.
    /// - Returns: whether any known value changed.
    @discardableResult
    public static func readProperties(_ frame: [UInt8], into properties: inout BudsProperties) -> Bool {
        var changed = false
        let end = frame.count - 3
        var i = firstProperty(frame)
        while i + 3 < end {
            let length = Int(frame[i + 2])
            if length == 1 {
                changed = properties.set(id: Int(frame[i]) | (Int(frame[i + 1]) << 8), value: frame[i + 3]) || changed
            }
            i += 3 + length
        }
        return changed
    }

    /// Properties in a frame that this app does not read, or reads but got in a shape it does not expect.
    public static func unknownProperties(_ frame: [UInt8]) -> [String] {
        var unknown: [String] = []
        let end = frame.count - 3
        var i = firstProperty(frame)
        while i + 3 <= end {
            let id = Int(frame[i]) | (Int(frame[i + 1]) << 8), length = Int(frame[i + 2])
            if i + 3 + length > end {
                unknown.append("\(Hex.word(id)):\(length) runs past the frame")
                break
            }
            if !BudsProperties.readIds.contains(id) || length != 1 {
                unknown.append("\(Hex.word(id)):\(length)=\(Hex.string(frame[(i + 3)..<(i + 3 + length)]))")
            } else if id == BudsProperties.propertyPlaceLeft || id == BudsProperties.propertyPlaceRight,
                      !BudsProperties.knownPlaces.contains(Int(frame[i + 3])) {
                unknown.append("\(Hex.word(id))=\(frame[i + 3]) (place value never seen on Buds2 Pro)")
            } else if id == BudsProperties.propertyBatteryLeft || id == BudsProperties.propertyBatteryRight,
                      Int(frame[i + 3]) > BudsProperties.maxBatteryPercent {
                unknown.append("\(Hex.word(id))=\(frame[i + 3]) (battery above 100, ignored)")
            }
            i += 3 + length
        }
        return unknown
    }

    /// A frame in a few words for the log: each property as "id=value"; longer values by length only.
    public static func describe(_ frame: [UInt8]) -> String {
        guard frame.count >= 5 else { return "\(frame.count) bytes, too short" }
        var text = "type \(Hex.byteHex(frame[4])), \(frame.count) bytes\(Frame.isFragment(frame) ? ", fragment" : ""):"
        if isState(frame) { text += " state" }
        let end = frame.count - 3
        var i = firstProperty(frame)
        while i + 3 <= end {
            let id = Int(frame[i]) | (Int(frame[i + 1]) << 8), length = Int(frame[i + 2])
            if i + 3 + length > end {
                text += " \(Hex.word(id)):\(length)!"
            } else if length == 1 {
                text += " \(Hex.word(id))=\(frame[i + 3])"
            } else if length == 2 {
                text += " \(Hex.word(id))=\(Int(frame[i + 3]) | (Int(frame[i + 4]) << 8))"
            } else {
                text += " \(Hex.word(id)):\(length)"
            }
            i += 3 + length
        }
        return text
    }

    /// Whether this app knows what kind of frame this is (for the debug log's "unknown message" lines).
    public static func isKnownKind(_ frame: [UInt8]) -> Bool {
        guard frame.count >= 5, frame[3] == idSmep, !Frame.isFragment(frame) else { return false }
        return isState(frame) || frame[4] == typeNotify || frame[4] == typeRead
    }
}

/// The earbuds' other channel, the one Samsung's app changes settings on. The MVP only sends message 113 on it.
public enum SettingsChannel {
    public static let serviceUUID = "2e73a4ad-332d-41fc-90e2-16bef06523f2"
    public static let frameStart: UInt8 = 0xFD
    public static let frameEnd: UInt8 = 0xDD

    /// Tells the earbuds which class of device this is (GalaxyBudsClient: PROFILE_CONTROL). They never keep two
    /// devices of the "computer" class together. Firmware R510XXU0AZD1 also treats it as a request for the sound,
    /// so BudsSwitch sends it only while it is the one connected device.
    public static let messageDeviceClass: UInt8 = 113
    public static let classPhone: UInt8 = 2

    public static func frame(message: UInt8, payload: [UInt8]) -> [UInt8] {
        Frame.build(start: frameStart, end: frameEnd, head: [message], payload: payload)
    }

    public static func message(_ frame: [UInt8]) -> UInt8? { frame.count > 3 ? frame[3] : nil }

    public static func payload(_ frame: [UInt8]) -> ArraySlice<UInt8> {
        frame.count >= Frame.minLength ? frame[4..<(frame.count - 3)] : []
    }

    public static func take(from buffer: inout [UInt8], discarded: inout Int) -> [[UInt8]] {
        Frame.take(from: &buffer, start: frameStart, end: frameEnd, discarded: &discarded)
    }
}

/// Which RFCOMM channel a frame goes out on.
public enum ChannelKind: String, Sendable {
    case smep
    case settings
}

/// Everything this app may send to the earbuds. Nothing else can be sent: the Bluetooth layer only
/// accepts this type, so a new kind of write has to be added here, where the tests see it.
public enum Outgoing: Equatable, Sendable {
    /// SMEP: MDE_VERSION, flag 2, short form.
    case enableAutoSwitch
    /// SMEP: MDE_VERSION, flag 2, with the account value of a device alongside.
    case account(UInt16)
    /// SMEP: read of property 0x0200. Changes nothing.
    case readStates
    /// Settings channel: message 113, class Phone.
    case deviceClassPhone
    /// SMEP: MDE key 0x0C, this Mac started or stopped playing, as a Samsung phone announces it.
    case playback(playing: Bool)
    /// SMEP: message 0x71, sent before `playback(playing: true)` when another device has the audio.
    case takeAudio

    public var bytes: [UInt8] {
        switch self {
        case .enableAutoSwitch: Smep.enableAutoSwitchFrame
        case .account(let value): Smep.accountFrame(account: value)
        case .readStates: Smep.readStatesFrame
        case .deviceClassPhone: SettingsChannel.frame(message: SettingsChannel.messageDeviceClass, payload: [SettingsChannel.classPhone])
        case .playback(let playing): Smep.playbackFrame(playing: playing)
        case .takeAudio: Smep.takeAudioFrame
        }
    }

    public var channel: ChannelKind {
        self == .deviceClassPhone ? .settings : .smep
    }

    public var label: String {
        switch self {
        case .enableAutoSwitch: "auto-switch flag"
        case .account: "account value"
        case .readStates: "state read request"
        case .deviceClassPhone: "device class phone (msg 113)"
        case .playback(let playing): playing ? "playback started" : "playback stopped"
        case .takeAudio: "take the audio"
        }
    }
}
