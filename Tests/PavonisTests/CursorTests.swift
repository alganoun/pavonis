import CloudAgents
import FakeGitLab
import FakeServer
import Foundation
import GitLab
import HerdrCore
import Testing

@testable import Pavonis

/// The agents of Cursor in the model of the window, beside those of GitLab: the key, the confirmation, the messages.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct CursorTests {
    private let space = Space(id: "one", name: "Atelier", folder: "/tmp")
    private let cursor = FakeCursor()
    private let clock = ManualClock()

    /// The made-up project in space "one", whose agents are started by labels and by Cursor. GitLab allows no change.
    private func withModel(
        keys: FakeTokens? = nil, _ body: (AppModel, FakeGitLab, FakeTokens) async throws -> Void
    ) async throws {
        try await FakeGitLab.with(agents: true) { server in
            let folder = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let settings: [[String: Any]] = [
                [
                    "host": server.host, "project": "atelier/web", "triggerLabel": "agent::start",
                    "botMarker": "atelier-bot", "statuses": ["agent::working": "running"],
                    "cursor": ["startingBranch": "main"],
                ],
                ["host": "forge.test", "project": "atelier/search", "cursor": [:] as [String: Any]],
            ]
            let file = folder.appending(path: "cloud.json")
            try JSONSerialization.data(withJSONObject: settings).write(to: file)
            let tokens = FakeTokens([server.host: try server.token])
            let keys = try keys ?? FakeTokens([self.cursor.server.host: try #require(GitLabToken(FakeCursor.key))])
            let files = GitLabFiles(folder: folder)
            // Each fake server has a session of its own: this one sends each request to the server that it names.
            let session = self.cursor.server.session
            let tickets = SpaceTickets(files: files, tokens: tokens, session: session, now: { FakeGitLab.now })
            try await tickets.save(ProjectSettings(project: server.project), token: nil, for: space.id)
            try await eventually("the tickets") { tickets.entries[space.id]?.reading == .done }
            let cloud = CloudFollowing(
                file: file, tokens: tokens, keys: keys, cursor: self.cursor.server.baseURL, session: session,
                pace: PollingPace(clock: clock), now: { FakeCursor.start })
            let model = AppModel(tickets: tickets, cloud: cloud, metal: false)
            let follow = Task { await cloud.follow() }
            defer { follow.cancel() }
            try await eventually("the sources") {
                cloud.sources.count == 3 && cloud.sources.allSatisfy { $0.answeredAt != nil || $0.problem != nil }
            }
            try await body(model, server, keys)
        }
    }

    private func eventually(_ what: Testing.Comment, _ isTrue: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !isTrue() {
            try #require(ContinuousClock.now < deadline, what)
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    private func issue(_ iid: Int, _ model: AppModel) throws -> GitLab.Issue {
        try #require(model.tickets.entries[space.id]?.tickets?.issues.first { $0.iid == iid })
    }

    private func id(_ key: String) -> CloudAgent.ID { .init(provider: "cursor", key: key) }

    @Test func eachRepositoryHasItsAgentsFromOneList() async throws {
        cursor.add("search", in: "https://forge.test/atelier/search")
        cursor.add("elsewhere", in: "https://forge.test/atelier/api")
        try await withModel { model, server, _ in
            let sources = model.cloud.sources
            #expect(sources.map(\.service) == [.gitLab, .cursor, .cursor])
            #expect(sources.map(\.repository.project) == ["atelier/web", "atelier/web", "atelier/search"])
            #expect(sources[1].agents == [] && sources[2].agents.map(\.id) == [id("search")])
            #expect(Set(sources.map(\.id)).count == 3)
            #expect(cursor.asked.filter { $0 == "GET /v1/agents" }.count == 1)
            #expect(!cursor.requests.contains { $0.headers["PRIVATE-TOKEN"] != nil })
            #expect(!server.requests.contains { $0.headers["Authorization"] != nil })
        }
    }

    @Test func withoutAKeyOnlyCursorIsStoppedUntilItIsAdded() async throws {
        cursor.add("search", in: "https://forge.test/atelier/search")
        try await withModel(keys: FakeTokens()) { model, _, keys in
            #expect(model.cloud.sources.map(\.problem) == [nil, .noToken, .noToken])
            #expect(model.cloud.sources[1].line == "Cursor · aucune clé")
            #expect(cursor.requests.isEmpty)
            await #expect(throws: CloudAgentError.notAllowed) {
                try await model.startCloudAgent(
                    on: issue(1842, model), with: .cursor, saying: "Go", in: space, isConfirmed: true)
            }
            try keys.save(try #require(GitLabToken(FakeCursor.key)), for: cursor.server.host)
            try await clock.sleeping { $0.contains(.seconds(300)) }
            clock.advance(by: .seconds(300))
            try await eventually("read") { model.cloud.agent(id("search")) != nil }
            #expect(model.cloud.sources[2].problem == nil)
        }
    }

    @Test func aTicketGoesToCursorOnceTheUserHasConfirmed() async throws {
        try await withModel { model, server, _ in
            // The project allows no change in GitLab, which Cursor does not need.
            #expect(model.cloudSources(for: space).map(\.service) == [.cursor])
            let ticket = try issue(1842, model)
            await #expect(throws: TicketAgentProblem.notConfirmed) {
                try await model.startCloudAgent(on: ticket, with: .cursor, saying: "Go", in: space, isConfirmed: false)
            }
            await #expect(throws: TicketAgentProblem.noProject) {
                try await model.startCloudAgent(on: ticket, with: .gitLab, saying: "Go", in: space, isConfirmed: true)
            }
            #expect(cursor.sent.isEmpty)

            try await model.startCloudAgent(on: ticket, with: .cursor, saying: "Go", in: space, isConfirmed: true)
            let agent = try #require(model.cloud.sources[1].agents.first)
            #expect(agent.name == "#1842 \(ticket.title)" && agent.status == .queued)
            #expect(model.page == .cloud(agent.id))
            let kept = try #require(model.tickets.files?.settings()[space.id])
            #expect(kept.startsCursorAgents && !kept.startsCloudAgents, "one says nothing of the other")
            #expect(server.writes.isEmpty)
            try await model.startCloudAgent(on: ticket, with: .cursor, saying: "Go", in: space, isConfirmed: false)
            #expect(cursor.agents.count == 2)
        }
    }

    @Test func anAgentThatEndedTakesAMessageAndGoesOn() async throws {
        cursor.add("a1", in: "https://forge.test/atelier/search")
        try await withModel { model, _, _ in
            let cloud = model.cloud
            cloud.type("Too early", to: id("a1"))
            await cloud.sendAnswer(to: id("a1"))
            #expect(cursor.sent.isEmpty, "it is at work")

            cursor.move("a1", to: "FINISHED", result: "Which currency?")
            try await eventually("ended") { cloud.agent(id("a1"))?.status == .finished }
            cursor.now(is: FakeCursor.start.addingTimeInterval(60))
            cursor.losesAnswers(true)
            cloud.type("Euros", to: id("a1"))
            await cloud.sendAnswer(to: id("a1"))
            // The answer was lost, not the message: the run that came shows it.
            #expect(cloud.agent(id("a1"))?.status == .queued && cursor.sent.count == 1)
            #expect(cloud.answer(to: try #require(cloud.agent(id("a1")))) == AnswerDraft())
        }
    }

    /// A run from elsewhere is not the message that could not leave.
    @Test func aTextThatNeverLeftStaysWhenTheAgentGoesOnFromElsewhere() async throws {
        cursor.add("a1", "FINISHED", in: "https://forge.test/atelier/search")
        try await withModel { model, _, _ in
            let cloud = model.cloud
            cursor.answers { $0.method == "POST" ? .failure(URLError(.timedOut)) : nil }
            cloud.type("Euros", to: id("a1"))
            await cloud.sendAnswer(to: id("a1"))
            cursor.answers { _ in nil }
            cursor.now(is: FakeCursor.start.addingTimeInterval(3600))
            let elsewhere = CursorProvider(
                repositories: [Repository(host: "forge.test", project: "atelier/search"): CursorConfig()],
                key: try #require(GitLabToken(FakeCursor.key)), server: cursor.server.baseURL,
                session: cursor.server.session)
            _ = try await elsewhere.get(id("a1"))
            try await elsewhere.followUp(id("a1"), message: "From the web")
            await cloud.refresh(id("a1"))
            let agent = try #require(cloud.agent(id("a1")))
            #expect(agent.status == .queued && cloud.answer(to: agent).text == "Euros")
        }
    }

    /// The sheet can be closed after a lost answer, and opened again.
    @Test func aStartThatMayHaveGoneThroughKeepsItsMessageAndItsAgent() async throws {
        try await withModel { model, _, _ in
            let ticket = try issue(1842, model)
            let source = try #require(model.cloudSources(for: space).first)
            @MainActor func kept() -> String? {
                model.cloud.unconfirmedPrompt(named: AppModel.cloudName(of: ticket), in: source.id)
            }
            cursor.losesAnswers(true)
            await #expect(throws: CloudAgentError.self) {
                try await model.startCloudAgent(
                    on: ticket, with: .cursor, saying: "Mine", in: space, isConfirmed: true)
            }
            #expect(kept() == "Mine")
            cursor.losesAnswers(false)
            try await model.startCloudAgent(on: ticket, with: .cursor, saying: "Other", in: space, isConfirmed: true)
            #expect(cursor.agents.count == 1 && kept() == nil)
        }
    }

    @Test func thePageSaysCursorWhereItIsCursor() throws {
        let repository = Repository(host: "github.com", project: "atelier/web")
        var agent = CloudAgent(
            id: id("bc-1"), name: "Ajouter le reçu PDF", status: .finished, repository: repository,
            changeURL: URL(string: "https://github.com/atelier/web/pull/12"),
            webURL: try #require(URL(string: "https://cursor.test/agents/bc-1")),
            lastMessage: .init(text: "Fait.", author: "Cursor"), updatedAt: .now)
        #expect(agent.spoken == "Ajouter le reçu PDF, Terminé" && agent.number == nil)
        #expect(agent.messageTitle == "Dernier message · Cursor" && agent.changeTitle == "Pull request #12")
        #expect(agent.projectPage.absoluteString == "https://github.com/atelier/web")
        agent.changeURL = URL(string: "https://gitlab.example/atelier/web/-/merge_requests/3")
        #expect(agent.changeTitle == "Merge request !3")

        var source = CloudFollowing.Source(repository: repository, start: .cursor(CursorConfig()))
        #expect(source.line == "Cursor · lecture…" && source.pageLine == "Suivi Cursor")
        source.problem = .provider(.notAllowed)
        #expect(source.line == "Cursor · accès refusé" && source.pageLine == source.line)
        let taking = CloudAgentStatus.allCases.filter { status in
            agent.status = status
            return source.takesMessage(agent)
        }
        #expect(taking == [.finished, .error, .cancelled])
        #expect(
            CloudAgentError.refused("Too many agents.").sendingMessage(to: .cursor)
                == "Cursor a refusé. Il dit : Too many agents.")
        for error in [CloudAgentError.notAllowed, .notFound, .unsupported(""), .unreachable("")] {
            #expect(!error.sendingMessage(to: .cursor).contains("GitLab"))
        }
    }
}
