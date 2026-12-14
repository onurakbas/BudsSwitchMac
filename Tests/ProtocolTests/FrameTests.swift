import Testing
@testable import BudsProtocol

/// The two frames the task names, plus the frame and buffer checks of BudsSwitch's SelfTest.cs.
struct FrameTests {
    static let flagFrame = "FC 0B 00 01 43 04 03 04 00 00 0B 02 1E AF CC"
    static let readFrame = "FC 06 00 01 44 00 02 9B 97 CC"

    @Test func crc_flagFrame_isAF1E() {
        #expect(CRC16.compute([0x01, 0x43, 0x04, 0x03, 0x04, 0x00, 0x00, 0x0B, 0x02]) == 0xAF1E)
    }

    @Test func crc_readFrame_is979B() {
        #expect(CRC16.compute([0x01, 0x44, 0x00, 0x02]) == 0x979B)
    }

    @Test func crc_standardCheckValue() {
        // CRC-16/XMODEM check value for "123456789".
        #expect(CRC16.compute(Array("123456789".utf8)) == 0x31C3)
    }

    @Test func enableAutoSwitchFrame_bytes_matchCapturedPhoneFrame() {
        #expect(Hex.string(Smep.enableAutoSwitchFrame) == Self.flagFrame)
        #expect(Smep.isIntact(Smep.enableAutoSwitchFrame))
    }

    @Test func frame_autoSwitchMessage_matchesCapturedPhoneFrame() {
        #expect(Smep.frame(type: 0x43, payload: [0x04, 0x03, 0x04, 0x00, 0x00, 0x0B, 0x02]) == Hex.bytes(Self.flagFrame))
    }

    // Captured from a Samsung phone talking to Buds3 (btsnoop, 2026-12-14); the sequence byte there was
    // 0x40 or 0xC0 and is not covered by the CRC.
    @Test func playbackFrames_matchCapturedPhoneFrames() {
        #expect(Hex.string(Smep.playbackFrame(playing: true)) == "FC 0B 00 01 43 04 03 04 00 00 0C 01 EA 06 CC")
        #expect(Hex.string(Smep.playbackFrame(playing: false)) == "FC 0B 00 01 43 04 03 04 00 00 0C 02 89 36 CC")
        #expect(Outgoing.playback(playing: true).channel == .smep)
        #expect(Hex.string(Smep.takeAudioFrame) == "FC 04 00 01 71 87 5D CC")
    }

    @Test func readStatesFrame_bytes_areAReadOfProperty0200() {
        #expect(Hex.string(Smep.readStatesFrame) == Self.readFrame)
        #expect(Smep.isIntact(Smep.readStatesFrame))
    }

    @Test func accountFrame_valueFromState_goesOutInTheOrderTheEarbudsStoreIt() {
        #expect(Smep.accountFrame(account: 0x1234) == Smep.frame(type: 0x43, payload: [0x04, 0x03, 0x07, 0x00, 0x00, 0x0B, 0x02, 0x01, 0x12, 0x34]))
        #expect(Smep.isIntact(Smep.accountFrame(account: 0x1234)))
    }

    @Test func settingsFrame_deviceClass_isIntactWithSettingsMarkers() {
        let frame = Outgoing.deviceClassPhone.bytes
        #expect(frame == [0xFD, 0x04, 0x00, 113, 2] + crcBytes([113, 2]) + [0xDD])
        #expect(Frame.isIntact(frame, start: 0xFD, end: 0xDD))
    }

    // From SelfTest.cs: noise control frames worked out by hand there; they check the settings framing
    // and CRC. This app never sends them.
    @Test func settingsFrame_noiseControlBytes_matchBudsSwitch() {
        #expect(Hex.string(SettingsChannel.frame(message: 120, payload: [0])) == "FD 04 00 78 00 F0 81 DD")
        #expect(Hex.string(SettingsChannel.frame(message: 120, payload: [1])) == "FD 04 00 78 01 D1 91 DD")
        #expect(Hex.string(SettingsChannel.frame(message: 120, payload: [2])) == "FD 04 00 78 02 B2 A1 DD")
    }

