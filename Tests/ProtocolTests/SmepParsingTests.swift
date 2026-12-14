import Testing
@testable import BudsProtocol

/// The parsing checks of BudsSwitch's SelfTest.cs, on the same captured frames.
struct SmepParsingTests {
    private func host(_ hex: String, _ tail: UInt16) -> HostState? {
        guard var state = Smep.readHostState(Samples.bytes(hex), hostTail: tail) else { return nil }
        (state.account, state.otherAccount, state.ownerId) = (0, 0, 0)
        return state
    }

    @Test func pcIsOnlyDevice_flagSetAndOwnsAudio() {
        #expect(host(Samples.statePcOnly, Samples.pcTail) == HostState(autoSwitchVersion: 2, ownsAudio: true))
    }

    @Test func pcOwnsAudio_ownsAudioTrue() {
        #expect(host(Samples.statePcOwnsAudio, Samples.pcTail) == HostState(autoSwitchVersion: 2, ownsAudio: true))
    }

    @Test func phoneOwnsAudioRecordsReordered_ownsAudioFalse() {
        #expect(host(Samples.statePhoneOwnsAudio, Samples.pcTail) == HostState(autoSwitchVersion: 2, ownsAudio: false))
    }

    @Test func phoneOwnsAudio_phoneRecordOwnsAudio() {
        #expect(host(Samples.statePhoneOwnsAudio, Samples.phoneTail) == HostState(autoSwitchVersion: 2, ownsAudio: true))
    }

    @Test func flagNotSet_versionOne() {
        #expect(host(Samples.stateFlagNotSet, Samples.pcTail) == HostState(autoSwitchVersion: 1, ownsAudio: true))
    }

    @Test func unknownHost_returnsNil() {
        #expect(host(Samples.statePcOwnsAudio, 0x1234) == nil)
        #expect(Smep.recordTails(Samples.bytes(Samples.statePcOwnsAudio)) == [0x11AA, 0x22BB])
    }

    @Test func propertyFrame_isNotAState() {
        #expect(host(Samples.propertiesBattery77, Samples.pcTail) == nil)
    }

    @Test func accounts_alongsideAndOwn() {
        var alongside = Samples.bytes(Samples.statePhoneOwnsAudio)
        let phoneRecord = alongside[23] == UInt8(Samples.phoneTail >> 8) ? 19 : 49
        alongside[phoneRecord + 19] = 0x34
        alongside[phoneRecord + 20] = 0x12
        let beside = Smep.readHostState(alongside, hostTail: Samples.pcTail)
        #expect(beside?.account == 0 && beside?.otherAccount == 0x1234)
        #expect(beside?.ownerId == 0xCC33)
        let own = Smep.readHostState(alongside, hostTail: Samples.phoneTail)
        #expect(own?.account == 0x1234 && own?.otherAccount == 0 && own?.ownerId == 0)
        alongside[phoneRecord + 19] = 0
        alongside[phoneRecord + 20] = 0
        let bare = Smep.readHostState(alongside, hostTail: Samples.pcTail)
        #expect(bare?.otherAccount == 0 && bare?.ownerId == 0)
    }

    @Test func batteryFrame_readsBothSidesAndPlaces() {
        var properties = BudsProperties()
        #expect(Smep.readProperties(Samples.bytes(Samples.propertiesBattery77), into: &properties))
        #expect(properties.batteryLeft == 77 && properties.batteryRight == 77 && properties.connectedDevices == nil)
        #expect(properties.placeLeft == BudsProperties.placeInEar && properties.placeRight == BudsProperties.placeInEar)
        #expect(!Smep.readProperties(Samples.bytes(Samples.propertiesBattery77), into: &properties))
        #expect(Smep.readProperties(Samples.bytes(Samples.propertiesTwoDevices), into: &properties))
        #expect(properties.connectedDevices == 2)
        #expect(!Smep.readProperties(Samples.bytes(Samples.statePhoneOwnsAudio), into: &properties))
    }

    @Test func battery_zeroMeansNotThere_andAbove100IsIgnored() {
        var worn = BudsProperties()
        _ = worn.set(id: 0x0208, value: 60)
        #expect(worn.set(id: 0x0208, value: 0) && worn.batteryLeft == nil)
        #expect(!worn.set(id: 0x0209, value: 0) && worn.batteryRight == nil)
        #expect(!worn.set(id: 0x0209, value: 0xFF) && worn.batteryRight == nil)
    }

