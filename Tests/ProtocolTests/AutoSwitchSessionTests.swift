import Testing
@testable import BudsProtocol

final class RecordingIO: AutoSwitchIO {
    var sent: [Outgoing] = []
    var lines: [String] = []
    var debugLines: [String] = []
    var kept: [Int] = []
    var settingsOpenRequests = 0
    var sendSucceeds = true

    func send(_ frame: Outgoing) -> Bool { sent.append(frame); return sendSucceeds }
    func log(_ line: String) { lines.append(line) }
    func debug(_ line: String) { debugLines.append(line) }
    func keepAccount(_ value: Int) { kept.append(value) }
    func openSettingsChannel() { settingsOpenRequests += 1 }
}

/// The connection flow of BudsWatcher.ReadChannel, driven event by event.
struct AutoSwitchSessionTests {
    private func session(_ io: RecordingIO, knownAccount: Int = 0, tail: UInt16? = Samples.pcTail) -> AutoSwitchSession {
        AutoSwitchSession(name: "Buds", hostTail: tail, knownAccount: knownAccount, io: io)
    }

    @Test func playback_waitsForTheFlag_thenSaysEachChangeOnce() {
        let io = RecordingIO()
        let s = session(io)
        s.playbackChanged(playing: true)
        #expect(io.sent.isEmpty)
        s.settleElapsed()
        io.sent = []
        s.playbackChanged(playing: true)
        s.playbackChanged(playing: true)
        s.playbackChanged(playing: false)
        #expect(io.sent == [.playback(playing: true), .playback(playing: false)])
    }

    @Test func playback_whileAnotherDeviceHasTheAudio_asksForItFirst() {
        let io = RecordingIO()
        let s = session(io)
        s.received(Samples.bytes(Samples.statePhoneOwnsAudio))
        s.settleElapsed()
        io.sent = []
        s.playbackChanged(playing: true)
        #expect(io.sent == [.takeAudio, .playback(playing: true)])
    }

    @Test func nothingIsSentBeforeTheFourSeconds() {
        let io = RecordingIO()
        let s = session(io)
        s.received(Samples.bytes(Samples.stateFlagNotSet))
        s.received(Samples.bytes(Samples.propertiesBattery77))
        #expect(io.sent.isEmpty)
        #expect(s.flagOutcome == .waiting)
    }

    @Test func noStateInFourSeconds_writesFlagThenReadsThenOpensSettings() {
        let io = RecordingIO()
        let s = session(io)
        s.settleElapsed()
        #expect(io.sent == [.enableAutoSwitch, .readStates])
        #expect(io.settingsOpenRequests == 1)
        #expect(s.flagOutcome == .written(previous: nil))
        #expect(io.lines.contains("Buds: auto-switch flag written (was: unknown)"))
    }

    @Test func flagReportedAsOne_isWritten() {
        let io = RecordingIO()
        let s = session(io)
        s.received(Samples.bytes(Samples.stateFlagNotSet))
        #expect(s.flag == 1)
        // The phone's record in this capture holds the sanitized account value 44 DD (stored low byte first).
        #expect(io.kept == [0xDD44])
        s.settleElapsed()
        #expect(io.sent == [.enableAutoSwitch, .account(0xDD44), .readStates])
        #expect(s.flagOutcome == .written(previous: 1))
    }

    @Test func flagReportedAsTwo_isNotWritten() {
        let io = RecordingIO()
        let s = session(io)
        s.received(Samples.bytes(Samples.statePcOnly))
        s.settleElapsed()
        #expect(io.sent == [.readStates])
        #expect(s.flagOutcome == .alreadySet)
    }

    @Test func settleTwice_sendsOnce() {
        let io = RecordingIO()
        let s = session(io)
        s.settleElapsed()
        s.settleElapsed()
        #expect(io.sent.count == 2)
    }

    @Test func unknownHostTail_stillWritesTheFlag() {
        let io = RecordingIO()
        let s = session(io, tail: nil)
        s.received(Samples.bytes(Samples.statePcOnly))
        s.settleElapsed()
        #expect(io.sent.first == .enableAutoSwitch)
    }

    @Test func stateWithoutThisMac_isLoggedOnceAndFlagWritten() {
        let io = RecordingIO()
        let s = session(io, tail: 0x9999)
        s.received(Samples.bytes(Samples.statePcOwnsAudio))
        s.received(Samples.bytes(Samples.statePcOwnsAudio))
        #expect(io.lines.filter { $0.contains("does not list this Mac") }.count == 1)
        s.settleElapsed()
        #expect(io.sent.first == .enableAutoSwitch)
    }

