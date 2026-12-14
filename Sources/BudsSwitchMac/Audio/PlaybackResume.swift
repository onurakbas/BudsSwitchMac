import Foundation
import CoreAudio

/// Undoes the pause the earbuds send when this Mac starts playing while another device had the audio.
///
/// Seen on Buds3 (docs/BUDS3-NOTES.md): when the phone held the audio a few seconds earlier and the Mac
/// starts playing, the earbuds send the Mac an AVRCP Pause about 0.6 s later, then hand it the audio
/// anyway about a second after that. The player stays paused. Samsung devices presumably claim the audio
/// some other way first; that message isn't known, so nothing new is written to the earbuds. Instead, when
/// the earbuds hand this Mac the audio within a few seconds of the Mac starting to play, the Now Playing app
/// gets a Play command. Play, not play/pause: a player that is already playing is left alone.
final class PlaybackResume {
    static let enabledKey = "resumeAfterSwitch"
    /// How soon after the Mac starts playing the hand-over must come. Seen: 0.3 to 2.1 s.
    static let window: TimeInterval = 4

    /// CoreAudio's id for the earbuds' output device, upper case, such as `AA-BB-CC-DD-EE-FF:OUTPUT`.
    private let outputUID: String
    private let name: String
    private var device: AudioObjectID?
    private var startedAt: Date?
    private var devicesListener: AudioObjectPropertyListenerBlock?
    private var runningListener: AudioObjectPropertyListenerBlock?
    private var running = false
    /// Called when this Mac starts (true) or stops (false) playing to the earbuds.
    var onPlayingChanged: ((Bool) -> Void)?

