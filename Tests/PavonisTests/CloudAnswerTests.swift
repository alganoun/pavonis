import CloudAgents
import FakeGitLab
import FakeServer
import Foundation
import GitLab
import HerdrCore
import Testing

@testable import Pavonis

/// Starting and answering cloud agents from the window: the switch, the confirmation and what is typed.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct CloudAnswerTests {
    private let space = Space(id: "one", name: "Atelier", folder: "/tmp")

    /// The model with the made-up project in space "one", its agents followed on a clock that never moves.
    private func withModel(
        allowed: Bool = true, _ body: (FakeGitLab, AppModel) async throws -> Void
    ) async throws {
        try await FakeGitLab.with(writes: true, agents: true) { server in
            let folder = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let settings: [String: Any] = [
                "host": server.host, "project": "atelier/web", "triggerLabel": "agent::start",
                "followLabel": "cloud-agent", "botMarker": "atelier-bot",
                "statuses": [
                    "agent::working": "running", "agent::done": "finished", "agent::needs_input": "needsInput",
                ],
            ]
            let file = folder.appending(path: "cloud.json")
            try JSONSerialization.data(withJSONObject: [settings]).write(to: file)
            let tokens = FakeTokens([server.host: try server.token])
            let files = GitLabFiles(folder: folder)
            let tickets = SpaceTickets(
                files: files, tokens: tokens, session: server.session, now: { FakeGitLab.now })
            try await tickets.save(
                ProjectSettings(project: server.project, allowsWriting: allowed), token: nil, for: space.id)
            try await eventually("the tickets") { tickets.entries[space.id]?.reading == .done }
            let cloud = CloudFollowing(
                file: file, tokens: tokens, session: server.session, pace: PollingPace(clock: ManualClock()),
                now: { FakeGitLab.now })
            let model = AppModel(tickets: tickets, cloud: cloud, metal: false)
            let follow = Task { await cloud.follow() }
            defer { follow.cancel() }
            try await eventually("the agents") { cloud.sources.first?.agents.count == 3 }
            try await body(server, model)
            #expect(files.settings()[space.id]?.allowsWriting == allowed)
        }
    }

    private func eventually(_ what: Testing.Comment, _ isTrue: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !isTrue() {
            try #require(ContinuousClock.now < deadline, what)
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    private func start(_ model: AppModel, _ iid: Int, isConfirmed: Bool) async throws {
        let issue = try #require(model.tickets.entries[space.id]?.tickets?.issues.first { $0.iid == iid })
        try await model.startCloudAgent(on: issue, with: .gitLab, saying: "", in: space, isConfirmed: isConfirmed)
    }

    private func asking(_ model: AppModel) throws -> CloudAgent {
        try #require(model.cloud.sources.first?.agents.first { $0.id.key == "1812" })
    }

    private func bodies(_ server: FakeGitLab) -> [String] {
        server.writes.map { String(decoding: $0.body, as: UTF8.self) }
    }

    @Test func theFirstAgentOfAProjectIsConfirmedOnce() async throws {
        try await withModel { server, model in
            await #expect(throws: TicketAgentProblem.notConfirmed) {
                try await start(model, 1842, isConfirmed: false)
            }
            #expect(server.writes.isEmpty && model.page == .agents)

            // A start that fails confirms nothing.
            server.answers { $0.method == "PUT" ? .status(403) : .project }
            await #expect(throws: CloudAgentError.notAllowed) {
                try await start(model, 1842, isConfirmed: true)
            }
            #expect(model.tickets.entries[space.id]?.settings.startsCloudAgents == false)
            server.answers { _ in .project }

            try await start(model, 1842, isConfirmed: true)
            let agents = try #require(model.cloud.sources.first?.agents)
            #expect(agents.map(\.id.key) == ["1842", "1830", "1829", "1812"] && agents[0].status == .queued)
            #expect(model.page == .cloud(agents[0].id))
            #expect(model.tickets.files?.settings()[space.id]?.startsCloudAgents == true)

            try await start(model, 1843, isConfirmed: false)
            #expect(bodies(server).count == 3)
        }
    }

    @Test func nothingIsOfferedWhileTheSwitchIsOff() async throws {
        try await withModel(allowed: false) { server, model in
            let agent = try asking(model)
            #expect(model.cloudSources(for: space) == [])
            await #expect(throws: TicketAgentProblem.noProject) {
                try await start(model, 1842, isConfirmed: true)
            }
            model.cloud.type("Garde-le visible.", to: agent.id)
            await model.cloud.sendAnswer(to: agent.id)
            #expect(server.writes.isEmpty)
        }
    }

    @Test func anAnswerIsSentThenLeavesRoomForTheNextOne() async throws {
        try await withModel { server, model in
            let (cloud, agent) = (model.cloud, try asking(model))
            await cloud.sendAnswer(to: agent.id)
            cloud.type("  \n", to: agent.id)
            await cloud.sendAnswer(to: agent.id)
            #expect(server.writes.isEmpty, "an empty answer")

            cloud.type("Garde-le visible.", to: agent.id)
            #expect(server.writes.isEmpty, "typing sends nothing")
            await cloud.sendAnswer(to: agent.id)
            #expect(bodies(server) == [#"{"body":"Garde-le visible."}"#, #"{"add_labels":"agent::start"}"#])
            #expect(try asking(model).status == .queued)
            await cloud.sendAnswer(to: agent.id)
            #expect(server.writes.count == 2, "it no longer waits")

            server.bot(on: 1812, puts: "agent::needs_input", saying: "Et sur tablette ?")
            await cloud.refresh(agent.id)
            #expect(cloud.answer(to: try asking(model)) == AnswerDraft())
        }
    }

    @Test func aPublishedCommentKeepsItsTextUntilTheLabelIsThere() async throws {
        try await withModel { server, model in
            let (cloud, agent) = (model.cloud, try asking(model))
            cloud.type("Garde-le visible.", to: agent.id)
            server.answers { $0.method == "PUT" ? .status(403) : .project }
            await cloud.sendAnswer(to: agent.id)
            let draft = cloud.answer(to: try asking(model))
            #expect(draft.step == .failed(.onlyPublished(.notAllowed)) && draft.isPublished && draft.canSend)
            cloud.type("Autre chose", to: agent.id)
            #expect(cloud.answer(to: try asking(model)).text == "Garde-le visible.")
            server.answers { _ in .project }
            await cloud.sendAnswer(to: agent.id)
            #expect(server.writes.map(\.method) == ["POST", "PUT", "PUT"])
            #expect(try asking(model).status == .queued)
        }
    }

    /// Someone else can have the agent go on after our comment. That comment is no answer to what it asks next.
    @Test func aPublishedCommentIsNotSentToTheNextQuestion() async throws {
        try await withModel { server, model in
            let (cloud, agent) = (model.cloud, try asking(model))
            cloud.type("Garde-le visible.", to: agent.id)
            server.answers { $0.method == "PUT" ? .status(403) : .project }
            await cloud.sendAnswer(to: agent.id)
            server.answers { _ in .project }
            server.bot(on: 1812, puts: "agent::needs_input", saying: "Et sur tablette ?")
            await cloud.refresh(agent.id)
            #expect(cloud.answer(to: try asking(model)) == AnswerDraft())
            let sent = server.writes.count
            await cloud.sendAnswer(to: agent.id)
            #expect(server.writes.count == sent)
        }
    }

    @Test func aLostAnswerThatWentThroughIsNotOfferedAgain() async throws {
        try await withModel { server, model in
            let (cloud, agent) = (model.cloud, try asking(model))
            cloud.type("Garde-le visible.", to: agent.id)
            server.answers { $0.method == "PUT" ? .lost : .project }
            await cloud.sendAnswer(to: agent.id)
            server.answers { _ in .project }
            #expect(try asking(model).status == .queued)
            server.bot(on: 1812, puts: "agent::needs_input", saying: "Et sur tablette ?")
            await cloud.refresh(agent.id)
            #expect(cloud.answer(to: try asking(model)) == AnswerDraft())
        }
    }

    @Test func anAgentThatChangedKeepsWhatIsTyped() async throws {
        try await withModel { server, model in
            let (cloud, agent) = (model.cloud, try asking(model))
            cloud.type("Garde-le visible.", to: agent.id)
            server.bot(on: 1812, puts: "agent::needs_input", saying: "Et sur tablette ?")
            await cloud.sendAnswer(to: agent.id)
            #expect(server.writes.isEmpty)
            let now = try asking(model)
            #expect(now.lastMessage?.text == "Et sur tablette ?")
            #expect(cloud.answer(to: now).step == .failed(.changed))
            #expect(cloud.answer(to: now).text == "Garde-le visible.")
        }
    }

    @Test func whatIsSentToGitLabIsTheSameInBothLanguages() async throws {
        var sent: [AppLanguage: [String]] = [:]
        for language in [AppLanguage.french, .english] {
            try await AppLanguage.$current.withValue(language) {
                try await withModel { server, model in
                    try await start(model, 1842, isConfirmed: true)
                    let agent = try asking(model)
                    model.cloud.type("Garde-le visible.", to: agent.id)
                    await model.cloud.sendAnswer(to: agent.id)
                    sent[language] = server.writes.map {
                        "\($0.method) \($0.path) \(String(decoding: $0.body, as: UTF8.self))"
                    }
                }
            }
        }
        #expect(sent[.french]?.count == 3 && sent[.french] == sent[.english])
    }

    @Test func inEnglishALostAnswerNeverSaysThatNothingWasSent() async throws {
        try await AppLanguage.$current.withValue(.english) {
            try await withModel { server, model in
                let (cloud, agent) = (model.cloud, try asking(model))
                cloud.type("Garde-le visible.", to: agent.id)
                server.answers { $0.method == "POST" ? .lost : .project }
                await cloud.sendAnswer(to: agent.id)
                guard case .failed(let lost) = cloud.answer(to: try asking(model)).step else {
                    Issue.record("the lost answer is not said")
                    return
                }
                let words = lost.sendingMessage(to: .gitLab)
                #expect(words.contains("nothing will be sent twice") && !words.contains("Nothing was sent"))
            }
        }
    }

    @Test func eachFailureSaysWhatIsLeftToDo() {
        #expect(CloudAgentError.unreachable("").sendingMessage(to: .gitLab).contains("rien ne sera envoyé deux fois"))
        #expect(
            CloudAgentError.onlyPublished(.notAllowed).sendingMessage(to: .gitLab)
                == "Ton commentaire est publié, mais l’agent n’est pas relancé. Accès refusé : il faut un token avec le "
                + "droit « api », et un rôle dans le projet qui le permet.")
        #expect(
            !CloudAgentError.onlyPublished(.unsupported("")).sendingMessage(to: .gitLab).contains("Rien n’est parti"))
        let never = CloudAgentError.tooManyRequests(until: Date(timeIntervalSince1970: 1e300))
        #expect(never.sendingMessage(to: .gitLab) == "GitLab demande d’attendre quelques minutes.")
    }
}
