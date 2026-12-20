import Foundation
import Synchronization

/// One frame of Herdr Core's framed mode: `[channel u32 LE][kind u8][len u32 LE][payload]`.
public struct Frame: Equatable, Sendable {
    public enum Kind: UInt8, Sendable {
        case data = 0, credit, close, resize, focus, facts, automaticInput
    }

    public var channel: UInt32
    /// Raw, so that a kind added by a newer core is skipped instead of breaking the stream.
    public var rawKind: UInt8
    public var payload: Data

    public var kind: Kind? { Kind(rawValue: rawKind) }

    public init(channel: UInt32, kind: Kind, payload: Data = Data()) {
        self.channel = channel
        self.rawKind = kind.rawValue
        self.payload = payload
    }

    init(channel: UInt32, rawKind: UInt8, payload: Data) {
        self.channel = channel
        self.rawKind = rawKind
        self.payload = payload
    }

    public static let headerSize = 9
    public static let maxPayload = 16 * 1024 * 1024

    public static func credit(channel: UInt32, bytes: UInt32) -> Frame {
        Frame(channel: channel, kind: .credit, payload: bytes.littleEndianData)
    }

    public var encoded: Data {
        var out = Data(capacity: Self.headerSize + payload.count)
        out.append(channel.littleEndianData)
        out.append(rawKind)
        out.append(UInt32(payload.count).littleEndianData)
        out.append(payload)
        return out
    }
}

public enum ProtocolError: Error, Equatable {
    case frameTooLarge(Int)
    case badMessage(String)
}

/// Rebuilds frames from bytes that arrive in arbitrary pieces.
public struct FrameDecoder {
    private var buffer: [UInt8] = []
    private var start = 0

    public init() {}

    public mutating func append(_ bytes: some Sequence<UInt8>) {
        buffer.append(contentsOf: bytes)
    }

    public mutating func next() throws -> Frame? {
        guard buffer.count - start >= Frame.headerSize else { return compact() }
        let channel = u32(at: start)
        let kind = buffer[start + 4]
        let length = Int(u32(at: start + 5))
        guard length <= Frame.maxPayload else { throw ProtocolError.frameTooLarge(length) }
        let body = start + Frame.headerSize
        guard buffer.count - body >= length else { return compact() }
        start = body + length
        return Frame(channel: channel, rawKind: kind, payload: Data(buffer[body..<start]))
    }

    /// Drops what was already read once no whole frame is left.
    private mutating func compact() -> Frame? {
        if start > 0 {
            buffer.removeSubrange(0..<start)
            start = 0
        }
        return nil
    }

    private func u32(at i: Int) -> UInt32 {
        UInt32(buffer[i]) | UInt32(buffer[i + 1]) << 8 | UInt32(buffer[i + 2]) << 16 | UInt32(buffer[i + 3]) << 24
    }
}

/// Cuts a byte stream into lines, without their end.
final class LineBuffer: Sendable {
    private let rest = Mutex(Data())

    func append(_ data: Data) -> [Data] {
        rest.withLock { rest in
            rest.append(data)
            var lines: [Data] = []
            while let end = rest.firstIndex(of: 0x0A) {
                lines.append(Data(rest[rest.startIndex..<end]))
                rest = rest[(end + 1)...]
            }
            rest = Data(rest)
            return lines
        }
    }
}

extension FixedWidthInteger {
    var littleEndianData: Data { withUnsafeBytes(of: littleEndian) { Data($0) } }
}

/// The grid of a terminal, in cells.
public struct Grid: Equatable, Sendable {
    public var cols: Int
    public var rows: Int

    public init(cols: Int, rows: Int) {
        self.cols = cols
        self.rows = rows
    }

    /// Payload of a RESIZE frame: `u16 LE cols, u16 LE rows`.
    init?(payload: Data) {
        guard payload.count >= 4 else { return nil }
        let b = [UInt8](payload.prefix(4))
        self.init(cols: Int(b[0]) | Int(b[1]) << 8, rows: Int(b[2]) | Int(b[3]) << 8)
    }

    var payload: Data { UInt16(clamping: cols).littleEndianData + UInt16(clamping: rows).littleEndianData }
}
