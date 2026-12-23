import CloudAgents
import FakeGitLab
import Foundation
import GitLab
import Testing

/// The statuses of the made-up agents of `agents.json`.
func agentsConfig(host: String, followLabel: String? = "cloud-agent") throws -> LabelConfig {
    var object: [String: Any] = [
        "host": host, "project": "atelier/web", "triggerLabel": "agent::start", "botMarker": "atelier-bot",
        "statuses": [
            "agent::queued": "queued", "agent::working": "running", "agent::done": "finished",
            "agent::needs_input": "needsInput", "agent::failure": "error",
        ],
    ]
    object["followLabel"] = followLabel
    return try JSONDecoder().decode(LabelConfig.self, from: JSONSerialization.data(withJSONObject: object))
}

private func provider(
    _ server: FakeGitLab, followLabel: String? = "cloud-agent", now: Date = FakeGitLab.now
) throws -> GitLabLabelProvider {
    try GitLabLabelProvider(
        config: agentsConfig(host: server.host, followLabel: followLabel), token: server.token,
        session: server.session, pace: quickPace(), now: { now })
}

private func date(_ text: String) throws -> Date {
    try Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text)
}

private func page(_ number: Int) -> String { "https://gitlab.example/atelier/web/-/issues/\(number)" }

private func request(_ number: Int) throws -> URL {
    try url("https://gitlab.example/atelier/web/-/merge_requests/\(number)")
}

/// What alex started in the made-up project.
private func mine(on server: FakeGitLab) throws -> [CloudAgent] {
    let name = "gitlab \(server.host)/atelier/web"
    let repository = Repository(host: server.host, project: "atelier/web")
    func bot(_ text: String, at time: String) throws -> CloudAgent.Message {
        try .init(text: text, author: "Bot GitLab", date: date(time))
    }
    func steps(_ steps: (CloudAgentStatus, String)...) throws -> [CloudAgent.Step] {
        try steps.map { try .init(status: $0.0, date: date($0.1)) }
    }
    return try [
        CloudAgent(
            id: .init(provider: name, key: "1830"), name: "Ajouter le reçu PDF", status: .queued,
            repository: repository, webURL: url(page(1830)), updatedAt: date("2026-12-06T14:22:31.123Z"),
            history: steps((.queued, "2026-12-06T14:00:00.000Z")),
            labels: ["priorité::moyenne", "type::tâche", "projet::Facturation", "agent::start", "cloud-agent"],
            startedAt: date("2026-12-06T14:00:00.000Z")),
        CloudAgent(
            id: .init(provider: name, key: "1829"), name: "Tracer les remboursements", status: .finished,
            repository: repository, branch: "feat/1829-log", changeURL: request(319), webURL: url(page(1829)),
            lastMessage: bot("La trace des remboursements est prête à relire.", at: "2026-12-09T09:00:00.000Z"),
            updatedAt: date("2026-12-09T14:22:31.123Z"),
            history: steps(
                (.queued, "2026-12-07T09:00:00.000Z"), (.running, "2026-12-07T09:01:00.000Z"),
                (.finished, "2026-12-09T09:00:00.000Z")),
            labels: ["priorité::basse", "type::tâche", "projet::Paiements", "agent::done", "cloud-agent"],
            startedAt: date("2026-12-07T09:00:00.000Z")),
        CloudAgent(
            id: .init(provider: name, key: "1812"), name: "Aligner le récapitulatif mobile", status: .needsInput,
            repository: repository, branch: "1812-ticket", changeURL: request(314), webURL: url(page(1812)),
            lastMessage: bot(
                "Sur mobile, le récapitulatif dépasse sur deux lignes. Je garde le prix visible en "
                    + "permanence ou je le place sous les dates ?", at: "2026-12-04T10:00:00.000Z"),
            updatedAt: date("2026-12-04T14:22:31.123Z"),
            history: steps(
                (.queued, "2026-12-02T09:00:00.000Z"), (.running, "2026-12-02T09:05:00.000Z"),
                (.needsInput, "2026-12-04T10:00:00.000Z")),
            labels: [
                "priorité::haute", "type::bug", "projet::Réservations", "statut::en revue", "agent::needs_input",
                "cloud-agent",
            ],
            startedAt: date("2026-12-02T09:00:00.000Z")),
    ]
}

