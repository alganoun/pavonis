import Files
import Foundation
import Git
import GitLab
import HerdrCore
import Observation

/// What the page of the changes shows for one session, and what the user had chosen there. It reads and watches only
/// while `follow` runs.
@MainActor
@Observable
final class BranchReview {
    enum Shown: Hashable, Sendable {
        case file(String), all
        case commit(String)
        /// All the files of a merge request, as GitLab gives them.
        case request(Int)

        /// Names it for the place of the reader.
        var key: String {
            switch self {
            case .file(let path): "file \(path)"
            case .all: "all"
            case .commit(let hash): "commit \(hash)"
            case .request(let iid): "request \(iid)"
            }
        }
    }

    /// In the order of the page.
    enum Tab: CaseIterable { case guide, files, commits }

    enum Problem: Equatable, Sendable { case notARepository, noGit, refused(String) }

    /// A diff that is on screen, with what it is the diff of, which can be behind the choice.
    struct Diff: Equatable, Sendable {
        let shown: Shown
        let text: DiffText
        /// For the diff of a single file, the version that is on screen: the one that gets marked, never a newer one
        /// that the user has not seen.
        let file: ChangedFile?

        /// The rows of each file. None for a commit or a merge request, which are not the folder as it is.
        let parts: [Part]

        struct Part: Equatable, Sendable {
            let file: ChangedFile
            let rows: Range<Int>
        }

        init(shown: Shown, text: DiffText, file: ChangedFile? = nil) {
            (self.shown, self.text, self.file) = (shown, text, file)
            switch shown {
            case .commit, .request: parts = []
            case .file: parts = file.map { [Part(file: $0, rows: text.rows.indices)] } ?? []
            case .all:
                let starts = text.rows.indices.compactMap { row in
                    if case .file(let file) = text.rows[row].kind { (file: file, row: row) } else { nil }
                }
                let ends = starts.dropFirst().map(\.row) + [text.rows.count]
                parts = zip(starts, ends).map { Part(file: $0.file, rows: $0.row..<$1) }
            }
        }
    }

    /// What became of the last notes that were given to the agent.
    enum Sending: Equatable {
        case none, running(Int), sent(Int), failed(CoreError)
    }

    /// How far the review of the files is.
    struct Progress: Equatable {
        let read: Int
        let again: Int
        let total: Int
    }

    /// A line of the diff to bring in sight.
    struct Jump: Equatable {
        let line: ReviewGuide.Line
        /// A new number asks again for the same line.
        let count: Int
    }

    private(set) var changes: BranchChanges?
    private(set) var problem: Problem?
    private(set) var shown: Shown? {
        didSet { if shown != oldValue { opened = nil } }
    }
    private(set) var diff: Diff?
    private(set) var tab = Tab.files
    var isListHidden = false
    /// Counts the times the list takes the keys.
    private(set) var listFocus = 0
    private(set) var jump: Jump?
    /// The note that was opened. Once it has a text, `ReviewNotes` has the true one.
    private var opened: ReviewNote?
    /// Counts the times a note was opened, to bring its line in sight again.
    private(set) var openings = 0
    var isNotesListOpen = false
    private(set) var sending = Sending.none

    var text: DiffText? { diff?.text }

    @ObservationIgnored var place: TextPlace?
    /// How many times git was asked for the changes.
    @ObservationIgnored private(set) var reads = 0

    private let marks: ReadingMarks
    private let guides: ReviewGuides
    private let kept: ReviewNotes
    @ObservationIgnored private var root: String?
    @ObservationIgnored private var environment: @Sendable () async -> [String: String] = { [:] }
    /// The file to go back to when all of them are no longer shown.
    @ObservationIgnored private var lastFile: String?
    /// What each commit changes, once it has been chosen: a commit never changes.
    @ObservationIgnored private var commits: [String: [ChangedFile]] = [:]
    /// Each text that is made has a number, and an older one never replaces a newer one.
    @ObservationIgnored private var builds = 0
    @ObservationIgnored private var built = 0

    init(
        marks: ReadingMarks = ReadingMarks(), guides: ReviewGuides = ReviewGuides(), notes: ReviewNotes = ReviewNotes()
    ) {
        (self.marks, self.guides, kept) = (marks, guides, notes)
    }

