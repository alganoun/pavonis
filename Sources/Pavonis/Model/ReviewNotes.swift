import Foundation
import Git
import HerdrCore
import Observation

/// What the user wrote about one line of a diff, to give to an agent.
struct ReviewNote: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let path: String
    let line: ReviewGuide.Line
    /// The fingerprint of the file that it was written on.
    let version: String
    /// What the line said then.
    let code: String
    var text: String

    var isEmpty: Bool { text.allSatisfy(\.isWhitespace) }

    /// Its line in another version of the file only when nothing else can be meant: the same number with the same code,
    /// else the only line that has this code. Nil otherwise.
    func row(in diff: DiffText, _ rows: Range<Int>, of file: ChangedFile) -> Int? {
        let sameNumber = rows.first { diff.rows[$0].line == line }
        if version == file.fingerprint { return sameNumber }
        func hasSameCode(_ row: Int) -> Bool {
            diff.rows[row].line?.isRemoved == line.isRemoved && diff.line(at: row) == code
        }
        if let sameNumber, hasSameCode(sameNumber) { return sameNumber }
        let found = rows.lazy.filter(hasSameCode).prefix(2)
        return found.count == 1 ? found.first : nil
    }

    /// The one message that gives these notes to an agent.
    static func message(_ notes: [ReviewNote], on files: [ChangedFile]) -> String {
        let files = Dictionary(files.map { ($0.path, $0) }) { first, _ in first }
        var diffs: [String: DiffText] = [:]
        /// Where a note is now. Nil when that is not sure.
        func line(of note: ReviewNote) -> ReviewGuide.Line? {
            guard let file = files[note.path] else { return nil }
            if file.fingerprint == note.version { return note.line }
            let diff = diffs[note.path] ?? DiffText([file], coloredLimit: 0)
            diffs[note.path] = diff
            return note.row(in: diff, diff.rows.indices, of: file).flatMap { diff.rows[$0].line }
        }
        let start =
            notes.count == 1
            ? "Voici une note de relecture sur les modifications de ce dossier. Traite-la."
            : "Voici \(notes.count) notes de relecture sur les modifications de ce dossier. Traite-les toutes."
        let parts = notes.enumerated().map { index, note in
            let now = line(of: note)
            let line = (note.line.isRemoved ? "ligne supprimée " : "ligne ") + "\((now ?? note.line).number)"
            let changed = now == nil ? " quand j’ai écrit cette note (le fichier a changé depuis)" : ""
            let code = note.code.trimmingCharacters(in: .whitespaces)
            return [
                "\(index + 1). \(note.path), \(line)\(changed)",
                code.isEmpty ? nil : "> " + (code.count > longestCode ? code.prefix(longestCode) + "…" : code),
                note.text.trimmingCharacters(in: .whitespacesAndNewlines),
            ]
            .compactMap(\.self).joined(separator: "\n")
        }
        return plain(([start] + parts).joined(separator: "\n\n"))
    }

    private static let longestCode = 200

    /// Without control characters: one in the code could end the paste, and what follows would be typed as keys.
    private static func plain(_ text: String) -> String {
        let text = text.replacingOccurrences(of: "\r\n", with: "\n")
        return String(
            String.UnicodeScalarView(
                text.unicodeScalars.filter {
                    $0 == "\n" || $0 == "\t" || $0.properties.generalCategory != .control
                }))
    }
}

/// The notes on the changes of each worktree. It is their only owner, as `ReadingMarks` is of what was read.
@MainActor
@Observable
final class ReviewNotes {
    private struct Saved: Codable {
        /// The worktree, which the name of the file does not tell.
        var folder: String
        var notes: [ReviewNote]
    }

    /// By the real path of a worktree, in the order they were written.
    private var notes: [String: [ReviewNote]] = [:]
    /// Those being sent: two sessions of a folder share its notes, and must not both send them.
    var outgoing: Set<UUID> = []
    @ObservationIgnored private let store: FolderStore<Saved>

    init(folder: URL? = nil) {
        store = FolderStore(folder: folder)
    }

    static func folder(
        for endpoint: Endpoint, _ environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        FolderStore<Saved>.folder("Notes", for: endpoint, environment)
    }

    /// Reads what was kept of a worktree, once.
    func load(_ root: String) {
        guard notes[root] == nil else { return }
        notes[root] = store.read(root).flatMap { $0.folder == root ? $0.notes : nil } ?? []
    }

    func notes(in root: String) -> [ReviewNote] { notes[root] ?? [] }

    /// Adds a note or replaces it. An empty one is removed.
    func keep(_ note: ReviewNote, in root: String) {
        edit(root) { notes in
            let index = notes.firstIndex { $0.id == note.id }
            switch (index, note.isEmpty) {
            case (let index?, true): notes.remove(at: index)
            case (let index?, false): notes[index] = note
            case (nil, true): break
            case (nil, false): notes.append(note)
            }
        }
    }

    /// Only as they are given: one that was changed since stays.
    func remove(_ gone: [ReviewNote], in root: String) {
        edit(root) { $0.removeAll(where: gone.contains) }
    }

    private func edit(_ root: String, _ change: (inout [ReviewNote]) -> Void) {
        load(root)
        var new = notes[root] ?? []
        change(&new)
        guard new != notes[root] else { return }
        notes[root] = new
        store.write(Saved(folder: root, notes: new), of: root)
    }
}
