import Files
import Foundation
import Git

/// The rows of one text view that shows a diff: the lines of one or of several files.
struct DiffText: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// Above the lines of a file, when the rows are not those of one chosen file.
        case file(ChangedFile)
        case hunk, context, added, removed, note

        var isCode: Bool { self == .context || self == .added || self == .removed }
    }

    struct Row: Equatable, Sendable {
        let kind: Kind
        /// The number of its line in the file before and after.
        var old: Int?
        var new: Int?
    }

    /// One line for each row, each with its "\n". A line of code is without its sign.
    private(set) var string = ""
    private(set) var rows: [Row] = []
    /// Where each row starts in `string`, then where it ends, in UTF-16 units.
    private(set) var starts = [0]
    /// In the order of the text.
    private(set) var tokens: [Token] = []
    /// How many digits the longest number has.
    private(set) var digits = 1

    /// The bytes of patch that are read, for all the files together.
    static let patchLimit = 2_000_000

    init(
        _ files: [ChangedFile], headers: Bool = false, leftOut: Set<String> = [],
        others: String = DiffTexts.chooseInList, limit: Int = DiffText.patchLimit,
        coloredLimit: Int = TextDocument.coloredLimit
    ) {
        var left = limit
        var shown = 0
        var isCut = false
        /// Each hunk, to be colored once it is known that the text is short enough: its file, and the rows of its lines.
        var hunks: [(path: String, lines: [(row: Int, text: String)])] = []
        for file in files {
            guard left > 0 else { break }
            shown += 1
            let patch = file.patch(limit: left)
            left -= min(left, file.patchSize)
            isCut = !patch.isWhole
            if headers { add(.file(file), file.path) }
            if let modes = patch.modes { add(.note, DiffTexts.permissions(old: modes.old, new: modes.new)) }
            if leftOut.contains(file.path) {
                add(.note, DiffTexts.notGivenByGitLab)
            } else if patch.isBinary {
                add(.note, DiffTexts.binaryFile)
            } else if patch.hunks.isEmpty, patch.isWhole {
                if file.status == .renamed { add(.note, DiffTexts.renamedSameContent) }
                if file.status == .added || file.status == .deleted { add(.note, DiffTexts.emptyFile) }
            }
            for hunk in patch.hunks {
                add(.hunk, Self.shownText(hunk.heading))
                var lines: [(row: Int, text: String)] = []
                for line in hunk.lines {
                    guard line.kind != .noNewline else {
                        add(.note, DiffTexts.noNewlineAtEnd)
                        continue
                    }
                    let text = Self.shownText(line.text)
                    lines.append((rows.count, text))
                    let kind: Kind =
                        switch line.kind {
                        case .added: .added
                        case .removed: .removed
                        default: .context
                        }
                    add(kind, text, old: line.old, new: line.new)
                }
                hunks.append((file.path, lines))
            }
        }
        if isCut || shown < files.count {
            let total = files.reduce(0) { $0 + $1.patchSize }
            add(
                .note,
                DiffTexts.startOfDiff(read: min(limit, total).formattedFileSize, of: total.formattedFileSize))
        }
        let more = files.count - shown
        if more > 0 { add(.note, DiffTexts.moreFiles(more, others)) }
        digits = String(rows.reduce(1) { max($0, $1.old ?? 0, $1.new ?? 0) }).count
        if starts[rows.count] <= coloredLimit { color(hunks) }
    }

    private mutating func add(_ kind: Kind, _ text: String, old: Int? = nil, new: Int? = nil) {
        string += text
        string += "\n"
        rows.append(Row(kind: kind, old: old, new: new))
        starts.append(starts[rows.count - 1] + text.utf16.count + 1)
    }

    /// What would end a line of the text view is shown as a picture, of the same length.
    private static func shownText(_ text: String) -> String {
        let breaks: [Unicode.Scalar: Unicode.Scalar] = [
            "\r": "␍", "\u{0B}": "␋", "\u{0C}": "␌", "\u{85}": "␤", "\u{2028}": "␤", "\u{2029}": "␤",
        ]
        guard text.unicodeScalars.contains(where: { breaks[$0] != nil }) else { return text }
        return String(String.UnicodeScalarView(text.unicodeScalars.map { breaks[$0] ?? $0 }))
    }

    /// The new side of each hunk and its old side are colored apart, as a string or a comment of one says nothing of
    /// the other.
    private mutating func color(_ hunks: [(path: String, lines: [(row: Int, text: String)])]) {
        for hunk in hunks {
            guard let language = Language.of(path: hunk.path) else { continue }
            for (other, colored) in [(Kind.removed, [Kind.context, .added]), (.added, [.removed])] {
                let side = hunk.lines.filter { rows[$0.row].kind != other }
                let text = side.map { $0.text + "\n" }.joined()
                var line = 0
                var start = 0
                for token in language.tokens(in: text) {
                    while line < side.count, start + side[line].text.utf16.count + 1 <= token.range.lowerBound {
                        start += side[line].text.utf16.count + 1
                        line += 1
                    }
                    // A token over several lines is cut at each one.
                    var (next, at) = (line, start)
                    while next < side.count, at < token.range.upperBound {
                        let length = side[next].text.utf16.count
                        let (from, to) = (max(token.range.lowerBound - at, 0), min(token.range.upperBound - at, length))
                        if from < to, colored.contains(rows[side[next].row].kind) {
                            let row = starts[side[next].row]
                            tokens.append(Token(range: row + from..<row + to, kind: token.kind))
                        }
                        at += length + 1
                        next += 1
                    }
                }
            }
        }
        tokens.sort { $0.range.lowerBound < $1.range.lowerBound }
    }

    /// The row that holds this place of `string`.
    func row(at place: Int) -> Int {
        var (low, high) = (0, max(rows.count - 1, 0))
        while low < high {
            let middle = (low + high + 1) / 2
            if starts[middle] <= place { low = middle } else { high = middle - 1 }
        }
        return low
    }

    /// What a row says, without its "\n".
    func line(at row: Int) -> String {
        (string as NSString).substring(with: NSRange(location: starts[row], length: starts[row + 1] - starts[row] - 1))
    }

    /// The code that a selection holds, without the headings and the notes.
    func code(in selection: NSRange) -> String {
        guard selection.length > 0, !rows.isEmpty else { return "" }
        let text = string as NSString
        var found = ""
        for row in row(at: selection.location)...row(at: NSMaxRange(selection) - 1) where rows[row].kind.isCode {
            let line = NSRange(location: starts[row], length: starts[row + 1] - starts[row])
            found += text.substring(with: NSIntersectionRange(line, selection))
        }
        return found
    }
}
