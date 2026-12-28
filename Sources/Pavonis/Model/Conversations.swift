import AgentConversation
import Files
import Foundation
import HerdrCore
import Observation

/// The journals that Claude Code writes through its hooks: one for each program that Pavonis started it in. The core
/// keeps the name of a journal in a label of its session.
@MainActor
@Observable
final class Conversations {
    /// The journals with something in them.
    private(set) var written: Set<String> = []
    /// Nil to have none.
    private let folder: URL?
    /// Those that the sessions of the core name.
    @ObservationIgnored private var named: Set<String> = []
    @ObservationIgnored private var feeds: [String: ConversationFeed] = [:]
    /// What each agent asked since it last went on, by journal, the oldest first.
    private var asked: [String: [Asked]] = [:]
    @ObservationIgnored private var desk: QuestionDesk?
    /// Whether the session of a journal waits for an answer, as the core says.
    @ObservationIgnored var isWaiting: (String) -> Bool = { _ in false }

    struct Asked: Equatable {
        let question: HeldQuestion
        /// Answered here. It stays until the core says that the agent goes on.
        var isAnswered = false
        /// Its hook has ended without an answer: only the terminal can give one.
        var isLeft = false
    }

    init(folder: URL? = nil) { self.folder = folder }

    static func folder(for endpoint: Endpoint) -> URL { FolderStore<String>.folder("Conversations", for: endpoint) }

    /// Gives Claude Code its hooks and a new journal. Any other launch stays as it is, without the journal of the
    /// program that it starts again.
    func prepare(_ launch: inout Launch) {
        launch.labels[SessionItem.journalLabel] = nil
        guard let folder else { return }
        let settings = folder.appending(path: "hooks.json")
        guard let argv = ClaudeHooks.arguments(launch.argv, settings: settings.path), make(folder),
            (try? ClaudeHooks.settings.write(to: settings, options: .atomic)) != nil
        else { return }
        let journal = UUID().uuidString.lowercased()
        launch.argv = argv
        launch.labels[SessionItem.journalLabel] = journal
        launch.environment[ClaudeHooks.journalVariable] = file(of: journal, in: folder).path
    }

    /// Notices the journals that get something, until cancelled.
    func follow() async {
        guard let folder, make(folder) else { return }
        async let holding: Void = holdQuestions(in: folder)
        let events = FolderEvents.changes(under: [FolderEvents.realPath(folder.path)])
        look()
        for await _ in events { look() }
        await holding
    }

    // MARK: Questions

    /// What the page can answer in a conversation, else what it just answered.
    func question(in journal: String, of session: String?) -> Asked? {
        let last = asked[journal]?.last
        return last?.isLeft == false && last?.question.session == session ? last : nil
    }

    /// False when it was answered in the terminal meanwhile.
    @discardableResult func answer(_ question: HeldQuestion, _ answer: HeldQuestion.Answer) -> Bool {
        guard let index = asked[question.journal]?.firstIndex(where: { $0.question.id == question.id }),
            desk?.answer(question, answer) == true
        else { return false }
        asked[question.journal]?[index].isAnswered = true
        return true
    }

    /// The agent has gone on since `date`: what it asked before was answered, maybe in the terminal. Its hooks end.
    func wentOn(_ journal: String, at date: Date) {
        for question in (asked[journal] ?? []).map(\.question) where question.at <= date { drop(question) }
    }

    private func holdQuestions(in folder: URL) async {
        guard let desk = QuestionDesk(in: folder) else { return }
        self.desk = desk
        for await event in desk.events {
            switch event {
            case .asked(let question):
                hold(question)
                Task { await self.check(question) }
            case .ended(let question):
                // Its hook was ended by something else. One that was answered here waits for the core.
                if let asked = self.asked(question), !asked.isAnswered, !asked.isLeft { drop(question) }
            }
        }
        desk.close()
        self.desk = nil
        asked = [:]
    }

