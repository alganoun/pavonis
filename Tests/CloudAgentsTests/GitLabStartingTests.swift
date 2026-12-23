import CloudAgents
import FakeGitLab
import Foundation
import GitLab
import Synchronization
import Testing

/// Starting and answering agents with labels and comments, request by request.
@Suite(.timeLimit(.minutes(1))) struct GitLabStartingTests {
    private static let issues = "/api/v4/projects/atelier%2Fweb/issues"

    /// The provider of the made-up project, whose switch is on as long as `isOn` says so.
    private func withProvider(
        isOn: @escaping @Sendable (FakeGitLab) -> Bool = { _ in true },
        _ body: (FakeGitLab, GitLabLabelProvider) async throws -> Void
    ) async throws {
        try await FakeGitLab.with(writes: true, agents: true) { server in
            let (project, token, session) = (try server.project, try server.token, server.session)
            let provider = try GitLabLabelProvider(
                config: agentsConfig(host: server.host), token: token, session: session, pace: quickPace(),
                now: { FakeGitLab.now },
                writer: { [weak server] in
                    guard let server else { return nil }
                    let settings = ProjectSettings(project: project, allowsWriting: isOn(server))
                    return GitLabWriter(settings, token: token, session: session)
                })
            try await body(server, provider)
        }
    }

    private func work(_ iid: Int, on server: FakeGitLab) -> CloudAgentLaunch {
        .init(repository: Repository(host: server.host, project: "atelier/web"), work: .issue(iid))
    }

    private func id(_ iid: Int, of provider: GitLabLabelProvider) -> CloudAgent.ID {
        .init(provider: provider.name, key: String(iid))
    }

    private func line(_ request: FakeGitLab.Request) -> String {
        let body = String(decoding: request.body, as: UTF8.self)
        return "\(request.method) \(request.path.replacing(Self.issues, with: ""))" + (body.isEmpty ? "" : " \(body)")
    }

    private func writes(_ server: FakeGitLab) -> [String] { server.writes.map(line) }

    private func agent(_ iid: Int, in provider: GitLabLabelProvider) async throws -> CloudAgent {
        try #require(try await provider.list().first { $0.id.key == String(iid) })
    }

    /// With the label that the issue of every agent keeps: that ticket never had one.
    private let start = #"PUT /1842 {"add_labels":"agent::start,cloud-agent"}"#
    private let restart = #"PUT /1812 {"add_labels":"agent::start"}"#
    private let answer = #"POST /1812/notes {"body":"Garde-le visible."}"#

    @Test func anAgentIsStartedAsksGetsItsAnswerAndFinishes() async throws {
        try await withProvider { server, provider in
            let started = try await provider.launch(work(1842, on: server))
            #expect(server.requests.map(line) == ["GET /1842", start])
            #expect(started.id == id(1842, of: provider) && started.status == .queued)
            #expect(try await agent(1842, in: provider).status == .queued)

            server.bot(on: 1842, puts: "agent::working")
            #expect(try await agent(1842, in: provider).status == .running)
            server.bot(on: 1842, puts: "agent::needs_input", saying: "Quel est le plafond ?")
            let asking = try await agent(1842, in: provider)
            #expect(asking.status == .needsInput && asking.lastMessage?.text == "Quel est le plafond ?")

            let mark = server.requests.count
            try await provider.followUp(asking.id, message: " Le montant payé.\n")
            let sent = server.requests.dropFirst(mark).map(line)
            // The agent is read again first. What is read of it at once has no order.
            #expect(sent.first == "GET /1842")
            #expect(
                sent.dropFirst().dropLast(2).sorted() == [
                    "GET /1842/notes", "GET /1842/notes", "GET /1842/related_merge_requests",
                    "GET /1842/resource_label_events",
                ])
            #expect(
                sent.suffix(2) == [
                    #"POST /1842/notes {"body":"Le montant payé."}"#, #"PUT /1842 {"add_labels":"agent::start"}"#,
                ])

            #expect(try await agent(1842, in: provider).status == .queued)
            server.bot(on: 1842, puts: "agent::working")
            server.bot(on: 1842, puts: "agent::done", saying: "C’est prêt.")
            let finished = try await agent(1842, in: provider)
            #expect(finished.status == .finished && finished.lastMessage?.text == "C’est prêt.")
            #expect(
                finished.history.map(\.status) == [
                    .queued, .running, .needsInput, .queued, .running, .finished,
                ])
            #expect(server.writes.count == 3)
        }
    }

    /// GitLab says nothing of a label that is added where it is already.
    @Test func aTriggerLabelThatStayedIsTakenOffFirst() async throws {
        try await withProvider { server, provider in
            server.change(1842, to: ["labels": ["agent::start", "agent::done", "cloud-agent"]])
            _ = try await provider.launch(work(1842, on: server))
            #expect(
                writes(server) == [
                    #"PUT /1842 {"remove_labels":"agent::start"}"#, #"PUT /1842 {"add_labels":"agent::start"}"#,
                ])
        }
    }

    @Test func aStartWhoseAnswerWasLostIsNotSentTwice() async throws {
        try await withProvider { server, provider in
            server.answers { $0.method == "PUT" ? .lost : .project }
            let error = try await #require(throws: CloudAgentError.self) {
                try await provider.launch(work(1842, on: server))
            }
            #expect(error.isUnreachable)
            server.answers { _ in .project }
            #expect(try await provider.launch(work(1842, on: server)).status == .queued)
            #expect(writes(server) == [start])
        }
    }

    @Test func theAgentOfSomeoneElseIsNotStartedAgain() async throws {
        try await withProvider { server, provider in
            await #expect(throws: CloudAgentError.busy) { try await provider.launch(work(1844, on: server)) }
            #expect(server.writes.isEmpty)
        }
    }

    @Test func aLabelThatGitLabIgnoresIsARefusal() async throws {
        try await withProvider { server, provider in
            let issue = try await GitLabReader(
                project: server.project, token: server.token, session: server.session
            ).issue(1842)
            let encoder = JSONEncoder()
            encoder.keyEncodingStrategy = .convertToSnakeCase
            encoder.dateEncodingStrategy = .iso8601
            let unchanged = String(decoding: try encoder.encode(issue), as: UTF8.self)
            server.answers { $0.method == "PUT" ? .status(200, body: unchanged) : .project }
            await #expect(throws: CloudAgentError.notAllowed) { try await provider.launch(work(1842, on: server)) }
        }
    }

    /// Wherever the first try stopped, the second one sends only what is missing.
    @Test(arguments: ["POST lost", "PUT lost", "PUT refused"])
    func aSecondAnswerSendsOnlyWhatIsMissing(failure: String) async throws {
        try await withProvider { server, provider in
            let agent = try await agent(1812, in: provider)
            let method = String(failure.prefix { $0 != " " })
            server.answers { request in
                request.method != method ? .project : failure.hasSuffix("lost") ? .lost : .status(403)
            }
            let error = try await #require(throws: CloudAgentError.self) {
                try await provider.followUp(agent.id, message: "Garde-le visible.")
            }
            switch failure {
            case "POST lost": #expect(error.isUnreachable)
            case "PUT refused": #expect(error == .onlyPublished(.notAllowed))
            default:
                guard case .onlyPublished(let reason) = error, reason.isUnreachable else {
                    Issue.record("\(error)")
                    return
                }
            }

            server.answers { _ in .project }
            try await provider.followUp(agent.id, message: "Garde-le visible.")
            #expect(writes(server) == (failure == "PUT refused" ? [answer, restart, restart] : [answer, restart]))
            #expect(try await self.agent(1812, in: provider).status == .queued)
        }
    }

    @Test func anAgentThatWroteSinceIsReadAgainBeforeItIsAnswered() async throws {
        try await withProvider { server, provider in
            let agent = try await agent(1812, in: provider)
            server.bot(on: 1812, puts: "agent::needs_input", saying: "Et sur tablette ?")
            await #expect(throws: CloudAgentError.changed) {
                try await provider.followUp(agent.id, message: "Garde-le visible.")
            }
            #expect(server.writes.isEmpty)
            #expect(try await provider.get(agent.id).lastMessage?.text == "Et sur tablette ?")
            try await provider.followUp(agent.id, message: "Garde-le visible.")
            #expect(writes(server) == [answer, restart])
        }
    }

    @Test func nothingMoreIsSentOnceTheSwitchIsOff() async throws {
        try await withProvider(isOn: { _ in false }) { server, provider in
            let agent = try await agent(1812, in: provider)
            await #expect(throws: CloudAgentError.unsupported("changes while they are off")) {
                try await provider.launch(work(1842, on: server))
            }
            await #expect(throws: CloudAgentError.unsupported("changes while they are off")) {
                try await provider.followUp(agent.id, message: "Oui")
            }
            #expect(server.writes.isEmpty)
        }
        // Turned off between the comment and the label.
        try await withProvider(isOn: { $0.writes.isEmpty }) { server, provider in
            let agent = try await agent(1812, in: provider)
            await #expect(
                throws: CloudAgentError.onlyPublished(.unsupported("changes while they are off"))
            ) {
                try await provider.followUp(agent.id, message: "Garde-le visible.")
            }
            #expect(writes(server) == [answer])
        }
    }

    /// The searches of the list were answered before the label was added.
    @Test func aListThatWasBeingReadHasTheAgentThatJustStarted() async throws {
        try await withProvider { server, provider in
            server.answers { $0.path.hasSuffix("/1830/resource_label_events") ? .held : .project }
            async let list = provider.list()
            while !server.requests.contains(where: { $0.path.hasSuffix("/1830/resource_label_events") }) {
                try await Task.sleep(for: .milliseconds(5))
            }
            _ = try await provider.launch(work(1842, on: server))
            server.release()
            #expect(try await list.map(\.id.key) == ["1842", "1830", "1829", "1812"])
        }
    }
}