    /// Reads the changes of the folder, then again after each change on disk that counts, until cancelled.
    func follow(folder: String, environment: @escaping @Sendable () async -> [String: String]) async {
        self.environment = environment
        let place = await ReviewDisk.place(of: folder)
        guard !Task.isCancelled else { return }
        if place.root != root { reset(to: place.root) }
        var watched = [place.root]
        if let git = place.gitDirectory, !git.hasPrefix(place.root + "/") { watched.append(git) }
        // Before the first read, so that nothing is lost in between.
        let events = FolderEvents.changes(under: watched)
        let (wake, ask) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        ask.yield()
        async let reading: Void = readAfterEach(wake, place.root)
        for await paths in events {
            let new = FileChanges(
                paths, root: place.root, gitDirectory: place.gitDirectory, statuses: changes?.statuses, open: [],
                file: nil)
            if new.git { ask.yield() }
        }
        ask.finish()
        await reading
    }

    private func reset(to root: String) {
        self.root = root
        marks.load(root)
        guides.load(root)
        kept.load(root)
        (changes, problem, shown, diff, place, lastFile) = (nil, nil, nil, nil, nil, nil)
        (tab, commits, isNotesListOpen, sending) = (.files, [:], false, .none)
        built = builds
    }

    /// One read after the changes that came during the one before, then a wait as long as it took: an agent that
    /// writes without a pause must not keep git busy all the time.
    private func readAfterEach(_ wake: AsyncStream<Void>, _ folder: String) async {
        var isFirst = true
        for await _ in wake {
            guard !Task.isCancelled else { return }
            let start = SuspendingClock.now
            await read(folder, isFirst: isFirst)
            isFirst = false
            let took = SuspendingClock.now - start
            try? await Task.sleep(for: min(took, .seconds(5)), clock: .suspending)
        }
    }

    private func read(_ folder: String, isFirst: Bool) async {
        reads += 1
        let found = await ReviewDisk.read(folder, environment: await environment(), shown: changes)
        guard folder == root, !Task.isCancelled else { return }
        switch found {
        case .failure(let failure):
            if problem != failure.problem { problem = failure.problem }
        case .success(let new):
            if problem != nil { problem = nil }
            // Nil when nothing changed. The first read of a visit still looks at the choice, which can be new, and so
            // does a read after which the text on screen is not the one of the choice.
            guard new != nil || isFirst || diff?.shown != shown else { return }
            let old = changes
            if let new { changes = new }
            settle(after: old)
            await build()
        }
    }

    /// Keeps the choice among the changes. The first time, the first file that is left to read. When what was chosen is
    /// gone, the one that is now at its place in the list, else nothing.
    private func settle(after old: BranchChanges?) {
        guard let changes else { return }
        let files = changes.files.map(\.path)
        func now(at place: Int?, in list: [String]) -> String? {
            guard let place else { return list.first }
            return list.indices.contains(place) ? list[place] : nil
        }
        switch shown {
        case .file(let path) where !files.contains(path):
            shown = now(at: old?.files.firstIndex { $0.path == path }, in: files).map(Shown.file)
        case .commit(let hash) where !changes.commits.contains(where: { $0.id == hash }):
            shown = now(at: old?.commits.firstIndex { $0.id == hash }, in: changes.commits.map(\.id)).map(Shown.commit)
        case nil where old?.files.isEmpty ?? true:
            let left = changes.files.first { reading(of: $0) != .read }
            let first = left ?? changes.files.first
            shown = first.map { .file($0.path) }
            // Before the list only when there is something to read there.
            if let first, let root, guides.guide(of: first, in: root) != nil { tab = .guide }
        default: break
        }
        if case .file(let path) = shown { lastFile = path }
    }

    // MARK: The choice

    func choose(_ new: Shown) {
        if case .file(let path) = new {
            lastFile = path
            if tab == .commits { tab = .files }
        }
        guard new != shown else { return }
        shown = new
        // What git said against a commit does not hold for another choice.
        if changes != nil, problem != nil { problem = nil }
        Task { await build() }
    }

    /// A click in the list, which takes the keys.
    func click(_ new: Shown) {
        listFocus += 1
        choose(new)
    }

    func open(_ new: Tab) {
        listFocus += 1
        turn(to: new)
    }

