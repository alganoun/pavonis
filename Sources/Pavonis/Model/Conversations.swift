import AgentConversation
import Files
import Foundation
import HerdrCore
import Observation

/// The journals of the agents that Pavonis started: one for each session, whose label has its name in the core. Claude
/// Code writes its own through hooks and OpenCode through a plugin. Codex only says there how its server started.
@MainActor
@Observable
final class Conversations {
    /// The journals with something in them.
    private(set) var written: Set<String> = []
    /// Those of a program that should have written since long.
    private(set) var silent: Set<String> = []
    /// Nil to have none.
    private let folder: URL?
    /// Those that the sessions of the core name.
    @ObservationIgnored private var named: Set<String> = []
    @ObservationIgnored private var feeds: [String: ConversationFeed] = [:]
    /// The Codex servers that are followed, whether their page is shown or not.
    @ObservationIgnored private var links: [String: (link: CodexLink, task: Task<Void, Never>?)] = [:]
    @ObservationIgnored private var expected: [String: Task<Void, Never>] = [:]
    private let patience: Duration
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

    /// After `patience`, a program that wrote nothing no longer will.
    init(folder: URL? = nil, patience: Duration = .seconds(20)) { (self.folder, self.patience) = (folder, patience) }

    static func folder(for endpoint: Endpoint) -> URL { FolderStore<String>.folder("Conversations", for: endpoint) }

    /// Has an agent say what it does in a new journal. Any other launch stays as it is, without what was added to the
    /// program that it starts again.
    func prepare(_ launch: inout Launch) {
        launch.labels[SessionItem.journalLabel] = nil
        guard let folder else { return }
        let script = folder.appending(path: "codex")
        launch.argv = CodexLaunch.original(launch.argv, script: script.path)
        guard let program = ConversationProgram(launch.argv), make(folder) else { return }
        let journal = UUID().uuidString.lowercased()
        switch program {
        case .claudeCode:
            let settings = folder.appending(path: "hooks.json")
            guard let argv = ClaudeHooks.arguments(launch.argv, settings: settings.path),
                write(ClaudeHooks.settings, to: settings)
            else { return }
            launch.argv = argv
        case .codex:
            // The script always starts: a Codex that is not there must stay the error of the core.
            guard let argv = CodexLaunch.arguments(launch.argv, script: script.path), Self.isThere(launch),
                write(CodexLaunch.script, to: script, mode: 0o700)
            else { return }
            launch.argv = argv
            launch.environment[CodexLaunch.socketVariable] = socket(of: journal, in: folder)
        case .openCode:
            let plugin = folder.appending(path: "opencode")
            guard let settings = OpenCodeLaunch.settings(launch.argv, launch.environment, plugin: plugin.path),
                make(plugin), write(OpenCodeLaunch.plugin, to: plugin.appending(path: "tui.js"))
            else { return }
            launch.environment[OpenCodeLaunch.settingsVariable] = settings
        }
        launch.labels[SessionItem.journalLabel] = journal
        launch.environment[ClaudeHooks.journalVariable] = file(of: journal, in: folder).path
    }