private func mergeRequestJSON(_ iid: Int, _ state: String, by author: String, created: String?) -> String {
    let created = created.map { #""created_at":"\#($0)","# } ?? ""
    return #"{"id":\#(iid),"iid":\#(iid),"title":"Essai","state":"\#(state)","source_branch":"b\#(iid)","#
        + #""target_branch":"main","author":{"id":1,"username":"\#(author)","name":"Essai"},\#(created)"#
        + #""updated_at":"2026-12-10T00:00:00Z","#
        + #""web_url":"https://gitlab.example/atelier/web/-/merge_requests/\#(iid)"}"#
}

private func addJSON(_ id: Int, _ label: String, by user: Int, at time: String) -> String {
    #"{"id":\#(id),"user":{"id":\#(user),"username":"u\#(user)","name":"Essai"},"created_at":"\#(time)","#
        + #""label":{"id":1,"name":"\#(label)"},"action":"add"}"#
}

/// Answers these paths with this JSON, and everything else as the project does.
private func answer(_ server: FakeGitLab, _ bodies: [String: String]) {
    server.answers { request in
        bodies.first { request.path.hasSuffix($0.key) }.map { .status(200, body: $0.value) } ?? .project
    }
}

private func kind(of error: CloudAgentError) -> String {
    switch error {
    case .notAllowed: "notAllowed"
    case .notFound: "notFound"
    case .unsupported: "unsupported"
    case .unreachable: "unreachable"
    case .tooManyRequests: "tooManyRequests"
    case .badAnswer: "badAnswer"
    }
}

@Suite(.timeLimit(.minutes(1))) struct GitLabLabelProviderTests {
    @Test(arguments: ["cloud-agent", nil] as [String?])
    func listsTheAgentsOfTheUserOnly(followLabel: String?) async throws {
        try await FakeGitLab.with(agents: true) { server in
            let agents = try await provider(server, followLabel: followLabel).list()
            let expected = try mine(on: server)
            #expect(agents == expected)
        }
    }

    @Test func readsNoCommentNorMergeRequestOfTheAgentsOfOthers() async throws {
        try await FakeGitLab.with(agents: true) { server in
            _ = try await provider(server).list()
            let paths = server.requests.map(\.path)
            func asked(_ iid: Int) -> Set<String> {
                Set(
                    paths.filter { $0.contains("/issues/\(iid)/") }.compactMap { $0.split(separator: "/").last }.map(
                        String.init))
            }
            #expect(asked(1812) == ["resource_label_events", "notes", "related_merge_requests"])
            // Started by jules, and by camille.
            #expect(asked(1844) == ["resource_label_events"])
            #expect(asked(1843) == ["resource_label_events"])
            #expect(!paths.contains { $0.contains("/issues/1789") })
        }
    }

    @Test(arguments: ["cloud-agent", nil] as [String?])
    func findsARunningAgentWhoseTriggerLabelIsGone(followLabel: String?) async throws {
        try await FakeGitLab.with(agents: true) { server in
            server.change(1812, to: ["labels": ["agent::working", "cloud-agent"]])
            let agents = try await provider(server, followLabel: followLabel).list()
            #expect(agents.first { $0.id.key == "1812" }?.status == .running)
        }
    }

    @Test(
        arguments: [
            ["agent::working", "agent::done", "cloud-agent"], ["agent::thinking", "cloud-agent"], ["cloud-agent"],
        ])
    func isUnknownWhenTheLabelsSayNothingClear(labels: [String]) async throws {
        try await FakeGitLab.with(agents: true) { server in
            server.change(1812, to: ["labels": labels])
            let agents = try await provider(server).list()
            #expect(agents.first { $0.id.key == "1812" }?.status == .unknown)
        }
    }

    @Test func silenceNeverChangesAStatus() async throws {
        try await FakeGitLab.with(agents: true) { server in
            let aYearLater = FakeGitLab.now.addingTimeInterval(365 * 86400)
            let agents = try await provider(server, now: aYearLater).list()
            // #1829 was closed too long ago to be read.
            #expect(agents.map(\.id.key) == ["1830", "1812"])
            #expect(agents.map(\.status) == [.queued, .needsInput])
        }
    }

    @Test func findsTheStartOfTheUserOnALaterPage() async throws {
        try await FakeGitLab.with(agents: true) { server in
            let first = "[" + addJSON(1, "agent::start", by: 12, at: "2026-12-05T09:00:00Z") + "]"
            let second = "[" + addJSON(2, "agent::start", by: 11, at: "2026-12-06T09:00:00Z") + "]"
            server.answers { request in
                guard request.path.hasSuffix("/1830/resource_label_events") else { return .project }
                return request.query["page"] == "1"
                    ? .status(200, headers: ["X-Next-Page": "2"], body: first) : .status(200, body: second)
            }
            let agents = try await provider(server).list()
            #expect(agents.map(\.id.key) == ["1830", "1829", "1812"])
        }
    }

    @Test func aSignedCommentIsOfTheBotAndOneThatCallsItIsNot() async throws {
        try await FakeGitLab.with(agents: true) { server in
            let person = #""author":{"id":11,"username":"alex","name":"Alex Laurent"},"system":false"#
            let notes =
                #"[{"id":2,"body":"@atelier-bot merci","created_at":"2026-12-06T16:00:00Z",\#(person)},"#
                + #"{"id":1,"body":"Prêt. atelier-bot","created_at":"2026-12-06T15:00:00Z",\#(person)}]"#
            answer(server, ["/1830/notes": notes])
            let agents = try await provider(server).list()
            #expect(agents.first?.lastMessage?.text == "Prêt. atelier-bot")
            #expect(agents.first?.lastMessage?.author == "Alex Laurent")
        }
    }

    /// Alex started the agent of #1812 on December 2 at 9.
    @Test(
        arguments: [
            // There before the agent.
            ([(297, "opened", "jules", "2026-11-05T10:00:00Z")], nil),
            ([(297, "opened", "atelier-bot", "2026-12-02T08:59:00Z")], nil),
            ([(297, "opened", "jules", nil)], nil),
            ([(320, "opened", "jules", "2026-12-02T09:00:00Z")], 320),
            // The one of the bot first.
            (
                [
                    (314, "merged", "atelier-bot", "2026-12-03T10:00:00Z"),
                    (320, "opened", "jules", "2026-12-05T10:00:00Z"),
                ], 314
            ),
            (
                [
                    (297, "opened", "atelier-bot", "2026-11-05T10:00:00Z"),
                    (320, "merged", "jules", "2026-12-05T10:00:00Z"),
                ], 320
            ),
            // Then opened, then merged, then the newest.
            (
                [(320, "merged", "jules", "2026-12-05T10:00:00Z"), (321, "opened", "jules", "2026-12-04T10:00:00Z")],
                321
            ),
            (
                [(322, "closed", "jules", "2026-12-06T10:00:00Z"), (320, "merged", "jules", "2026-12-03T10:00:00Z")],
                320
            ),
            (
                [(323, "opened", "jules", "2026-12-05T10:00:00Z"), (321, "opened", "jules", "2026-12-03T10:00:00Z")],
                323
            ),
        ] as [([(Int, String, String, String?)], Int?)])
    func choosesTheMergeRequestOfTheAgent(requests: [(Int, String, String, String?)], chosen: Int?) async throws {
        try await FakeGitLab.with(agents: true) { server in
            let body = requests.map { mergeRequestJSON($0.0, $0.1, by: $0.2, created: $0.3) }.joined(separator: ",")
            answer(server, ["/1812/related_merge_requests": "[\(body)]"])
            let agent = try #require(await provider(server).list().first { $0.id.key == "1812" })
            #expect(try agent.changeURL == chosen.map(request))
            #expect(agent.branch == chosen.map { "b\($0)" })
        }
    }

    @Test func countsTheMergeRequestsFromTheFirstStartOfAnyone() async throws {
        try await FakeGitLab.with(agents: true) { server in
            let events = [
                addJSON(1, "agent::start", by: 12, at: "2026-12-01T09:00:00Z"),
                addJSON(2, "agent::start", by: 11, at: "2026-12-05T09:00:00Z"),
            ].joined(separator: ",")
            let early = mergeRequestJSON(330, "opened", by: "atelier-bot", created: "2026-12-03T09:00:00Z")
            answer(
                server,
                ["/1812/resource_label_events": "[\(events)]", "/1812/related_merge_requests": "[\(early)]"])
            let agent = try #require(await provider(server).list().first { $0.id.key == "1812" })
            #expect(try agent.changeURL == request(330))
        }
    }

    @Test func listsAProjectThatDoesNotShowItsMergeRequests() async throws {
        try await FakeGitLab.with(agents: true) { server in
            server.answers { $0.path.hasSuffix("/related_merge_requests") ? .status(403) : .project }
            let agents = try await provider(server).list()
            #expect(agents.map(\.id.key) == ["1830", "1829", "1812"])
            #expect(agents.allSatisfy { $0.changeURL == nil && $0.branch == nil })
        }
    }

    @Test(
        arguments: [
            (.status(401), "notAllowed"), (.status(403), "notAllowed"), (.status(404), "notFound"),
            (.failure(.notConnectedToInternet), "unreachable"), (.failure(.cannotConnectToHost), "unreachable"),
            (.failure(.serverCertificateUntrusted), "unreachable"), (.status(429), "tooManyRequests"),
            (.status(500), "badAnswer"), (.status(302), "badAnswer"), (.status(200, body: "<html>"), "badAnswer"),
        ] as [(FakeGitLab.Answer, String)])
    func saysWhyGitLabCouldNotBeRead(answer: FakeGitLab.Answer, expected: String) async throws {
        try await FakeGitLab.with(agents: true) { server in
            server.answers { _ in answer }
            let error = try await #require(throws: CloudAgentError.self) { try await provider(server).list() }
            #expect(kind(of: error) == expected)
        }
    }

    @Test func oneIssueThatCannotBeReadFailsTheList() async throws {
        try await FakeGitLab.with(agents: true) { server in
            server.answers { $0.path.hasSuffix("/1829/resource_label_events") ? .status(500) : .project }
            let error = try await #require(throws: CloudAgentError.self) { try await provider(server).list() }
            #expect(kind(of: error) == "badAnswer")
        }
    }

    @Test func getsOneAgentOfTheUser() async throws {
        try await FakeGitLab.with(agents: true) { server in
            let expected = try #require(mine(on: server).last)
            #expect(try await provider(server).get(expected.id) == expected)
        }
    }

    @Test func datesTheStartByTheLastOneOfTheUser() async throws {
        try await FakeGitLab.with(agents: true) { server in
            let events = [
                addJSON(1, "agent::start", by: 11, at: "2026-12-01T09:00:00Z"),
                addJSON(2, "agent::start", by: 11, at: "2026-12-03T09:00:00Z"),
                addJSON(3, "agent::start", by: 12, at: "2026-12-05T09:00:00Z"),
            ].joined(separator: ",")
            answer(server, ["/1812/resource_label_events": "[\(events)]"])
            let agent = try #require(await provider(server).list().first { $0.id.key == "1812" })
            #expect(try agent.startedAt == date("2026-12-03T09:00:00.000Z"))
        }
    }

    /// A comment that is edited does not mark its issue as updated.
    @Test func keepsWhatItReadAgainForTheNextList() async throws {
        try await FakeGitLab.with(agents: true) { server in
            let provider = try provider(server)
            let before = try #require(try await provider.list().first { $0.id.key == "1812" })
            let bot = #""author":{"id":99,"username":"atelier-bot","name":"Bot GitLab"},"system":false"#
            answer(
                server, ["/1812/notes": #"[{"id":9002,"body":"Corrigé.","created_at":"2026-12-04T10:00:00Z",\#(bot)}]"#]
            )
            let unseen = try await provider.list().first { $0.id.key == "1812" }
            #expect(unseen?.lastMessage == before.lastMessage)
            #expect(try await provider.get(before.id).lastMessage?.text == "Corrigé.")
            let after = try await provider.list().first { $0.id.key == "1812" }
            #expect(after?.lastMessage?.text == "Corrigé.")
        }
    }

    /// Started by jules, not there, not a number.
    @Test(arguments: ["1844", "9999", "abc"])
    func doesNotGetWhatIsNotAnAgentOfTheUser(key: String) async throws {
        try await FakeGitLab.with(agents: true) { server in
            let provider = try provider(server)
            await #expect(throws: CloudAgentError.notFound) {
                try await provider.get(.init(provider: provider.name, key: key))
            }
        }
    }

    @Test func neitherStartsNorAnswersAnAgentYet() async throws {
        try await FakeGitLab.with(agents: true) { server in
            let provider = try provider(server)
            let repository = Repository(host: server.host, project: "atelier/web")
            await #expect(throws: CloudAgentError.unsupported("starting an agent")) {
                try await provider.launch(.init(repository: repository, work: .issue(1830)))
            }
            await #expect(throws: CloudAgentError.unsupported("answering an agent")) {
                try await provider.followUp(.init(provider: provider.name, key: "1812"), message: "Oui")
            }
            #expect(server.requests.isEmpty)
        }
    }

    @Test func followsAnAgentFromRunningToFinished() async throws {
        try await FakeGitLab.with(agents: true) { server in
            server.change(1812, to: ["labels": ["agent::working", "cloud-agent"]])
            var events = try provider(server).events().makeAsyncIterator()
            let running = try #require(await events.next()?.agents)
            #expect(running.first { $0.id.key == "1812" }?.status == .running)
            server.change(1812, to: ["labels": ["agent::done", "cloud-agent"]])
            // The polls made before the change still give it as running.
            var agents = running
            while agents == running { agents = try #require(await events.next()?.agents) }
            #expect(agents.first { $0.id.key == "1812" }?.status == .finished)
        }
    }

    @Test func sendsTheTokenWithEveryRequestAndOnlyReads() async throws {
        try await FakeGitLab.with(agents: true) { server in
            _ = try await provider(server).list()
            #expect(!server.requests.isEmpty)
            #expect(server.requests.allSatisfy { $0.method == "GET" && $0.body.isEmpty })
            #expect(server.requests.allSatisfy { $0.headers["PRIVATE-TOKEN"] == FakeGitLab.secret })
        }
    }
}
