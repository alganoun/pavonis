import Files
import Foundation

/// A file that is on screen, with its colors.
struct TextDocument: Equatable, Sendable {
    /// From the root of the tree.
    let path: String
    let file: TextFile
    /// None for a text that is too long to color.
    let tokens: [Token]
    let language: String?

    /// The window waits while the colors are put on: about 0.3 s for this many characters.
    static let coloredLimit = 500_000

    /// What the button of the path copies: all of the file, or nothing when only its start is on screen.
    var copyable: String? { file.isWhole ? file.text : nil }

    init(path: String, file: TextFile) {
        (self.path, self.file) = (path, file)
        let language = Language.of(path: path)
        self.language = language?.name
        tokens = file.text.utf16.count > Self.coloredLimit ? [] : language?.tokens(in: file.text) ?? []
    }

    static func == (one: TextDocument, other: TextDocument) -> Bool {
        one.path == other.path && one.file == other.file
    }
}

/// What the middle of the files page shows.
enum FileContent: Equatable, Sendable {
    /// No file is chosen.
    case none
    /// The first one that was chosen is not read yet.
    case reading(String)
    case text(TextDocument)
    case problem(String, FileProblem)

    var path: String? {
        switch self {
        case .none: nil
        case .reading(let path), .problem(let path, _): path
        case .text(let document): document.path
        }
    }

    var document: TextDocument? {
        if case .text(let document) = self { document } else { nil }
    }
}

/// Where each line of a text starts, in UTF-16 units. A line ends with its "\n".
struct TextLines: Sendable {
    let starts: [Int]
    let length: Int

    init(_ units: [UInt16]) {
        var starts = [0]
        for (index, unit) in units.enumerated() where unit == 10 && index + 1 < units.count {
            starts.append(index + 1)
        }
        (self.starts, length) = (starts, units.count)
    }

    var count: Int { starts.count }

    func start(of line: Int) -> Int { line < starts.count ? starts[line] : length }

    /// The line that holds this place.
    func line(at place: Int) -> Int {
        var (low, high) = (0, starts.count - 1)
        while low < high {
            let middle = (low + high + 1) / 2
            if starts[middle] <= place { low = middle } else { high = middle - 1 }
        }
        return low
    }
}

/// The lines that differ between two texts: those before and after them are the same.
struct TextChange {
    private let old: [UInt16]
    private let new: [UInt16]
    let oldLines: TextLines
    let newLines: TextLines
    /// How many lines are the same at the start and at the end.
    private(set) var lead = 0
    private(set) var trail = 0

    init(from old: String, to new: String) {
        let (old, new) = (Array(old.utf16), Array(new.utf16))
        (self.old, self.new) = (old, new)
        let (oldLines, newLines) = (TextLines(old), TextLines(new))
        (self.oldLines, self.newLines) = (oldLines, newLines)
        let most = min(oldLines.count, newLines.count)
        while lead < most, isSame(lead, lead) { lead += 1 }
        while trail < most - lead, isSame(oldLines.count - 1 - trail, newLines.count - 1 - trail) { trail += 1 }
    }

    /// Whether a line of the old text and one of the new are the same.
    private func isSame(_ one: Int, _ other: Int) -> Bool {
        old[oldLines.start(of: one)..<oldLines.start(of: one + 1)]
            == new[newLines.start(of: other)..<newLines.start(of: other + 1)]
    }

    /// What to replace in the old text.
    var oldRange: NSRange {
        let start = oldLines.start(of: lead)
        return NSRange(location: start, length: oldLines.start(of: oldLines.count - trail) - start)
    }

    /// What replaces it, in the new one.
    var newRange: NSRange {
        let start = newLines.start(of: lead)
        return NSRange(location: start, length: newLines.start(of: newLines.count - trail) - start)
    }

    /// Where a line of the old text is now. Between two edits it is found again by the lines around it. A line that
    /// changed keeps its number.
    func line(_ line: Int) -> Int {
        if line < lead { return line }
        if line >= oldLines.count - trail { return line + newLines.count - oldLines.count }
        var best: (line: Int, score: Int)?
        for found in lead..<max(newLines.count - trail, lead) where isSame(line, found) {
            var score = 0
            for step in [-1, 1] {
                var far = step
                while abs(far) <= 8, (0..<oldLines.count).contains(line + far),
                    (0..<newLines.count).contains(found + far),
                    isSame(line + far, found + far)
                {
                    score += 1
                    far += step
                }
            }
            // Among equals, the closest.
            if let best, (best.score, -abs(best.line - line)) >= (score, -abs(found - line)) { continue }
            best = (found, score)
        }
        return best?.line ?? min(line, newLines.count - 1)
    }

    /// Where a selection is now. Nil when its text changed.
    func selection(_ range: NSRange) -> NSRange? {
        func moved(_ place: Int) -> Int {
            let at = oldLines.line(at: place)
            return newLines.start(of: line(at)) + place - oldLines.start(of: at)
        }
        guard range.length > 0, NSMaxRange(range) <= old.count else { return nil }
        let start = moved(range.location)
        let end = moved(NSMaxRange(range) - 1) + 1
        guard start >= 0, end <= new.count, end - start == range.length,
            old[range.location..<NSMaxRange(range)] == new[start..<end]
        else { return nil }
        return NSRange(location: start, length: end - start)
    }

    /// The part of the new text whose colors may differ, with the tokens that are in it: a mark that is added can change
    /// the colors far below it.
    func colors(from before: [Token], to after: [Token]) -> (range: NSRange, tokens: ArraySlice<Token>) {
        let changed = (old: oldRange, new: newRange)
        let shift = new.count - old.count
        let most = min(before.count, after.count)
        var first = 0
        while first < most, before[first] == after[first], after[first].range.upperBound <= changed.new.location {
            first += 1
        }
        var last = 0
        while last < most - first {
            let (one, other) = (before[before.count - 1 - last], after[after.count - 1 - last])
            guard one.kind == other.kind, one.range.lowerBound >= NSMaxRange(changed.old),
                one.range.lowerBound + shift == other.range.lowerBound,
                one.range.upperBound + shift == other.range.upperBound
            else { break }
            last += 1
        }
        let start = first > 0 ? after[first - 1].range.upperBound : 0
        let end = last > 0 ? after[after.count - last].range.lowerBound : new.count
        return (NSRange(location: start, length: end - start), after[first..<after.count - last])
    }
}
