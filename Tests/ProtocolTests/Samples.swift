@testable import BudsProtocol

/// Frames captured by BudsSwitch from real Galaxy Buds2 Pro (SelfTest.cs). In the state frames the PC's
/// address ends in 11 AA and the phone's in 22 BB; the phone's two other values are 33 CC and 44 DD.
/// The sanitizing and the recomputed checksums are BudsSwitch's.
enum Samples {
    static let pcTail: UInt16 = 0x11AA
    static let phoneTail: UInt16 = 0x22BB

    static let statePcOnly =
        "FC 53 90 01 45 02 05 4C 0B 00 80 02 01 00 00 00 01 1E 00 FF FF FF FF 11 AA 01 02 41 00 15 00 00 00 00 00 00 00 00 00 00 00 04 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 E3 45 18 6B DB B7 CC"
    static let statePcOwnsAudio =
        "FC 53 90 01 45 02 05 4C 0B 00 85 02 01 00 00 00 01 1E 00 FF FF FF FF 11 AA 01 02 41 00 15 00 00 00 00 00 00 00 00 00 00 00 04 00 00 00 00 00 00 00 FF FF FF FF 22 BB 02 02 41 00 15 00 00 00 00 00 33 CC 00 44 DD 00 03 00 00 00 00 00 00 00 00 A6 20 19 6B C8 DB CC"
    static let statePhoneOwnsAudio =
        "FC 53 10 01 45 02 05 4C 0B 01 87 02 02 44 DD 80 01 1E 00 FF FF FF FF 22 BB 02 02 41 00 15 00 00 00 00 00 33 CC 00 44 DD 00 04 78 0B 00 00 00 00 00 FF FF FF FF 11 AA 01 02 41 00 15 00 00 00 00 00 00 00 00 00 00 00 04 00 00 00 00 00 00 00 00 A2 22 19 6B 94 F2 CC"
    static let stateFlagNotSet =
        "FC 53 50 01 45 02 05 4C 0B 00 81 01 01 00 00 00 01 1E 00 FF FF FF FF 11 AA 01 01 41 00 15 00 00 00 00 00 00 00 00 00 00 00 04 00 00 00 00 00 00 00 FF FF FF FF 22 BB 02 02 40 00 00 00 00 00 00 00 33 CC 00 44 DD 00 04 00 00 00 00 00 00 00 00 8E 23 19 6B 33 76 CC"
    static let propertiesBattery77 =
        "FC 20 D0 01 45 02 02 01 01 03 02 01 00 06 02 01 01 07 02 01 01 08 02 01 4D 09 02 01 4D 0A 02 01 FF 63 E8 CC"
    static let propertiesTwoDevices = "FC 08 10 01 45 1F 02 01 02 C5 C5 CC"

    static let all = [statePcOnly, statePcOwnsAudio, statePhoneOwnsAudio, stateFlagNotSet, propertiesBattery77, propertiesTwoDevices]

    static func bytes(_ hex: String) -> [UInt8] { Hex.bytes(hex)! }
}