    @Test func takeFrames_partialFrame_waitsForRest() {
        let first = Samples.bytes(Samples.propertiesTwoDevices)
        let second = Samples.bytes(Samples.statePcOwnsAudio)
        var buffer: [UInt8] = [0x00, 0x17] + first[..<5]
        #expect(Smep.take(from: &buffer).isEmpty)
        #expect(buffer.count == 5)
        buffer += first[5...]
        buffer += second
        let taken = Smep.take(from: &buffer)
        #expect(taken == [first, second])
        #expect(buffer.isEmpty)
    }

    @Test func takeFrames_corruptedFrame_isDroppedAndNextFrameSurvives() {
        var corrupted = Samples.bytes(Samples.propertiesBattery77)
        corrupted[24] ^= 0xFF
        let first = Samples.bytes(Samples.propertiesTwoDevices)
        var buffer = corrupted + first
        var discarded = 0
        let taken = Smep.take(from: &buffer, discarded: &discarded)
        #expect(taken == [first])
        #expect(discarded == corrupted.count)
    }

    @Test func takeFrames_settingsMarkers_returnsEveryFrame() {
        let extended: [UInt8] = [11, 0, 64, 60, 1, 0, 0x13, 85, 0xAB]
        var mixed = SettingsChannel.frame(message: 120, payload: [0])
            + SettingsChannel.frame(message: 97, payload: extended)
            + SettingsChannel.frame(message: 96, payload: [11, 64, 60, 1, 0, 0x31, 101, 0])
        var discarded = 0
        let frames = SettingsChannel.take(from: &mixed, discarded: &discarded)
        #expect(frames.count == 3)
        #expect(mixed.isEmpty)
        #expect(SettingsChannel.message(frames[1]) == 97)
        #expect(Array(SettingsChannel.payload(frames[1])) == extended)
    }

    @Test func takeFrames_oneByteAtATime_assemblesEveryFrame() {
        let stream = Samples.all.map(Samples.bytes).flatMap { $0 }
        var buffer: [UInt8] = []
        var frames: [[UInt8]] = []
        for byte in stream {
            buffer.append(byte)
            frames += Smep.take(from: &buffer)
        }
        #expect(frames == Samples.all.map(Samples.bytes))
    }

    @Test func parsers_randomBytes_neverCrash() {
        var generator = SplitMix(seed: 0xB0D5)
        var props = BudsProperties()
        for _ in 0..<5000 {
            let length = Int(generator.next() % 120)
            var bytes = (0..<length).map { _ in UInt8(truncatingIfNeeded: generator.next()) }
            // Make some of them look like frames so the deeper paths run too.
            if length > 9 && generator.next() % 2 == 0 {
                bytes[0] = 0xFC; bytes[3] = 0x01; bytes[4] = [0x44, 0x45][Int(generator.next() % 2)]
                if generator.next() % 2 == 0 { bytes[5] = 0x02; bytes[6] = 0x05; bytes[7] = 0x4C; bytes[8] = 0x0B }
            }
            _ = Smep.readProperties(bytes, into: &props)
            _ = Smep.describe(bytes)
            _ = Smep.unknownProperties(bytes)
            _ = Smep.readHostState(bytes, hostTail: 0x11AA)
            _ = Smep.recordTails(bytes)
            _ = Smep.isKnownKind(bytes)
            _ = SettingsChannel.payload(bytes)
            var buffer = bytes
            _ = Smep.take(from: &buffer)
        }
    }

    private func crcBytes(_ body: [UInt8]) -> [UInt8] {
        let crc = CRC16.compute(body)
        return [UInt8(crc & 0xFF), UInt8(crc >> 8)]
    }
}

extension Smep {
    static func take(from buffer: inout [UInt8]) -> [[UInt8]] {
        var discarded = 0
        return take(from: &buffer, discarded: &discarded)
    }
}

struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
