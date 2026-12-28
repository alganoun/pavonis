import Foundation

/// What one line of a journal says.
public protocol JournalLine: Sendable {
    init?(line: String)
}

extension JournalEvent: JournalLine {}

/// Reads a journal as it grows, away from the main thread.
public actor JournalReader<Line: JournalLine> {
    private let file: URL
    private var offset: UInt64 = 0

    public init(_ file: URL) { self.file = file }

    /// The events of the lines that were completed since the last read. `isAgain` when the file became shorter and was
    /// read from its start: what was read before no longer holds.
    public func read() -> (events: [Line], isAgain: Bool) {
        guard let handle = try? FileHandle(forReadingFrom: file), let end = try? handle.seekToEnd() else {
            return ([], false)
        }
        defer { try? handle.close() }
        let isAgain = end < offset
        if isAgain { offset = 0 }
        guard end > offset, (try? handle.seek(toOffset: offset)) != nil, let data = try? handle.readToEnd(),
            // A line that is being written waits for its end.
            let last = data.lastIndex(of: UInt8(ascii: "\n"))
        else { return ([], isAgain) }
        let lines = data[...last]
        offset += UInt64(lines.count)
        let events = lines.split(separator: UInt8(ascii: "\n")).compactMap {
            Line(line: String(decoding: $0, as: UTF8.self))
        }
        return (events, isAgain)
    }
}
