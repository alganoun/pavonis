import AgentConversation
import Files
import Foundation
import Observation

/// The conversation of one session, as its page shows it. It reads only while `follow` runs.
@MainActor
@Observable
final class ConversationFeed {
    let program: ConversationProgram
    private(set) var state = ConversationState()
    /// The question that was answered here. It stays until its program goes on.
    private(set) var answered: String?
    @ObservationIgnored private let source: Source

    private enum Source {
        case claudeCode(JournalFollower<JournalEvent>)
        case openCode(JournalFollower<OpenCodeLine>, OpenCodeCommands)
        case codex(CodexLink)
    }

    @ObservationIgnored private var claudeCode = Transcript()
    @ObservationIgnored private var openCode = OpenCodeTranscript()

    init(claude journal: URL) { (program, source) = (.claudeCode, .claudeCode(JournalFollower(journal))) }

    init(openCode journal: URL, commands: URL) {
        (program, source) = (.openCode, .openCode(JournalFollower(journal), OpenCodeCommands(commands)))
    }

    init(codex link: CodexLink) { (program, source) = (.codex, .codex(link)) }

    /// Reads what is there, then what comes, until cancelled.
    func follow() async {
        switch source {
        case .claudeCode(let journal):
            await journal.follow { events, isAgain in
                if isAgain { self.claudeCode = Transcript() }
                for event in events { self.claudeCode.apply(event) }
                var state = ConversationState()
                (state.conversation, state.isRead) = (self.claudeCode.current, true)
                self.show(state)
            }
        case .openCode(let journal, _):
            await journal.follow { lines, isAgain in
                if isAgain { self.openCode = OpenCodeTranscript() }
                for line in lines { self.openCode.apply(line) }
                var state = self.openCode.state
                if !journal.isThere { state.problem = .silent }
                self.show(state)
            }
        case .codex(let link):
            for await state in await link.watch() { show(state) }
        }
    }

    private func show(_ new: ConversationState) {
        if new != state { state = new }
        if answered != nil, answered != new.question?.id { answered = nil }
    }

    // MARK: What it is told. Claude Code gets it through its hooks and its terminal.

    func answer(_ question: PendingQuestion, _ answer: HeldQuestion.Answer) async {
        guard answered != question.id else { return }
        answered = question.id
        do {
            switch source {
            case .claudeCode: break
            case .openCode(_, let commands): try await taken(commands.answer(question, answer, in: openCode))
            case .codex(let link): try await link.answer(question, answer)
            }
        } catch {
            // It can be answered again, here or in the terminal.
            if answered == question.id { answered = nil }
        }
    }

    /// Gives a message to the server of Codex, which has the mode and the model that its terminal shows.
    func send(_ text: String) async throws {
        if case .codex(let link) = source { try await link.send(text) }
    }

    /// Whether nothing is typed in the terminal of OpenCode, as its plugin says.
    func hasEmptyField() async throws -> Bool {
        guard case .openCode(_, let commands) = source else { return false }
        do { try await taken(commands.checkField()) } catch DeliveryProblem.refused { return false }
        return true
    }

    func stop() async throws {
        switch source {
        case .claudeCode: break
        case .openCode(_, let commands): try await taken(commands.stop())
        case .codex(let link): try await link.stop()
        }
    }

    /// Waits until OpenCode says in its journal that it did what it was asked. It reads by itself, as `follow` runs only
    /// while the conversation is on screen.
    private func taken(_ id: String?) async throws {
        guard let id, case .openCode(let journal, _) = source else { throw DeliveryProblem.noAnswer }
        let reader = JournalReader<OpenCodeLine>(journal.file)
        var said = OpenCodeTranscript()
        let deadline = ContinuousClock.now + .seconds(15)
        while ContinuousClock.now < deadline {
            for line in await reader.read().events { said.apply(line) }
            switch said.done[id] {
            case .taken: return
            case .refused(let reason): throw DeliveryProblem.refused(reason)
            case nil: try await Task.sleep(for: .milliseconds(50))
            }
        }
        throw DeliveryProblem.noAnswer
    }
}

/// Reads a journal each time that it changes.
@MainActor
private final class JournalFollower<Line: JournalLine> {
    let file: URL
    private let reader: JournalReader<Line>

    init(_ file: URL) { (self.file, reader) = (file, JournalReader(file)) }

    var isThere: Bool { FileManager.default.fileExists(atPath: file.path) }

    func follow(_ take: ([Line], _ isAgain: Bool) -> Void) async {
        // Before the first read, so that nothing is lost in between.
        let events = FolderEvents.changes(under: [FolderEvents.realPath(file.deletingLastPathComponent().path)])
        // Also when cancelled: the reader does not give these again.
        var found = await reader.read()
        take(found.events, found.isAgain)
        for await _ in events {
            found = await reader.read()
            if found.isAgain || !found.events.isEmpty { take(found.events, found.isAgain) }
        }
    }
}