    /// Claude Code can ask several things at once, for tools that run side by side. Its terminal shows them one by one and
    /// nothing says which, so all of them are for the terminal, with those that come before the agent goes on.
    private func hold(_ question: HeldQuestion) {
        var here = asked[question.journal] ?? []
        here.append(Asked(question: question))
        if here.dropLast().contains(where: { !$0.isAnswered }) {
            for index in here.indices where !here[index].isAnswered {
                here[index].isLeft = true
                desk?.leave(here[index].question)
            }
        }
        asked[question.journal] = here
    }

    /// A question that the terminal does not show would wait for ever there: its hook must end first.
    private func check(_ question: HeldQuestion) async {
        try? await Task.sleep(for: .seconds(2))
        if asked(question) != nil, !isWaiting(question.journal) { drop(question) }
    }

    private func asked(_ question: HeldQuestion) -> Asked? {
        asked[question.journal]?.first { $0.question.id == question.id }
    }

    private func drop(_ question: HeldQuestion) {
        desk?.leave(question)
        asked[question.journal]?.removeAll { $0.question.id == question.id }
        if asked[question.journal]?.isEmpty == true { asked[question.journal] = nil }
    }

    // MARK: Journals

    /// The reader of a journal, which keeps what it read.
    func feed(of journal: String) -> ConversationFeed? {
        if let feed = feeds[journal] { return feed }
        guard let folder else { return nil }
        let feed = ConversationFeed(file(of: journal, in: folder))
        feeds[journal] = feed
        return feed
    }

    /// The journals that the sessions name now. One whose session is gone is removed.
    func keep(_ journals: Set<String>) {
        for gone in named.subtracting(journals) { remove(gone) }
        named = journals
    }

    /// Removes what was left while Pavonis was not there. A recent one can be that of a session that is starting.
    func prune() {
        guard let folder else { return }
        let old = Date(timeIntervalSinceNow: -60)
        for (journal, file) in journals(in: folder) where !named.contains(journal) {
            if let changed = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                changed < old
            {
                remove(journal)
            }
        }
    }

    private func remove(_ journal: String) {
        guard let folder, UUID(uuidString: journal) != nil else { return }
        try? FileManager.default.removeItem(at: file(of: journal, in: folder))
        feeds[journal] = nil
        if written.contains(journal) { written.remove(journal) }
    }

    private func file(of journal: String, in folder: URL) -> URL { folder.appending(path: "\(journal).jsonl") }

    /// Only the files that are journals: `<uuid>.jsonl`.
    private func journals(in folder: URL) -> [(String, URL)] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { file in
            let journal = file.deletingPathExtension().lastPathComponent
            return file.pathExtension == "jsonl" && UUID(uuidString: journal) != nil ? (journal, file) : nil
        }
    }

    private func look() {
        guard let folder else { return }
        let found = Set(
            journals(in: folder).filter { (try? $0.1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 > 0 }
                .map(\.0))
        if found != written { written = found }
    }

    /// What the tools read is in the journals: only the user gets in.
    private func make(_ folder: URL) -> Bool {
        let files = FileManager.default
        let mode: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        return (try? files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: mode)) != nil
            && (try? files.setAttributes(mode, ofItemAtPath: folder.path)) != nil
    }
}

/// The conversations of one journal. It reads only while `follow` runs.
@MainActor
@Observable
final class ConversationFeed {
    private(set) var transcript = Transcript()
    /// False until the journal was read once.
    private(set) var isRead = false
    private let folder: String
    @ObservationIgnored private let reader: JournalReader

    init(_ journal: URL) {
        folder = journal.deletingLastPathComponent().path
        reader = JournalReader(journal)
    }

    /// Reads what is there, then what comes, until cancelled.
    func follow() async {
        // Before the first read, so that nothing is lost in between.
        let events = FolderEvents.changes(under: [FolderEvents.realPath(folder)])
        await read()
        for await _ in events { await read() }
    }

    private func read() async {
        let found = await reader.read()
        // Also when cancelled: the reader does not give these again.
        if found.isAgain || !found.events.isEmpty {
            var new = found.isAgain ? Transcript() : transcript
            for event in found.events { new.apply(event) }
            if new != transcript { transcript = new }
        }
        if !isRead { isRead = true }
    }
}