    /// A guide is about one file, so its tab goes back to one.
    private func turn(to new: Tab) {
        if new == .guide, position == nil, let path = fileToReturnTo { choose(.file(path)) }
        tab = new
    }

    /// All of the files, or the one from before.
    func toggleAll() {
        guard shown == .all else { return choose(.all) }
        if let path = fileToReturnTo { choose(.file(path)) }
    }

    /// The last file that was shown, else the first.
    private var fileToReturnTo: String? {
        let files = changes?.files.map(\.path) ?? []
        return lastFile.flatMap { files.contains($0) ? $0 : nil } ?? files.first
    }

    /// `page` is how many rows are in sight. Esc is not one of the list's.
    func press(_ key: TreeKey, page: Int) {
        let list: [Shown] =
            switch tab {
            case .guide, .files: (changes?.files ?? []).map { .file($0.path) }
            case .commits: (changes?.commits ?? []).map { .commit($0.id) }
            }
        let index = shown.flatMap(list.firstIndex)
        func go(_ to: Int) {
            if !list.isEmpty { choose(list[min(max(to, 0), list.count - 1)]) }
        }
        switch key {
        case .left: turn(by: -1)
        case .right: turn(by: 1)
        case .up: go(index.map { $0 - 1 } ?? 0)
        case .down: go(index.map { $0 + 1 } ?? 0)
        case .pageUp: go((index ?? 0) - max(page - 1, 1))
        case .pageDown: go((index ?? 0) + max(page - 1, 1))
        case .home: go(0)
        case .end: go(list.count - 1)
        case .enter, .escape: break
        }
    }

    private func turn(by step: Int) {
        let tabs = Tab.allCases
        guard let index = tabs.firstIndex(of: tab), tabs.indices.contains(index + step) else { return }
        turn(to: tabs[index + step])
    }

    // MARK: The guide

    /// The chosen file in the version that is on screen. Nil until its diff is there.
    var fileOnScreen: ChangedFile? { diff.flatMap { $0.shown == shown ? $0.file : nil } }

    /// The guide of the version on screen, never of another one.
    var guide: ReviewGuide? {
        guard let root, let file = diff?.file else { return nil }
        return guides.guide(of: file, in: root)
    }

    var hasGuideOfOtherVersion: Bool {
        guard let root, let file = fileOnScreen else { return false }
        return guides.hasOther(than: file, in: root)
    }

    var guideWriter: AgentProgram? {
        guard let root, let file = fileOnScreen else { return nil }
        return guides.writer(of: file, in: root)
    }

    var guideProblem: GuideProblem? {
        guard let root, let file = fileOnScreen else { return nil }
        return guides.problem(of: file, in: root)
    }

    /// What a guide of the version on screen is written from. Nil while the list is of another version.
    func guideRequest(for ticket: Issue?) -> GuideRequest? {
        guard let file = fileOnScreen, let changes, changes.files.contains(file) else { return nil }
        return GuideRequest(
            file: file, files: changes.files, commits: changes.commits.map(\.subject),
            ticket: ticket.map { .init(iid: $0.iid, title: $0.title, description: $0.description ?? "") })
    }

    /// Starts an agent, which uses the quota of the user: only when they ask.
    func writeGuide(with agent: AgentProgram, for ticket: Issue?) {
        guard let root, let request = guideRequest(for: ticket) else { return }
        guides.write(request, with: agent, in: root, environment: environment)
    }

    func go(to line: ReviewGuide.Line) { jump = Jump(line: line, count: (jump?.count ?? 0) + 1) }

    // MARK: The notes

    /// All those of the folder, in the order of the files, then of their lines.
    var notes: [ReviewNote] {
        let order = Dictionary((changes?.files ?? []).enumerated().map { ($1.path, $0) }) { first, _ in first }
        // A removed line before the one that takes its number.
        func place(_ note: ReviewNote) -> (Int, String, Int, Int) {
            (order[note.path] ?? .max, note.path, note.line.number, note.line.isRemoved ? 0 : 1)
        }
        return (root.map(kept.notes) ?? []).sorted { place($0) < place($1) }
    }

    /// Those whose file is in the changes, as the others can be about another branch, and that no session is sending.
    var notesToSend: [ReviewNote] {
        let paths = Set((changes?.files ?? []).map(\.path))
        return notes.filter { paths.contains($0.path) && !kept.outgoing.contains($0.id) }
    }

