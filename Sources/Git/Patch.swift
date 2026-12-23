import Foundation

/// What git's diff says of one file, line by line.
public struct Patch: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        /// `noNewline` says that the line before it ends its file without "\n".
        public enum Kind: Sendable { case context, added, removed, noNewline }

        public let kind: Kind
        /// Without the sign and without "\n".
        public let text: String
        /// Its number in the file before and after, from 1. Nil where it is not.
        public let old: Int?
        public let new: Int?
    }

    public struct Hunk: Equatable, Sendable {
        /// The whole "@@ -1,16 +1,17 @@ context" line.
        public let heading: String
        public let lines: [Line]
    }

    /// As git writes them: "100644", "100755", or "120000" for a link.
    public struct Modes: Equatable, Sendable {
        public let old: String
        public let new: String
    }

    /// A change of type has those of the old file, then those of the new one.
    public let hunks: [Hunk]
    public let isBinary: Bool
    /// Nil when the mode did not change.
    public let modes: Modes?
    /// False when the patch was cut at the limit, after a whole line.
    public let isWhole: Bool

    private typealias Raw = (kind: Line.Kind, bytes: ArraySlice<UInt8>, old: Int?, new: Int?)

    /// Reads the first `limit` bytes of the sections that git wrote for one file.
    init(parsing section: Data, limit: Int) {
        var kept = section
        isWhole = section.count <= limit
        if !isWhole {
            let head = section.prefix(max(0, limit))
            kept = head.prefix(upTo: head.lastIndex(of: 10).map { $0 + 1 } ?? head.startIndex)
        }

        var hunks: [(heading: String, lines: [Raw])] = []
        var isBinary = false
        var (oldMode, newMode): (String?, String?) = (nil, nil)
        // The next number on each side, and how many lines of the hunk are still to come.
        var (old, new, oldLeft, newLeft) = (0, 0, 0, 0)
        var (withReturn, withoutReturn) = (false, false)

        var bytes = Self.utf8(kept)
        // Else an empty line would follow the last one.
        if bytes.last == 10 { bytes.removeLast() }
        for line in bytes.split(separator: 10, omittingEmptySubsequences: false) {
            if line.first == UInt8(ascii: "\\"), !hunks.isEmpty {
                hunks[hunks.count - 1].lines.append((.noNewline, line.dropFirst(2), nil, nil))
            } else if oldLeft > 0 || newLeft > 0 {
                // The counts say that this is a line of content: a removed "-- a/x" looks like a header. An empty
                // line is an empty context line, with `diff.suppressBlankEmpty`.
                let text = line.dropFirst()
                switch line.first {
                case UInt8(ascii: "+"):
                    hunks[hunks.count - 1].lines.append((.added, text, nil, new))
                    (new, newLeft) = (new + 1, newLeft - 1)
                case UInt8(ascii: "-"):
                    hunks[hunks.count - 1].lines.append((.removed, text, old, nil))
                    (old, oldLeft) = (old + 1, oldLeft - 1)
                default:
                    hunks[hunks.count - 1].lines.append((.context, text, old, new))
                    (old, new, oldLeft, newLeft) = (old + 1, new + 1, oldLeft - 1, newLeft - 1)
                    continue
                }
                if text.last == 13 { withReturn = true } else { withoutReturn = true }
            } else if line.starts(with: "@@ ".utf8) {
                let heading = line.last == 13 ? line.dropLast() : line
                let text = String(decoding: heading, as: UTF8.self)
                let ranges = text.split(separator: " ", maxSplits: 3)
                guard ranges.count > 2 else { continue }
                (old, oldLeft) = Self.range(ranges[1])
                (new, newLeft) = Self.range(ranges[2])
                hunks.append((text, []))
            } else {
                let text = String(decoding: line, as: UTF8.self)
                // A change of type says one mode in each of its two sections.
                for prefix in ["old mode ", "deleted file mode "] where text.hasPrefix(prefix) {
                    oldMode = String(text.dropFirst(prefix.count))
                }
                for prefix in ["new mode ", "new file mode "] where text.hasPrefix(prefix) {
                    newMode = String(text.dropFirst(prefix.count))
                }
                if text.hasPrefix("Binary files ") { isBinary = true }
            }
        }

        // The "\r" of a line end says nothing, unless the change is about it.
        let isReturnKept = withReturn && withoutReturn
        self.hunks = hunks.map { hunk in
            let lines = hunk.lines.map { line in
                let text = !isReturnKept && line.bytes.last == 13 ? line.bytes.dropLast() : line.bytes
                return Line(kind: line.kind, text: String(decoding: text, as: UTF8.self), old: line.old, new: line.new)
            }
            return Hunk(heading: hunk.heading, lines: lines)
        }
        self.isBinary = isBinary
        modes = oldMode.flatMap { old in newMode.map { Modes(old: old, new: $0) } }
    }

    /// The bytes as UTF-8. What is not is read as `TextFile` reads a file that is not.
    private static func utf8(_ data: Data) -> [UInt8] {
        let bytes = [UInt8](data)
        guard String(validating: bytes, as: UTF8.self) == nil else { return bytes }
        // Windows-1252 has a few bytes without a meaning, where Latin-1 has one for each.
        let latin = String(bytes: bytes, encoding: .windowsCP1252) ?? String(bytes: bytes, encoding: .isoLatin1)
        return Array((latin ?? "").utf8)
    }

    /// The first line and the count of `-12,7` or `+3`, where the count is 1.
    private static func range(_ text: Substring) -> (Int, Int) {
        let numbers = text.dropFirst().split(separator: ",").map { Int($0) ?? 0 }
        return (numbers.first ?? 0, numbers.count > 1 ? numbers[1] : 1)
    }
}
