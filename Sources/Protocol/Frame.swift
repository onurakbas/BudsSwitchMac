// Frame layout shared by both RFCOMM channels of Galaxy Buds:
//   start | length (2 bytes LE, low 10 bits) | head | payload | CRC16 (LE) | end
// The length counts head + payload + CRC. The CRC is CRC-16 (poly 0x1021, init 0) over head + payload.
// Ported from BudsSwitch (Smep.cs, AGPL-3.0); layout from GalaxyBudsClient.

public enum CRC16 {
    /// CRC-16/XMODEM: polynomial 0x1021, initial value 0, no reflection.
    public static func compute<C: Collection>(_ bytes: C) -> UInt16 where C.Element == UInt8 {
        var crc: UInt16 = 0
        for byte in bytes {
            crc ^= UInt16(byte) << 8
            for _ in 0..<8 {
                crc = (crc & 0x8000) != 0 ? (crc << 1) ^ 0x1021 : crc << 1
            }
        }
        return crc
    }
}

public enum Frame {
    /// Start marker, two length bytes, end marker.
    public static let overhead = 4
    /// Start, 2 length, at least 1 head byte, 2 CRC, end.
    public static let minLength = 7
    static let lengthMask = 0x3FF
    /// In the second length byte: the frame is one piece of a longer message (GalaxyBudsClient: header bit 13).
    public static let fragmentBit: UInt8 = 0x20

    /// Start marker, length, head and payload, CRC16 over those two, end marker.
    public static func build(start: UInt8, end: UInt8, head: [UInt8], payload: [UInt8]) -> [UInt8] {
        let length = head.count + payload.count + 2
        let body = head + payload
        let crc = CRC16.compute(body)
        return [start, UInt8(length & 0xFF), UInt8((length >> 8) & 0xFF)]
            + body
            + [UInt8(crc & 0xFF), UInt8(crc >> 8), end]
    }

    /// Checks the markers and the CRC16 over head and payload.
    public static func isIntact(_ frame: [UInt8], start: UInt8, end: UInt8) -> Bool {
        guard frame.count >= minLength, frame[0] == start, frame[frame.count - 1] == end else { return false }
        let crc = CRC16.compute(frame[3..<(frame.count - 3)])
        return crc == UInt16(frame[frame.count - 3]) | (UInt16(frame[frame.count - 2]) << 8)
    }

    /// Whether the frame's length bytes mark it as one piece of a split message.
    public static func isFragment(_ frame: [UInt8]) -> Bool {
        frame.count > 2 && (frame[2] & fragmentBit) != 0
    }

    /// Removes every complete, intact frame from the front of the receive buffer.
    /// - Parameters:
    ///   - buffer: bytes received so far; an incomplete frame at the end is left in place.
    ///   - discarded: increased by the number of bytes thrown away because they did not start an intact frame.
    /// - Returns: the frames in the order they arrived.
    public static func take(from buffer: inout [UInt8], start: UInt8, end: UInt8, discarded: inout Int) -> [[UInt8]] {
        var frames: [[UInt8]] = []
        while true {
            guard let first = buffer.firstIndex(of: start) else {
                discarded += buffer.count
                buffer.removeAll()
                break
            }
            if first > 0 {
                discarded += first
                buffer.removeFirst(first)
            }
            if buffer.count < overhead { break }

            let total = ((Int(buffer[1]) | (Int(buffer[2]) << 8)) & lengthMask) + overhead
            if total >= minLength && buffer.count < total { break }

            let candidate = Array(buffer.prefix(min(total, buffer.count)))
            if isIntact(candidate, start: start, end: end) {
                frames.append(candidate)
                buffer.removeFirst(total)
            } else {
                // Not a frame start after all; look for the next one.
                discarded += 1
                buffer.removeFirst()
            }
        }
        return frames
    }

    public static func take(from buffer: inout [UInt8], start: UInt8, end: UInt8) -> [[UInt8]] {
        var discarded = 0
        return take(from: &buffer, start: start, end: end, discarded: &discarded)
    }
}

public enum Hex {
    /// "FC 0B 00 …", the form the log uses.
    public static func string<C: Collection>(_ bytes: C) -> String where C.Element == UInt8 {
        bytes.map { byteHex($0) }.joined(separator: " ")
    }

    /// Parses hex with or without spaces; nil on anything that is not hex.
    public static func bytes(_ text: String) -> [UInt8]? {
        let clean = text.filter { !$0.isWhitespace }
        guard clean.count % 2 == 0 else { return nil }
        var out: [UInt8] = []
        out.reserveCapacity(clean.count / 2)
        var index = clean.startIndex
        while index < clean.endIndex {
            let next = clean.index(index, offsetBy: 2)
            guard let byte = UInt8(clean[index..<next], radix: 16) else { return nil }
            out.append(byte)
            index = next
        }
        return out
    }

    static func byteHex(_ byte: UInt8) -> String {
        let digits = Array("0123456789ABCDEF")
        return String([digits[Int(byte >> 4)], digits[Int(byte & 0x0F)]])
    }

    static func word(_ value: Int) -> String {
        byteHex(UInt8((value >> 8) & 0xFF)) + byteHex(UInt8(value & 0xFF))
    }
}
