import Foundation

/// Why a file cannot be shown.
public enum FileProblem: Error, Equatable {
    case gone
    case isFolder
    /// Binary, or no file at all: a pipe, a socket or a device.
    case notText(size: Int)
    /// The system's own words.
    case refused(String)
}

/// A file as the screen shows it.
public struct TextFile: Equatable, Sendable {
    public enum LineEnding: Sendable { case lf, crlf, cr, mixed }
    public enum Encoding: Sendable { case utf8, utf16, latin1 }

    /// All line ends are "\n".
    public let text: String
    public let encoding: Encoding
    /// Nil when the file has a single line.
    public let lineEnding: LineEnding?
    public let modifiedAt: Date
    /// Of the file, in bytes.
    public let size: Int
    /// Whether `text` is all of the file.
    public let isWhole: Bool

    /// The first `limit` bytes of a longer file, cut after the last whole line, else after the last whole character.
    public static func read(_ path: String, limit: Int = 2_000_000) throws(FileProblem) -> TextFile {
        // Before opening: opening a pipe would let go a program that waits to write in it.
        var info = stat()
        guard stat(path, &info) == 0 else { throw problem() }
        try check(info)
        // Another thing may have taken the path: not to wait for it, and to look again.
        let file = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOCTTY)
        guard file >= 0 else { throw problem() }
        defer { close(file) }
        guard fstat(file, &info) == 0 else { throw problem() }
        try check(info)

        var bytes: [UInt8] = []
        var chunk = [UInt8](repeating: 0, count: 1 << 16)
        while bytes.count <= limit {
            let count = Darwin.read(file, &chunk, chunk.count)
            guard count >= 0 else { throw problem() }
            if count == 0 { break }
            bytes += chunk[..<count]
        }
        let size = Int(info.st_size)
        let isWhole = bytes.count <= limit
        let (text, encoding) = try decode(bytes, limit: limit, size: size)
        let (lines, lineEnding) = lines(of: text)
        let modified = info.st_mtimespec
        return TextFile(
            text: lines, encoding: encoding, lineEnding: lineEnding,
            modifiedAt: Date(timeIntervalSince1970: Double(modified.tv_sec) + Double(modified.tv_nsec) / 1e9),
            size: size, isWhole: isWhole)
    }

    /// What `errno` says.
    private static func problem() -> FileProblem {
        errno == ENOENT || errno == ENOTDIR ? .gone : .refused(String(cString: strerror(errno)))
    }

    private static func check(_ info: stat) throws(FileProblem) {
        switch info.st_mode & S_IFMT {
        case S_IFREG: return
        case S_IFDIR: throw .isFolder
        default: throw .notText(size: Int(info.st_size))
        }
    }

    private static func decode(_ bytes: [UInt8], limit: Int, size: Int) throws(FileProblem) -> (String, Encoding) {
        if bytes.starts(with: [0xFF, 0xFE]) || bytes.starts(with: [0xFE, 0xFF]) {
            let high = bytes[0] == 0xFE ? 0 : 1
            let units = stride(from: 2, to: bytes.count - 1, by: 2).map {
                UInt16(bytes[$0 + high]) << 8 | UInt16(bytes[$0 + 1 - high])
            }
            let kept = start(of: units, count: max(0, limit - 2) / 2) { 0xDC00...0xDFFF ~= $0 }
            return (String(decoding: kept, as: UTF16.self), .utf16)
        }
        guard !bytes.contains(0) else { throw .notText(size: size) }
        let mark = bytes.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0
        let kept = start(of: Array(bytes.dropFirst(mark)), count: max(0, limit - mark)) { $0 & 0xC0 == 0x80 }
        if let text = String(validating: kept, as: UTF8.self) { return (text, .utf8) }
        // Windows-1252 has a few bytes without a meaning, where Latin-1 has one for each.
        let latin = String(bytes: kept, encoding: .windowsCP1252) ?? String(bytes: kept, encoding: .isoLatin1)
        return (latin ?? "", .latin1)
    }

    /// The first `count` units at most: cut after the last whole line, else before the character that does not fit.
    private static func start<Unit: FixedWidthInteger>(
        of units: [Unit], count: Int, continues: (Unit) -> Bool
    ) -> ArraySlice<Unit> {
        guard units.count > count else { return units[...] }
        let head = units[..<count]
        // A line feed first: a cut may fall between it and its carriage return.
        if let end = head.lastIndex(of: 10) ?? head.lastIndex(of: 13) { return head[...end] }
        var end = count
        while end > 0, continues(units[end]) { end -= 1 }
        return units[..<end]
    }

    /// The text with "\n" alone at the end of each line, and what it had there.
    private static func lines(of text: String) -> (String, LineEnding?) {
        var endings: Set<LineEnding> = []
        var bytes: [UInt8] = []
        bytes.reserveCapacity(text.utf8.count)
        var previous: UInt8 = 0
        for byte in text.utf8 {
            if previous == 13, byte != 10 { endings.insert(.cr) }
            if byte == 10 { endings.insert(previous == 13 ? .crlf : .lf) }
            // The "\n" of a "\r\n" is already there.
            if byte != 10 || previous != 13 { bytes.append(byte == 13 ? 10 : byte) }
            previous = byte
        }
        if previous == 13 { endings.insert(.cr) }
        return (String(decoding: bytes, as: UTF8.self), endings.count > 1 ? .mixed : endings.first)
    }
}