    private static var enabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    /// `address` is the earbuds' Bluetooth address; CoreAudio names their output device after it.
    init(address: String, name: String) {
        outputUID = (address.replacingOccurrences(of: ":", with: "-") + ":output").uppercased()
        self.name = name
        var devices = Self.address(kAudioHardwarePropertyDevices)
        // The earbuds' output device can appear a moment after the link; look again whenever the list changes.
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.attach() }
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &devices, .main, listener)
        devicesListener = listener
        attach()
    }

    deinit {
        var devices = Self.address(kAudioHardwarePropertyDevices)
        if let devicesListener {
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &devices, .main, devicesListener)
        }
        detach()
    }

    /// Call when the earbuds report that this Mac now has the audio, after another device had it.
    func audioMovedHere() {
        guard let startedAt else { return }
        let elapsed = Date().timeIntervalSince(startedAt)
        guard elapsed <= Self.window else { return }
        self.startedAt = nil
        guard Self.enabled else {
            AppLog.shared.write("\(name): this Mac got the audio \(Self.seconds(elapsed)) after it started playing; resuming is off")
            return
        }
        let sent = MediaCommand.play()
        AppLog.shared.write("\(name): this Mac got the audio \(Self.seconds(elapsed)) after it started playing; "
                            + (sent ? "sent Play in case the earbuds paused it" : "couldn't send Play"))
    }

    // MARK: CoreAudio

    private func attach() {
        guard let found = findDevice() else {
            if device != nil { AppLog.shared.debug("\(name): output device gone") }
            detach()
            return
        }
        guard found != device else { return }
        detach()
        device = found
        AppLog.shared.debug("\(name): watching output device \(found) for playback")
        // Already playing when the earbuds connect: remembered, not announced as a start.
        var runningAddress = Self.address(kAudioDevicePropertyDeviceIsRunningSomewhere)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        if AudioObjectGetPropertyData(found, &runningAddress, 0, nil, &size, &value) == noErr { running = value != 0 }
        var running = Self.address(kAudioDevicePropertyDeviceIsRunningSomewhere)
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.runningChanged() }
        AudioObjectAddPropertyListenerBlock(found, &running, .main, listener)
        runningListener = listener
    }

    private func detach() {
        if let device, let runningListener {
            var running = Self.address(kAudioDevicePropertyDeviceIsRunningSomewhere)
            AudioObjectRemovePropertyListenerBlock(device, &running, .main, runningListener)
        }
        device = nil
        runningListener = nil
    }

    private func runningChanged() {
        guard let device else { return }
        var property = Self.address(kAudioDevicePropertyDeviceIsRunningSomewhere)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &property, 0, nil, &size, &value) == noErr else { return }
        let now = value != 0
        guard now != running else { return }
        running = now
        pendingChecks.forEach { $0.cancel() }
        pendingChecks = []
        if now {
            // Which process is playing shows up in CoreAudio a moment after the device starts; look a few times.
            let began = Date()
            for delay in Self.checkDelays {
                let item = DispatchWorkItem { [weak self] in self?.checkForMedia(began: began, last: delay == Self.checkDelays.last) }
                pendingChecks.append(item)
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
            }
        } else if announced {
            announced = false
            AppLog.shared.debug("\(name): this Mac stopped playing to the earbuds")
            onPlayingChanged?(false)
        }
    }

    /// Seconds after the device starts at which the playing processes are looked at.
    private static let checkDelays: [TimeInterval] = [0.05, 0.25, 0.6]
    private var pendingChecks: [DispatchWorkItem] = []
    /// Whether a start of playback was passed on, so the matching stop is passed on too.
    private var announced = false

    private func checkForMedia(began: Date, last: Bool) {
        guard running, !announced else { return }
        // Before macOS 14.2 CoreAudio can't say who is playing; then every start counts, as it used to.
        let apps = Self.playingApps() ?? ["an app"]
        if let app = apps.first(where: { !Self.isSystemSound($0) }) {
            announced = true
            startedAt = began
            AppLog.shared.debug("\(name): this Mac started playing to the earbuds (\(app))")
            onPlayingChanged?(true)
        } else if last {
            AppLog.shared.debug("\(name): ignored a sound that isn't media (\(apps.isEmpty ? "no app" : apps.joined(separator: ", ")))")
        }
    }

    /// Alerts and notifications play through systemsoundserverd; command line tools such as afplay have no
    /// bundle id. Neither is media someone wants to listen to, so neither takes the audio from the phone.
    private static func isSystemSound(_ bundleID: String) -> Bool {
        bundleID.isEmpty || bundleID == "systemsoundserverd" || bundleID == Bundle.main.bundleIdentifier
    }

    /// Bundle ids of the processes playing audio right now; nil where CoreAudio can't tell (before macOS 14.2).
    private static func playingApps() -> [String]? {
        var list = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr else { return nil }
        guard size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &ids) == noErr else { return nil }
        return ids.compactMap { id in
            var runningAddress = address(kAudioProcessPropertyIsRunningOutput)
            var value: UInt32 = 0
            var valueSize = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(id, &runningAddress, 0, nil, &valueSize, &value) == noErr, value != 0 else { return nil }
            var bundleAddress = address(kAudioProcessPropertyBundleID)
            var bundle: Unmanaged<CFString>?
            var bundleSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(id, &bundleAddress, 0, nil, &bundleSize, &bundle) == noErr else { return "" }
            return bundle?.takeRetainedValue() as String? ?? ""
        }
    }

    private func findDevice() -> AudioObjectID? {
        var devices = Self.address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &devices, 0, nil, &size) == noErr, size > 0 else { return nil }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &devices, 0, nil, &size, &ids) == noErr else { return nil }
        return ids.first { id in
            var uidAddress = Self.address(kAudioDevicePropertyDeviceUID)
            var uid: Unmanaged<CFString>?
            var uidSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(id, &uidAddress, 0, nil, &uidSize, &uid) == noErr,
                  let text = uid?.takeRetainedValue() as String? else { return false }
            return text.uppercased() == outputUID
        }
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private static func seconds(_ value: TimeInterval) -> String {
        String(format: "%.1f s", value)
    }
}

/// Sends a command to the Now Playing app through MediaRemote, the private framework behind the
/// system's media keys and Now Playing controls. Loaded at run time; if it is missing, nothing is sent.
enum MediaCommand {
    private typealias Send = @convention(c) (UInt32, CFDictionary?) -> Bool
    private static let commandPlay: UInt32 = 0

    private static let send: Send? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY),
              let symbol = dlsym(handle, "MRMediaRemoteSendCommand") else { return nil }
        return unsafeBitCast(symbol, to: Send.self)
    }()

    static func play() -> Bool {
        send?(commandPlay, nil) ?? false
    }
}
