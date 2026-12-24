import CloudAgents
import FakeGitLab
import FakeServer
import Foundation
import GitLab
import Testing

@testable import Pavonis

/// Following the cloud agents of the settings file, on the fake server and on a clock of the test.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct CloudFollowingTests {
    private let clock = ManualClock()

    private func settings(_ host: String, _ projects: [String] = ["atelier/web"]) throws -> String {
        let entries = projects.map { project -> [String: Any] in
            [
                "host": host, "project": project, "triggerLabel": "agent::start", "followLabel": "cloud-agent",
                "botMarker": "atelier-bot",
                "statuses": ["agent::working": "running", "agent::done": "finished"],
            ]
        }
        return String(decoding: try JSONSerialization.data(withJSONObject: entries), as: UTF8.self)
    }

    /// Runs `body` while a settings file with this text is followed, on the time of the clock.
    private func following(
        _ server: FakeGitLab, _ text: String, tokens: FakeTokens? = nil,
        _ body: (CloudFollowing) async throws -> Void
    ) async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data(text.utf8).write(to: file)
        let clock = clock
        let cloud = CloudFollowing(
            file: file, tokens: try tokens ?? FakeTokens([server.host: server.token]), session: server.session,
            pace: PollingPace(clock: clock), now: { Self.date(clock.now.elapsed) })
        let follow = Task { await cloud.follow() }
        do {
            try await body(cloud)
        } catch {
            follow.cancel()
            throw error
        }
        follow.cancel()
        await follow.value
        try await clock.sleeping { $0.isEmpty }
    }

    nonisolated private static func date(_ elapsed: Duration) -> Date {
        FakeGitLab.now.addingTimeInterval(Double(elapsed.components.seconds))
    }

    private func eventually(_ what: Testing.Comment, _ isTrue: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !isTrue() {
            try #require(ContinuousClock.now < deadline, what)
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    private func status(_ cloud: CloudFollowing, of key: String = "1812") -> CloudAgentStatus? {
        cloud.sources.first?.agents.first { $0.id.key == key }?.status
    }

    private func labels(_ status: String) -> [String: any Sendable] {
        ["labels": ["agent::\(status)", "cloud-agent"]]
    }

    @Test func anAgentGoesFromRunningToFinishedByItself() async throws {
        try await FakeGitLab.with(agents: true) { server in
            server.change(1812, to: labels("working"))
            try await following(server, settings(server.host)) { cloud in
                try await eventually("running") { status(cloud) == .running }
                #expect(cloud.sources.first?.answeredAt == FakeGitLab.now)
                server.change(1812, to: labels("done"))
                try await clock.sleeping { $0 == [.seconds(60)] }
                clock.advance(by: .seconds(60))
                try await eventually("finished") { status(cloud) == .finished }
                #expect(cloud.sources.first?.answeredAt == Self.date(.seconds(60)))
            }
        }
    }

    @Test func aLostConnectionKeepsTheLastStatusAndItsTimeThenRecovers() async throws {
        try await FakeGitLab.with(agents: true) { server in
            server.change(1812, to: labels("working"))
            try await following(server, settings(server.host)) { cloud in
                try await eventually("running") { status(cloud) == .running }
                let known = cloud.sources.first?.agents
                server.answers { _ in .failure(.notConnectedToInternet) }
                try await clock.sleeping()
                clock.advance(by: .seconds(60))
                try await eventually("lost") { cloud.sources.first?.problem != nil }
                #expect(cloud.sources.first?.problem == .provider(.unreachable("no network")))
                #expect(cloud.sources.first?.agents == known)
                #expect(cloud.sources.first?.answeredAt == FakeGitLab.now)

                server.answers { _ in .project }
                try await clock.sleeping()
                clock.advance(by: .seconds(60))
                try await eventually("back") { cloud.sources.first?.problem == nil }
                #expect(cloud.sources.first?.answeredAt == Self.date(.seconds(120)))
                #expect(status(cloud) == .running)
            }
        }
    }

    @Test func aHiddenWindowAsksLessOften() async throws {
        try await FakeGitLab.with(agents: true) { server in
            try await following(server, settings(server.host)) { cloud in
                try await eventually("read") { status(cloud) != nil }
                try await clock.sleeping { $0 == [.seconds(60)] }
                cloud.setHidden(true)
                try await clock.sleeping { $0 == [.seconds(300)] }
                let mark = server.requests.count
                clock.advance(by: .seconds(299))
                #expect(clock.delays == [.seconds(1)] && server.requests.count == mark)
                clock.advance(by: .seconds(1))
                try await eventually("asked again") { server.requests.count > mark }
            }
        }
    }

    @Test func aTokenThatIsAddedIsPickedUp() async throws {
        try await FakeGitLab.with(agents: true) { server in
            let tokens = FakeTokens()
            try await following(server, settings(server.host), tokens: tokens) { cloud in
                try await eventually("no token") { cloud.sources.first?.problem == .noToken }
                #expect(server.requests.isEmpty)
                try await clock.sleeping { $0 == [.seconds(300)] }
                try tokens.save(server.token, for: server.host)
                clock.advance(by: .seconds(300))
                try await eventually("read") { status(cloud) != nil }
                #expect(cloud.sources.first?.problem == nil)
            }
        }
    }

    @Test func aRefusedTokenThatIsReplacedIsPickedUp() async throws {
        try await FakeGitLab.with(agents: true) { server in
            let tokens = FakeTokens([server.host: try #require(GitLabToken("refused"))])
            try await following(server, settings(server.host), tokens: tokens) { cloud in
                try await eventually("refused") { cloud.sources.first?.problem == .provider(.notAllowed) }
                // The provider with the old token asks no more.
                try await clock.sleeping { $0 == [.seconds(300)] }
                try tokens.save(server.token, for: server.host)
                clock.advance(by: .seconds(300))
                try await eventually("read") { status(cloud) != nil }
                #expect(cloud.sources.first?.problem == nil)
            }
        }
    }

    @Test func aClosedKeychainIsSaidAndNotTriedAgain() async throws {
        try await FakeGitLab.with(agents: true) { server in
            let tokens = FakeTokens(failing: .keychain(-128))
            try await following(server, settings(server.host), tokens: tokens) { cloud in
                try await eventually("closed") { cloud.sources.first?.problem == .keychain }
                #expect(clock.delays == [] && server.requests.isEmpty)
            }
        }
    }

    @Test func oneRepositoryThatFailsLeavesTheOtherAndARepeatedOneCountsOnce() async throws {
        try await FakeGitLab.with(agents: true) { server in
            let text = try settings(server.host, ["atelier/web", "atelier/inconnu", "atelier/web"])
            try await following(server, text) { cloud in
                try await eventually("both asked") {
                    cloud.sources.count == 2 && cloud.sources[0].answeredAt != nil && cloud.sources[1].problem != nil
                }
                #expect(cloud.sources.map(\.repository.project) == ["atelier/web", "atelier/inconnu"])
                #expect(cloud.sources[0].problem == nil && cloud.sources[0].agents.count == 3)
                #expect(cloud.sources[1].problem == .provider(.notFound) && cloud.sources[1].agents == [])
            }
        }
    }

    @Test func withoutASettingsFileNothingIsAsked() async throws {
        try await FakeGitLab.with(agents: true) { server in
            let missing = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString).json")
            for file in [missing, nil] {
                let cloud = CloudFollowing(
                    file: file, tokens: FakeTokens(), session: server.session, pace: PollingPace(clock: clock))
                // It returns by itself: there is nothing to wait for.
                await cloud.follow()
                #expect(cloud.sources == [] && !cloud.hasUnreadableSettings)
            }
            #expect(server.requests.isEmpty && clock.delays == [])
        }
    }

    @Test func settingsThatCannotBeReadAreSaid() async throws {
        try await FakeGitLab.with(agents: true) { server in
            try await following(server, "{") { cloud in
                try await eventually("said") { cloud.hasUnreadableSettings }
                #expect(cloud.sources == [] && server.requests.isEmpty)
            }
        }
    }

    @Test func thoseThatWaitForAnAnswerComeFirst() async throws {
        try await FakeGitLab.with(agents: true) { server in
            try await following(server, settings(server.host)) { cloud in
                // These settings do not know the label of a question, so that one says so itself.
                server.change(1812, to: labels("working"))
                try await eventually("read") { status(cloud) != nil }
                var source = try #require(cloud.sources.first)
                #expect(source.ordered.map(\.id.key) == source.agents.map(\.id.key))
                source.agents[2].status = .needsInput
                #expect(source.ordered.map(\.id.key) == ["1812", "1830", "1829"])
            }
        }
    }

    /// The page of an agent reads it again: an edited comment does not mark its issue as updated.
    @Test func readsOneAgentAgainAndKeepsWhatItRead() async throws {
        try await FakeGitLab.with(agents: true) { server in
            try await following(server, settings(server.host)) { cloud in
                try await eventually("read") { status(cloud) != nil }
                let id = try #require(cloud.sources.first?.agents.first { $0.id.key == "1812" }?.id)
                #expect(cloud.source(of: id)?.repository.project == "atelier/web")
                let read = cloud.agent(id)?.lastMessage?.text

                server.answers { $0.path.hasSuffix("/issues/1812") ? .status(500) : .project }
                await cloud.refresh(id)
                #expect(cloud.agent(id)?.lastMessage?.text == read && cloud.sources.first?.problem == nil)

                let bot = #""author":{"id":99,"username":"atelier-bot","name":"Bot GitLab"},"system":false"#
                let note = #"[{"id":9002,"body":"Corrigé.","created_at":"2026-12-04T10:00:00Z",\#(bot)}]"#
                server.answers { $0.path.hasSuffix("/1812/notes") ? .status(200, body: note) : .project }
                await cloud.refresh(id)
                #expect(cloud.agent(id)?.lastMessage?.text == "Corrigé.")
                #expect(cloud.sources.first?.agents.count == 3)

                // The next poll does not bring the older one back.
                let mark = server.requests.count
                try await clock.sleeping { $0 == [.seconds(60)] }
                clock.advance(by: .seconds(60))
                try await eventually("polled") { cloud.sources.first?.answeredAt == Self.date(.seconds(60)) }
                #expect(server.requests.count > mark)
                #expect(cloud.agent(id)?.lastMessage?.text == "Corrigé.")
            }
        }
    }

    @Test func theSectionSaysHowRecentItsAgentsAre() throws {
        let time = try #require(Calendar.current.date(bySettingHour: 14, minute: 6, second: 0, of: .now))
        var source = CloudFollowing.Source(
            repository: Repository(host: "gitlab.example", project: "atelier/web"),
            start: .labels(trigger: "agent::start", follow: nil))
        #expect(source.line == "GitLab · périodique · lecture…")
        source.answeredAt = time
        #expect(source.line == "GitLab · périodique · 14 h 06")
        #expect(source.pageLine == "Suivi GitLab · périodique")
        #expect(source.help == "gitlab.example/atelier/web")

        let words: [(CloudFollowing.Problem, String)] = [
            (.noToken, "aucun token"), (.keychain, "Trousseau fermé"), (.provider(.notAllowed), "accès refusé"),
            (.provider(.notFound), "projet introuvable"), (.provider(.unreachable("")), "injoignable"),
            (.provider(.tooManyRequests(until: nil)), "trop de demandes"),
            (.provider(.badAnswer("")), "réponse inattendue"),
        ]
        for (problem, word) in words {
            source.problem = problem
            #expect(source.line == "GitLab · \(word) · état de 14 h 06")
        }
        #expect(source.pageLine == source.line)
        source.answeredAt = nil
        #expect(source.line == "GitLab · réponse inattendue")

        let until = Date.now.addingTimeInterval(120)
        source.problem = .provider(.tooManyRequests(until: until))
        #expect(source.help == "gitlab.example/atelier/web\nGitLab demande d’attendre jusqu’à \(until.clockTime).")
        source.problem = .provider(.tooManyRequests(until: Date(timeIntervalSince1970: 1e300)))
        #expect(source.help == "gitlab.example/atelier/web")
    }

    private func agent(
        lastMessage: CloudAgent.Message? = nil, changeURL: String? = nil, history: [CloudAgent.Step] = [],
        startedAt: Date? = nil
    ) throws -> CloudAgent {
        CloudAgent(
            id: .init(provider: "p", key: "1812"), name: "Aligner le récapitulatif", status: .needsInput,
            repository: Repository(host: "gitlab.example", project: "atelier/web"),
            changeURL: changeURL.flatMap(URL.init),
            webURL: try #require(URL(string: "https://gitlab.example/atelier/web/-/issues/1812")),
            lastMessage: lastMessage, updatedAt: .now, history: history, startedAt: startedAt)
    }

    @Test func thePageSaysWhatItKnowsOfItsAgent() throws {
        let silent = try agent()
        #expect(silent.messageTitle == "Dernier commentaire" && silent.changeTitle == nil && silent.triggerLine == nil)
        #expect(silent.historyDays == [])
        #expect(silent.projectPage.absoluteString == "https://gitlab.example/atelier/web")

        let said = try agent(
            lastMessage: .init(text: "Oui ?", author: "Bot GitLab"),
            changeURL: "https://gitlab.example/atelier/web/-/merge_requests/314")
        #expect(said.messageTitle == "Dernier commentaire · Bot GitLab")
        #expect(said.changeTitle == "Merge request !314")
        #expect(try agent(changeURL: "https://gitlab.example/atelier/web").changeTitle == nil)

        let today = try #require(Calendar.current.date(bySettingHour: 13, minute: 46, second: 0, of: .now))
        #expect(try agent(startedAt: today).triggerLine == "Label déclencheur posé par moi à 13\u{a0}h\u{a0}46.")
        let past = try #require(
            Calendar.current.date(from: DateComponents(year: 2025, month: 12, day: 2, hour: 10)))
        #expect(
            try agent(startedAt: past).triggerLine
                == "Label déclencheur posé par moi le 2\u{a0}déc.\u{a0}à\u{a0}10\u{a0}h\u{a0}00.")
    }

    @Test func theHistoryIsGroupedByDay() throws {
        func time(_ day: Int, _ hour: Int) throws -> Date {
            try #require(Calendar.current.date(from: DateComponents(year: 2025, month: 12, day: day, hour: hour)))
        }
        let today = try #require(Calendar.current.date(bySettingHour: 13, minute: 46, second: 0, of: .now))
        let history: [CloudAgent.Step] = try [
            .init(status: .queued, date: time(2, 9)), .init(status: .running, date: time(2, 10)),
            .init(status: .needsInput, date: time(4, 10)), .init(status: .running, date: today),
        ]
        let days = try agent(history: history).historyDays
        #expect(days.map(\.caption) == ["2 déc. · heure locale", "4 déc.", "Aujourd’hui"])
        #expect(days.map(\.steps) == [Array(history[0...1]), [history[2]], [history[3]]])
        #expect(try agent(history: [history[3]]).historyDays.map(\.caption) == ["Aujourd’hui · heure locale"])
    }

    @Test func aRowIsReadAsItsNumberTitleAndStatus() throws {
        #expect(
            CloudAgentStatus.allCases.map(\.rowWords) == [
                "En file", "En cours", "Terminé", "Répondre", "Erreur", "Annulé", "Inconnu",
            ])
        #expect(
            CloudAgentStatus.allCases.map(\.words) == [
                "En file", "En cours", "Terminé", "Réponse attendue", "Erreur", "Annulé", "Inconnu",
            ])
        let agent = CloudAgent(
            id: .init(provider: "p", key: "1812"), name: "Aligner le récapitulatif", status: .needsInput,
            repository: Repository(host: "gitlab.example", project: "atelier/web"),
            webURL: try #require(URL(string: "https://gitlab.example")), updatedAt: .now)
        #expect(agent.spoken == "#1812, Aligner le récapitulatif, Réponse attendue")
    }
}