    @Test func knownAccount_isWrittenAfterTheFlag() {
        let io = RecordingIO()
        let s = session(io, knownAccount: 0x1234)
        s.settleElapsed()
        #expect(io.sent == [.enableAutoSwitch, .account(0x1234), .readStates])
        #expect(s.account == 0x1234)
    }

    @Test func accountAlreadyHeld_isNotWrittenAgain() {
        let io = RecordingIO()
        let s = session(io, knownAccount: 0x1234)
        var frame = Samples.bytes(Samples.statePcOnly)
        // This Mac's record is the first one, at 19; its account bytes at +19 / +20, low byte first.
        (frame[19 + 19], frame[19 + 20]) = (0x34, 0x12)
        s.received(fix(frame))
        s.settleElapsed()
        #expect(io.sent == [.readStates])
    }

    @Test func accountOfDeviceAlongside_isKeptAndWrittenOnce() {
        let io = RecordingIO()
        let s = session(io)
        var frame = Samples.bytes(Samples.statePcOwnsAudio)
        // The phone's record is the second one, at 49.
        (frame[49 + 19], frame[49 + 20]) = (0x34, 0x12)
        s.settleElapsed()
        io.sent.removeAll()
        s.received(fix(frame))
        #expect(io.kept == [0x1234])
        #expect(io.sent == [.account(0x1234)])
        s.received(fix(frame))
        #expect(io.sent == [.account(0x1234)])
    }

    @Test func deviceClass_onlyWithAccountOneDeviceAndSettingsOpen() {
        let io = RecordingIO()
        let s = session(io, knownAccount: 0x1234)
        s.settleElapsed()
        // Account held, but the device count is not known yet and the settings channel is closed.
        #expect(!io.sent.contains(.deviceClassPhone))
        s.settingsChannelOpened()
        #expect(!io.sent.contains(.deviceClassPhone))
        s.received(Samples.bytes(Samples.propertiesTwoDevices))
        #expect(!io.sent.contains(.deviceClassPhone))
        s.received(Smep.frame(type: 0x45, payload: [0x1F, 0x02, 0x01, 0x01]))
        #expect(io.sent.filter { $0 == .deviceClassPhone }.count == 1)
        // Once per connection.
        s.received(Smep.frame(type: 0x45, payload: [0x1F, 0x02, 0x01, 0x02]))
        s.received(Smep.frame(type: 0x45, payload: [0x1F, 0x02, 0x01, 0x01]))
        #expect(io.sent.filter { $0 == .deviceClassPhone }.count == 1)
    }

    @Test func deviceClass_neverWithoutAccount() {
        let io = RecordingIO()
        let s = session(io)
        s.settleElapsed()
        s.settingsChannelOpened()
        s.received(Smep.frame(type: 0x45, payload: [0x1F, 0x02, 0x01, 0x01]))
        #expect(!io.sent.contains(.deviceClassPhone))
    }

    @Test func failedFlagWrite_isReported() {
        let io = RecordingIO()
        io.sendSucceeds = false
        let s = session(io)
        s.settleElapsed()
        #expect(s.flagOutcome == .writeFailed)
        #expect(io.lines.contains("Buds: auto-switch flag NOT written"))
    }

    @Test func audioOwnerChange_isLogged() {
        let io = RecordingIO()
        let s = session(io)
        #expect(s.received(Samples.bytes(Samples.statePcOwnsAudio)))
        #expect(s.received(Samples.bytes(Samples.statePhoneOwnsAudio)))
        #expect(s.ownsAudio == false)
        #expect(io.lines.contains("Buds: audio owner: other device"))
    }

    @Test func unknownMessages_goToTheDebugLog() {
        let io = RecordingIO()
        let s = session(io)
        s.received(Smep.frame(type: 0x50, payload: [1, 2, 3]))
        s.received(Smep.frame(type: 0x45, payload: [0x99, 0x02, 0x01, 7]))
        #expect(io.debugLines.contains { $0.hasPrefix("unknown SMEP message: FC") })
        #expect(io.debugLines.contains("unknown properties: 0299:1=07"))
    }

    /// Recomputes the CRC after a test changed bytes in a captured frame.
    private func fix(_ frame: [UInt8]) -> [UInt8] {
        var out = frame
        let crc = CRC16.compute(frame[3..<(frame.count - 3)])
        out[frame.count - 3] = UInt8(crc & 0xFF)
        out[frame.count - 2] = UInt8(crc >> 8)
        return out
    }
}
