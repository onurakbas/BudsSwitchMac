import Foundation
import IOBluetooth
import BudsProtocol

/// One RFCOMM channel to the earbuds, found by its service UUID.
///
/// Steps: fresh SDP query (without a UUID filter, which silently fails since Ventura according to
/// GalaxyBudsClient), service record for the UUID, its RFCOMM channel id, asynchronous open.
/// Everything runs on the main run loop; IOBluetooth calls the delegate methods there.
final class RFCOMMLink: NSObject {
    let kind: ChannelKind
    private let device: IOBluetoothDevice
    private let uuid: String

    var onOpen: (() -> Void)?
    /// Raw bytes as they arrive; a frame can come in several pieces.
    var onData: (([UInt8]) -> Void)?
    /// Called once when the channel closes or could not be opened; `wasOpen` tells which.
    var onClose: ((_ reason: String, _ wasOpen: Bool) -> Void)?

    private var channel: IOBluetoothRFCOMMChannel?
    private var isOpen = false
    private var finished = false
    private var sdpStarted = false
    private var timeout: DispatchWorkItem?

    private static let sdpTimeout: TimeInterval = 6
    private static let openTimeout: TimeInterval = 10

    init(kind: ChannelKind, device: IOBluetoothDevice, uuid: String) {
        self.kind = kind
        self.device = device
        self.uuid = uuid
    }

    func open() {
        sdpStarted = true
        let status = device.performSDPQuery(self, uuids: [])
        if status != kIOReturnSuccess {
            AppLog.shared.write("\(kind.rawValue): SDP query did not start (\(Self.hex(status))); using cached records")
            resolveAndOpen()
            return
        }
        arm(Self.sdpTimeout) { [weak self] in
            guard let self, self.sdpStarted else { return }
            AppLog.shared.write("\(self.kind.rawValue): SDP query timed out; using cached records")
            self.resolveAndOpen()
        }
    }

    // IOBluetoothDeviceAsyncCallbacks (informal).
    @objc func sdpQueryComplete(_ device: IOBluetoothDevice!, status: IOReturn) {
        guard sdpStarted, !finished else { return }
        if status != kIOReturnSuccess {
            AppLog.shared.write("\(kind.rawValue): SDP query failed (\(Self.hex(status))); using cached records")
        }
        resolveAndOpen()
    }

    @objc func remoteNameRequestComplete(_ device: IOBluetoothDevice!, status: IOReturn) {}
    @objc func connectionComplete(_ device: IOBluetoothDevice!, status: IOReturn) {}

    private func resolveAndOpen() {
        guard sdpStarted, !finished else { return }
        sdpStarted = false
        timeout?.cancel()

        guard let sdpUUID = Self.sdpUUID(uuid),
              let record = device.getServiceRecord(for: sdpUUID) else {
            let names = ((device.services as? [IOBluetoothSDPServiceRecord]) ?? []).compactMap { $0.getServiceName() }
            AppLog.shared.debug("\(kind.rawValue): services in SDP: \(names.joined(separator: ", "))")
            finish("service \(uuid) not in the earbuds' SDP records", wasOpen: false)
            return
        }
        var channelID: BluetoothRFCOMMChannelID = 0
        guard record.getRFCOMMChannelID(&channelID) == kIOReturnSuccess else {
            finish("service record has no RFCOMM channel", wasOpen: false)
            return
        }
        AppLog.shared.write("\(kind.rawValue): service '\(record.getServiceName() ?? "?")' on RFCOMM channel \(channelID)")

        var opened: IOBluetoothRFCOMMChannel?
        let status = device.openRFCOMMChannelAsync(&opened, withChannelID: channelID, delegate: self)
        channel = opened
        if status != kIOReturnSuccess && opened == nil {
            finish("RFCOMM open failed (\(Self.hex(status)))", wasOpen: false)
            return
        }
        arm(Self.openTimeout) { [weak self] in
            guard let self, !self.isOpen else { return }
            self.finish("RFCOMM open timed out", wasOpen: false)
        }
    }

    /// Writes a frame in pieces no longer than the channel's MTU.
    @discardableResult
    func write(_ bytes: [UInt8]) -> Bool {
        guard isOpen, let channel else { return false }
        let mtu = max(1, Int(channel.getMTU()))
        var offset = 0
        while offset < bytes.count {
            var piece = Array(bytes[offset..<min(bytes.count, offset + mtu)])
            let status = piece.withUnsafeMutableBytes { raw in
                channel.writeSync(raw.baseAddress, length: UInt16(raw.count))
            }
            if status != kIOReturnSuccess {
                AppLog.shared.write("\(kind.rawValue): write failed (\(Self.hex(status)))")
                return false
            }
            offset += piece.count
        }
        return true
    }

    func close(_ reason: String = "closed by this app") {
        finish(reason, wasOpen: isOpen)
    }

    private func finish(_ reason: String, wasOpen: Bool) {
        guard !finished else { return }
        finished = true
        sdpStarted = false
        timeout?.cancel()
        if let channel {
            channel.setDelegate(nil)
            channel.close()
        }
        channel = nil
        isOpen = false
        onClose?(reason, wasOpen)
    }

    private func arm(_ seconds: TimeInterval, _ block: @escaping () -> Void) {
        timeout?.cancel()
        let item = DispatchWorkItem(block: block)
        timeout = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    static func sdpUUID(_ text: String) -> IOBluetoothSDPUUID? {
        guard let bytes = Hex.bytes(text.replacingOccurrences(of: "-", with: "")), bytes.count == 16 else { return nil }
        return bytes.withUnsafeBytes { IOBluetoothSDPUUID(bytes: $0.baseAddress, length: 16) }
    }

    static func hex(_ status: IOReturn) -> String {
        String(format: "0x%08X", UInt32(bitPattern: status))
    }
}

extension RFCOMMLink: IOBluetoothRFCOMMChannelDelegate {
    func rfcommChannelOpenComplete(_ rfcommChannel: IOBluetoothRFCOMMChannel!, status error: IOReturn) {
        guard !finished else { return }
        // GalaxyBudsClient saw the open report an error on macOS while the channel was in fact open.
        if error == kIOReturnSuccess || rfcommChannel?.isOpen() == true {
            if error != kIOReturnSuccess {
                AppLog.shared.write("\(kind.rawValue): open reported \(Self.hex(error)) but the channel is open")
            }
            channel = rfcommChannel
            isOpen = true
            timeout?.cancel()
            AppLog.shared.write("\(kind.rawValue): channel open, MTU \(rfcommChannel.getMTU())")
            onOpen?()
        } else {
            finish("RFCOMM open failed (\(Self.hex(error)))", wasOpen: false)
        }
    }

    func rfcommChannelData(_ rfcommChannel: IOBluetoothRFCOMMChannel!, data dataPointer: UnsafeMutableRawPointer!, length dataLength: Int) {
        guard !finished, let dataPointer, dataLength > 0 else { return }
        let bytes = Array(UnsafeRawBufferPointer(start: dataPointer, count: dataLength))
        onData?(bytes)
    }

    func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
        finish("channel closed by the earbuds", wasOpen: isOpen)
    }
}