    private static func isThere(_ launch: Launch) -> Bool {
        guard let program = launch.argv.first else { return false }
        let files = FileManager.default
        if program.contains("/") { return files.isExecutableFile(atPath: program) }
        return launch.environment["PATH"]?.split(separator: ":")
            .contains { files.isExecutableFile(atPath: "\($0)/\(program)") } == true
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

    /// What the page asks for a conversation of any program.
    func pending(in journal: String, _ feed: ConversationFeed) -> Pending? {
        guard feed.program == .claudeCode else {
            return feed.state.question.map { Pending(question: $0, isAnswered: feed.answered == $0.id) }
        }
        return question(in: journal, of: feed.state.conversation?.id).map { asked in
            let held = asked.question
            let question = PendingQuestion(id: held.id.uuidString, call: held.call, details: held.details)
            return Pending(question: question, isAnswered: asked.isAnswered)
        }
    }

    struct Pending: Equatable {
        let question: PendingQuestion
        /// Answered here. It stays until its program goes on.
        let isAnswered: Bool
    }

    func answer(_ pending: Pending, in journal: String, _ feed: ConversationFeed, _ answer: HeldQuestion.Answer) {
        if feed.program != .claudeCode {
            Task { await feed.answer(pending.question, answer) }
        } else if let held = asked[journal]?.first(where: { $0.question.id.uuidString == pending.question.id }) {
            self.answer(held.question, answer)
        }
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

    /// The reader of a conversation, which keeps what it read.
    func feed(of journal: String, _ program: ConversationProgram) -> ConversationFeed? {
        if let feed = feeds[journal] { return feed }
        guard let folder else { return nil }
        let file = file(of: journal, in: folder)
        let feed =
            switch program {
            case .claudeCode: ConversationFeed(claude: file)
            case .openCode: ConversationFeed(openCode: file, commands: commands(of: journal, in: folder))
            case .codex: ConversationFeed(codex: link(of: journal, in: folder))
            }
        feeds[journal] = feed
        return feed
    }

    /// Follows a session as it is now: the server of Codex says only as it happens which conversation is on screen.
    func follow(_ journal: String, of program: ConversationProgram, isLive: Bool) {
        guard let folder else { return }
        switch program {
        case .claudeCode: break
        case .codex:
            let link = link(of: journal, in: folder)
            if isLive, links[journal]?.task == nil {
                links[journal]?.task = Task { await link.run() }
            } else if !isLive {
                links[journal]?.task?.cancel()
                links[journal]?.task = nil
                Task { await link.end() }
            }
        case .openCode:
            guard isLive, expected[journal] == nil else { return }
            expected[journal] = Task { [weak self, patience] in
                try? await Task.sleep(for: patience)
                guard !Task.isCancelled, let self, !self.written.contains(journal) else { return }
                self.silent.insert(journal)
            }
        }
    }

    /// Stops what its agent does before its session is closed. The server of OpenCode is shared and would go on without
    /// its terminal. The others end with theirs.
    func stopWork(in journal: String, of program: ConversationProgram) async {
        guard program == .openCode, let folder,
            let id = OpenCodeCommands(commands(of: journal, in: folder)).stop(all: true)
        else { return }
        let deadline = ContinuousClock.now + .seconds(2)
        while ContinuousClock.now < deadline {
            let said = try? String(contentsOf: file(of: journal, in: folder), encoding: .utf8)
            if said?.contains(id) == true { return }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    private func link(of journal: String, in folder: URL) -> CodexLink {
        if let link = links[journal]?.link { return link }
        let link = CodexLink(socket: socket(of: journal, in: folder), journal: file(of: journal, in: folder))
        links[journal] = (link, nil)
        return link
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
        let others = [commands(of: journal, in: folder), URL(filePath: socket(of: journal, in: folder))]
        for file in [file(of: journal, in: folder)] + others { try? FileManager.default.removeItem(at: file) }
        feeds[journal] = nil
        links.removeValue(forKey: journal)?.task?.cancel()
        expected.removeValue(forKey: journal)?.cancel()
        if silent.contains(journal) { silent.remove(journal) }
        if written.contains(journal) { written.remove(journal) }
    }

    private func file(of journal: String, in folder: URL) -> URL { folder.appending(path: "\(journal).jsonl") }

    private func commands(of journal: String, in folder: URL) -> URL { folder.appending(path: "\(journal).in") }

    private func socket(of journal: String, in folder: URL) -> String { folder.appending(path: "\(journal).sock").path }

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
        if !silent.isDisjoint(with: found) { silent.subtract(found) }
    }

    private func write(_ data: Data, to file: URL, mode: Int = 0o600) -> Bool {
        (try? data.write(to: file, options: .atomic)) != nil
            && (try? FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: file.path)) != nil
    }

    /// What the tools read is in the journals: only the user gets in.
    private func make(_ folder: URL) -> Bool {
        let files = FileManager.default
        let mode: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        return (try? files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: mode)) != nil
            && (try? files.setAttributes(mode, ofItemAtPath: folder.path)) != nil
    }
}