    @Test func caseBattery_255MeansUnknown() {
        var worn = BudsProperties()
        #expect(worn.set(id: 0x020A, value: 94) && worn.caseBattery == 94)
        #expect(worn.set(id: 0x020A, value: 0xFF) && worn.caseBattery == nil)
        let again = worn.set(id: 0x020A, value: 0xFF)
        #expect(!again)
        #expect(worn.set(id: 0x020A, value: 27) && worn.caseBattery == 27)
    }

    @Test func noiseControl_ambientOnThenOff() {
        var worn = BudsProperties()
        #expect(Smep.readProperties(Smep.frame(type: 0x45, payload: [0x0C, 0x02, 0x01, 0, 0x0D, 0x02, 0x01, 1]), into: &worn))
        #expect(worn.ambient == true && worn.noiseCancelling == false)
        #expect(Smep.readProperties(Smep.frame(type: 0x45, payload: [0x0C, 0x02, 0x01, 0, 0x0D, 0x02, 0x01, 0]), into: &worn))
        #expect(!Smep.readProperties(Smep.frame(type: 0x45, payload: [0x0C, 0x02, 0x01, 0, 0x0D, 0x02, 0x01, 0]), into: &worn))
    }

    @Test func answerToRead_skipsTheAskedIdAndLongValues() {
        // An answer as GalaxyBudsClient decodes it; not captured from earbuds (SelfTest.cs).
        var answered = BudsProperties()
        let answer = Smep.frame(type: 0x44, payload: [0x00, 0x02, 0x08, 0x02, 0x01, 60, 0x24, 0x02, 0x04, 1, 2, 3, 4, 0x09, 0x02, 0x01, 55])
        #expect(Smep.readProperties(answer, into: &answered))
        #expect(answered.batteryLeft == 60 && answered.batteryRight == 55)
        #expect(Smep.describe(answer).hasSuffix(": 0208=60 0224:4 0209=55"))
        #expect(Smep.unknownProperties(answer) == ["0224:4=01 02 03 04"])
    }

    @Test func pieceOfASplitMessage_isNotRead() {
        var answered = BudsProperties()
        var piece = Smep.frame(type: 0x45, payload: [0x08, 0x02, 0x01, 5])
        piece[2] |= 0x20
        #expect(Smep.isIntact(piece))
        #expect(!Smep.readProperties(piece, into: &answered) && answered.batteryLeft == nil)
        #expect(Smep.describe(piece).hasSuffix("fragment:"))
        #expect(!Smep.isKnownKind(piece))
    }

    @Test func describe_capturedBatteryFrame_listsEveryProperty() {
        #expect(Smep.describe(Samples.bytes(Samples.propertiesBattery77)).hasSuffix(": 0202=1 0203=0 0206=1 0207=1 0208=77 0209=77 020A=255"))
    }

    @Test func unknownPlaceValue_isReportedAndStoredButNotKnown() {
        var props = BudsProperties()
        let frame = Smep.frame(type: 0x45, payload: [0x06, 0x02, 0x01, 9])
        #expect(Smep.readProperties(frame, into: &props) && props.placeLeft == 9)
        #expect(!BudsProperties.knownPlaces.contains(props.placeLeft!))
        #expect(Smep.unknownProperties(frame) == ["0206=9 (place value never seen on Buds2 Pro)"])
    }

    @Test func stateWithOtherLength_isRecognisedAsOtherLayout() {
        var frame = Samples.bytes(Samples.statePcOnly)
        frame[7] = 0x50
        #expect(!Smep.isState(frame))
        #expect(Smep.looksLikeOtherStateLayout(frame))
    }

    @Test func outgoing_onlyFourKinds_withTheExpectedBytesAndChannels() {
        #expect(Outgoing.enableAutoSwitch.bytes == Samples.bytes(FrameTests.flagFrame))
        #expect(Outgoing.readStates.bytes == Samples.bytes(FrameTests.readFrame))
        #expect(Outgoing.account(0xBEEF).bytes == Smep.accountFrame(account: 0xBEEF))
        #expect(Outgoing.deviceClassPhone.channel == .settings)
        #expect([Outgoing.enableAutoSwitch, .readStates, .account(1)].allSatisfy { $0.channel == .smep })
    }
}