    /// The note that is open to be written, which is kept as it is typed. Nil once it was sent or removed, also by
    /// another session of the folder.
    var writing: ReviewNote? {
        guard let opened, let root, !opened.isEmpty else { return opened }
        return kept.notes(in: root).first { $0.id == opened.id }
    }

    /// The file of a note as it is now. Nil when the folder no longer changes it.
    func file(of note: ReviewNote) -> ChangedFile? { changes?.files.first { $0.path == note.path } }

    /// The notes on the diff that is on screen, by their row.
    var noteRows: [Int: ReviewNote] {
        guard let diff else { return [:] }
        let notes = Dictionary(grouping: notes, by: \.path)
        guard !notes.isEmpty else { return [:] }
        var found: [Int: ReviewNote] = [:]
        for part in diff.parts {
            for note in notes[part.file.path] ?? [] {
                if let row = note.row(in: diff.text, part.rows, of: part.file), found[row] == nil { found[row] = note }
            }
        }
        return found
    }

    /// The row of the open note. `isThere` is false while its file is not on screen.
    var writingPlace: (isThere: Bool, row: Int?) {
        guard let writing, let diff, diff.shown == shown,
            let part = diff.parts.first(where: { $0.file.path == writing.path })
        else { return (false, nil) }
        return (true, writing.row(in: diff.text, part.rows, of: part.file))
    }

    /// Opens the note of a row of the diff on screen, or a new one. Nothing for a row without code.
    func openNote(at row: Int) {
        guard let diff, diff.shown == shown, diff.text.rows.indices.contains(row),
            let line = diff.text.rows[row].line, let file = diff.parts.first(where: { $0.rows.contains(row) })?.file
        else { return }
        (isNotesListOpen, openings) = (false, openings + 1)
        opened =
            noteRows[row]
            ?? ReviewNote(
                id: UUID(), path: file.path, line: line, version: file.fingerprint, code: diff.text.line(at: row),
                text: "")
    }

    /// Opens a note of the list, on its file.
    func open(_ note: ReviewNote) {
        guard file(of: note) != nil else { return }
        choose(.file(note.path))
        (opened, isNotesListOpen, openings) = (note, false, openings + 1)
    }

    func type(_ text: String) {
        guard let root, var note = writing else { return }
        note.text = text
        opened = note
        kept.keep(note, in: root)
        if case .running = sending {} else { sending = .none }
    }

    func closeNote() { opened = nil }

    func remove(_ note: ReviewNote) {
        if let root { kept.remove([note], in: root) }
    }

    /// Gives the notes to `send` as one message, once. They are kept until it says that they arrived.
    func sendNotes(_ send: (String) async throws -> Void) async {
        let sent = notesToSend
        if case .running = sending { return }
        guard let root, let files = changes?.files, !sent.isEmpty else { return }
        (opened, isNotesListOpen, sending) = (nil, false, .running(sent.count))
        let ids = Set(sent.map(\.id))
        kept.outgoing.formUnion(ids)
        defer { kept.outgoing.subtract(ids) }
        let result: Sending
        do {
            try await send(ReviewNote.message(sent, on: files))
            kept.remove(sent, in: root)
            result = .sent(sent.count)
        } catch {
            result = .failed(error as? CoreError ?? .unsupported(error.localizedDescription))
        }
        // Not said of another folder, where the session can be by now.
        if self.root == root { sending = result }
    }

    // MARK: The review

    func reading(of file: ChangedFile) -> ReadingMarks.Reading {
        root.map { marks.reading(of: file, in: $0) } ?? .toRead
    }

    /// Of each file, in the order of the list.
    var readings: [ReadingMarks.Reading] { (changes?.files ?? []).map(reading) }

    var progress: Progress {
        let readings = readings
        return Progress(
            read: readings.count { $0 == .read }, again: readings.count { $0 == .toReadAgain }, total: readings.count)
    }

    /// Where the chosen file is in the list. Nil when all the files or a commit is chosen.
    var position: Int? {
        guard case .file(let path) = shown else { return nil }
        return changes?.files.firstIndex { $0.path == path }
    }

    /// The file before or after the chosen one. Without one, back to the last one that was.
    func step(_ by: Int) {
        let files = changes?.files ?? []
        if let position {
            if files.indices.contains(position + by) { choose(.file(files[position + by].path)) }
        } else if let path = fileToReturnTo {
            choose(.file(path))
        }
    }

    /// Marks the version on screen, then goes to the next file that is not read, going round from the top.
    func readAndGoOn() {
        // Nothing when what is on screen is not, or not yet, the chosen file.
        guard problem == nil, let root, let diff, diff.shown == shown, let file = diff.file, let position,
            let files = changes?.files
        else { return }
        marks.mark(file.path, file.fingerprint, in: root)
        let after = files[(position + 1)...] + files[..<position]
        if let next = after.first(where: { reading(of: $0) != .read }) { choose(.file(next.path)) }
    }

    func unmark(_ path: String) {
        if let root { marks.unmark(path, in: root) }
    }

    // MARK: The text

    /// Makes the text of what is chosen. The one before stays on screen until this one is ready.
    private func build() async {
        builds += 1
        let number = builds
        guard let shown, let changes else {
            (diff, built) = (nil, number)
            return
        }
        let files: [ChangedFile]
        switch shown {
        case .file(let path):
            // Not among them until the next read, when it was asked for from outside.
            guard let file = changes.files.first(where: { $0.path == path }) else { return }
            files = [file]
        case .all:
            files = changes.files
        case .commit(let hash):
            if let kept = commits[hash] {
                files = kept
            } else {
                let found = await ReviewDisk.files(of: hash, in: changes.statuses.top, environment: await environment())
                switch found {
                case .success(let new): (commits[hash], files) = (new, new)
                case .failure(let failure):
                    if shown == self.shown { problem = failure.problem }
                    return
                }
            }
        // GitLab gives it, not the folder.
        case .request: return
        }
        // A file that is chosen says its own name above the text.
        let headers = if case .file = shown { false } else { true }
        let new = await ReviewDisk.diff(of: files, shown, headers: headers, onScreen: diff)
        // A late answer never replaces a later choice, nor a newer text.
        guard number > built, shown == self.shown else { return }
        built = number
        if let new { diff = new }
    }
}

/// What the review reads and makes, away from the main thread.
private enum ReviewDisk {
    struct Failure: Error { let problem: BranchReview.Problem }

    @concurrent static func place(of folder: String) async -> (root: String, gitDirectory: String?) {
        let folder = FolderEvents.realPath(folder)
        guard FileManager.default.fileExists(atPath: folder), let found = GitBranch.worktree(holding: folder) else {
            return (folder, nil)
        }
        return (FolderEvents.realPath(found.top), FolderEvents.realPath(found.gitDirectory))
    }

    /// Nil when nothing changed since `shown`.
    @concurrent static func read(
        _ folder: String, environment: [String: String], shown: BranchChanges?
    ) async -> Result<BranchChanges?, Failure> {
        do {
            if let found = try await BranchChanges.read(in: folder, environment: environment) {
                return .success(found == shown ? nil : found)
            }
            // Git said nothing: without a repository, without git, or because it will not read this one.
            if GitBranch.worktree(holding: folder) != nil {
                _ = try await Repository(containing: folder, environment: environment)
            }
            return .failure(Failure(problem: .notARepository))
        } catch {
            return .failure(Failure(problem: problem(error)))
        }
    }

    @concurrent static func files(
        of commit: String, in top: String, environment: [String: String]
    ) async -> Result<[ChangedFile], Failure> {
        do {
            return .success(try await BranchChanges.files(of: commit, in: top, environment: environment))
        } catch {
            return .failure(Failure(problem: problem(error)))
        }
    }

    /// Nil when it is the one that is on screen.
    @concurrent static func diff(
        of files: [ChangedFile], _ shown: BranchReview.Shown, headers: Bool, onScreen: BranchReview.Diff?
    ) async -> BranchReview.Diff? {
        let file: ChangedFile? = if case .file = shown { files.first } else { nil }
        let new = BranchReview.Diff(shown: shown, text: DiffText(files, headers: headers), file: file)
        return new == onScreen ? nil : new
    }

    private static func problem(_ error: any Error) -> BranchReview.Problem {
        switch error {
        case GitProblem.noGit: .noGit
        case GitProblem.refused(let words): .refused(words)
        default: .refused(error.localizedDescription)
        }
    }
}
