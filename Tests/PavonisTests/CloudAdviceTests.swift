import CloudAgents
import FakeGitLab
import FakeServer
import Foundation
import GitLab
import HerdrCore
import Synchronization
import Testing

@testable import Pavonis

/// What the window says of each problem of a cloud agent: the cases of board 19, on the fake servers.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct CloudAdviceTests {
    private let space = Space(id: "one", name: "Atelier", folder: "/tmp")
    private let cursor = FakeCursor()
    private let clock = ManualClock()

    // MARK: A made-up window

    /// The entry of the settings for a repository whose agents are started by labels.
    private func labelled(_ server: FakeGitLab, _ project: String = "atelier/web") -> [String: Any] {
        [
            "host": server.host, "project": project, "triggerLabel": "agent::start", "followLabel": "cloud-agent",
            "botMarker": "atelier-bot",
            "statuses": ["agent::working": "running", "agent::done": "finished", "agent::needs_input": "needsInput"],
        ]
    }

    private func byCursor(_ project: String) -> [String: Any] {
        ["host": "forge.test", "project": project, "cursor": [:] as [String: Any]]
    }

    private func json(_ entries: [[String: Any]]) throws -> Data {
        try JSONSerialization.data(withJSONObject: entries)
    }

    nonisolated private static func date(_ elapsed: Duration) -> Date {
        FakeGitLab.now.addingTimeInterval(Double(elapsed.components.seconds))
    }

    /// The model with the made-up project in space "one", once a settings file with this content was followed. Nil for
    /// a file that is not there.
    private func following(
        _ server: FakeGitLab, _ content: Data?, tokens: (any TokenStore)? = nil, keys: FakeTokens? = nil,
        allowsWriting: Bool = true, _ body: (AppModel, CloudFollowing) async throws -> Void
    ) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "cloud.json")
        try content?.write(to: file)
        // Each fake server has a session of its own: this one sends each request to the server that it names.
        let session = cursor.server.session
        let tickets = SpaceTickets(
            files: GitLabFiles(folder: folder), tokens: FakeTokens([server.host: try server.token]), session: session,
            now: { FakeGitLab.now })
        try await tickets.save(
            ProjectSettings(project: server.project, allowsWriting: allowsWriting), token: nil, for: space.id)
        try await eventually("the tickets") { tickets.entries[space.id]?.reading == .done }
        let clock = clock
        let cloud = CloudFollowing(
            file: file, tokens: try tokens ?? FakeTokens([server.host: server.token]),
            keys: try keys ?? FakeTokens([self.cursor.server.host: try #require(GitLabToken(FakeCursor.key))]),
            cursor: self.cursor.server.baseURL, session: session, pace: PollingPace(clock: clock),
            now: { Self.date(clock.now.elapsed) })
        let model = AppModel(tickets: tickets, cloud: cloud, metal: false)
        #expect(cloud.advice == nil && model.cloudGap(for: space) == nil, "nothing is missing before it is read")
        let follow = Task { await cloud.follow() }
        defer { follow.cancel() }
        try await eventually("followed") {
            cloud.hasReadSettings && cloud.sources.allSatisfy { $0.answeredAt != nil || $0.problem != nil }
        }
        try await body(model, cloud)
    }

    private func eventually(_ what: Testing.Comment, _ isTrue: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !isTrue() {
            try #require(ContinuousClock.now < deadline, what)
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    private func agent(_ cloud: CloudFollowing, _ key: String) throws -> CloudAgent {
        try #require(cloud.sources.flatMap(\.agents).first { $0.id.key == key })
    }

    private func advice(_ cloud: CloudFollowing, of key: String) throws -> CloudAdvice? {
        let agent = try agent(cloud, key)
        return try #require(cloud.source(of: agent.id)).advice(for: agent)
    }

    private func silentBot(_ trigger: String = "agent::start") -> CloudAdvice {
        CloudAdvice(
            happens: "Le bot n’a pas encore pris ta demande.",
            todo: "Le label \(trigger) est posé, et l’agent reste en file tant que le bot ne le prend pas. "
                + "S’il ne vient pas, vérifie que le bot du projet fonctionne.", isProblem: false)
    }

    // MARK: The cases of the board

    @Test func anAgentStartedFromATicketSaysThatTheBotHasNotAnswered() async throws {
        try await FakeGitLab.with(writes: true, agents: true) { server in
            try await following(server, json([labelled(server)])) { model, cloud in
                #expect(model.cloudGap(for: space) == nil && cloud.advice == nil)
                #expect(model.cloudSources(for: space).map(\.advice) == [nil])
                let issue = try #require(model.tickets.entries[space.id]?.tickets?.issues.first { $0.iid == 1842 })
                try await model.startCloudAgent(on: issue, with: .gitLab, saying: "", in: space, isConfirmed: true)
                #expect(try advice(cloud, of: "1842") == silentBot())
                #expect(model.page == .cloud(try agent(cloud, "1842").id))
            }
        }
    }

    @Test func withoutAnAgentOfTheUserTheSectionSaysHowToStartOne() async throws {
        try await FakeGitLab.with(agents: true) { server in
            server.answers { $0.path.hasSuffix("/issues") ? .status(200, body: "[]") : .project }
            try await following(server, json([labelled(server)])) { _, cloud in
                #expect(cloud.sources.map(\.advice) == [nil])
                #expect(
                    cloud.advice
                        == CloudAdvice(
                            happens: "Aucun agent lancé par toi.", todo: "Ouvre un ticket, puis « Lancer un agent ».",
                            isProblem: false))
            }
        }
    }

    @Test func withoutAGitLabTokenOrACursorKeyEachSourceSaysWhatItNeeds() async throws {
        try await FakeGitLab.with(agents: true) { server in
            let content = try json([labelled(server), byCursor("atelier/search")])
            try await following(server, content, tokens: FakeTokens(), keys: FakeTokens()) { _, cloud in
                let repositories = cloud.sources.map(\.repository)
                #expect(
                    cloud.sources.map(\.advice) == [
                        CloudAdvice(
                            happens: "Aucun token GitLab pour \(server.host).",
                            todo: "Sans lui, les tickets restent en lecture seule et aucun agent n’est suivi. "
                                + "Ajoute-le dans les réglages.", action: .settings(repositories.first)),
                        CloudAdvice(
                            happens: "Aucune clé Cursor.",
                            todo: "Sans elle, Pavonis ne peut ni lancer ni suivre d’agent. "
                                + "Ajoute-la dans les réglages.", action: .settings(repositories.last)),
                    ])
                #expect(cloud.sources.allSatisfy { $0.problem?.blocksStarting == true })
                #expect(cloud.advice == nil, "the lines of the sources say it")
            }
        }
    }

    @Test func withoutARepositoryTheSectionAsksForAProvider() async throws {
        try await FakeGitLab.with(agents: true) { server in
            for content in [try json([]), nil] {
                try await following(server, content) { model, cloud in
                    let said = try #require(cloud.advice)
                    #expect(
                        said
                            == CloudAdvice(
                                happens: "Aucun dépôt configuré.",
                                todo: "Active un fournisseur pour suivre des agents cloud.", action: .settings(nil),
                                isProblem: false))
                    model.act(on: try #require(said.action))
                    #expect(model.page == .cloudSettings)
                }
            }
        }
    }

    @Test func aForgeThatStopsAnsweringKeepsItsAgentsAndSaysOfWhen() async throws {
        try await FakeGitLab.with(agents: true) { server in
            try await following(server, json([labelled(server)])) { _, cloud in
                let known = cloud.sources.first?.agents
                server.answers { _ in .failure(.notConnectedToInternet) }
                try await clock.sleeping { $0 == [.seconds(60)] }
                clock.advance(by: .seconds(60))
                try await eventually("lost") { cloud.sources.first?.problem != nil }
                let source = try #require(cloud.sources.first)
                #expect(source.agents == known && known?.count == 3)
                let lost = CloudAdvice(
                    happens: "GitLab ne répond pas.",
                    todo:
                        "Le dernier état connu de ses agents reste affiché : \(FakeGitLab.now.dayAndTime). Pavonis réessaie tout seul.",
                    action: .retry)
                #expect(source.advice == lost)
                // What is wrong with the forge comes before the status that it gave.
                #expect(try advice(cloud, of: "1830") == lost)
                #expect(source.problem?.blocksStarting == false && cloud.advice == nil)
            }
        }
    }

    @Test func aSilentBotChangesNothingHoursLater() async throws {
        try await FakeGitLab.with(agents: true) { server in
            try await following(server, json([labelled(server)])) { _, cloud in
                let before = try advice(cloud, of: "1830")
                #expect(before == silentBot())
                try await clock.sleeping { $0 == [.seconds(60)] }
                clock.advance(by: .seconds(6 * 3600))
                try await eventually("asked again") { cloud.sources.first?.answeredAt == Self.date(.seconds(6 * 3600)) }
                #expect(try agent(cloud, "1830").status == .queued)
                #expect(try advice(cloud, of: "1830") == before)
            }
        }
    }

    @Test func aFinishedRunOfCursorMayHaveAQuestion() async throws {
        cursor.add("a1", "FINISHED", in: "https://forge.test/atelier/search", result: "Which currency?")
        try await FakeGitLab.with(agents: true) { server in
            try await following(server, json([byCursor("atelier/search")])) { _, cloud in
                let said = try advice(cloud, of: "a1")
                #expect(
                    said
                        == CloudAdvice(
                            happens: "Le run est terminé.",
                            todo: "Cursor ne dit jamais qu’un agent attend une réponse : lis son dernier message, "
                                + "il pose peut-être une question.", isProblem: false))
                #expect(cloud.advice == nil)
            }
        }
    }

    // MARK: Statuses and problems

    private func source(_ service: CloudService) -> CloudFollowing.Source {
        CloudFollowing.Source(
            repository: Repository(host: "gitlab.example", project: "atelier/web"),
            start: service == .gitLab ? .labels(trigger: "agent::start", follow: nil) : .cursor(CursorConfig()))
    }

    private func agent(of service: CloudService, _ status: CloudAgentStatus) throws -> CloudAgent {
        CloudAgent(
            id: .init(provider: service == .cursor ? CursorProvider.name : "gitlab", key: "1812"), name: "Aligner",
            status: status, repository: source(service).repository,
            webURL: try #require(URL(string: "https://gitlab.example")), lastMessage: .init(text: "Bloqué."),
            updatedAt: .now, labels: ["agent::start"])
    }

    @Test func eachStatusSaysWhatThereIsToDoOrNothing() throws {
        func said(_ service: CloudService) throws -> [CloudAdvice?] {
            try CloudAgentStatus.allCases.map { source(service).advice(for: try agent(of: service, $0)) }
        }
        let failed = "L’agent s’est arrêté sur une erreur."
        let cancelled = "L’agent a été annulé."
        let unknown = "Pavonis ne sait pas où en est cet agent."
        let gitLab = try said(.gitLab)
        #expect(
            gitLab == [
                silentBot(), nil, nil, nil,
                CloudAdvice(happens: failed, todo: "Lis son dernier commentaire, puis relance-le depuis son ticket."),
                CloudAdvice(
                    happens: cancelled, todo: "Relance-le depuis son ticket si le travail reste à faire.",
                    isProblem: false),
                CloudAdvice(
                    happens: unknown,
                    todo: "Les labels du ticket ne correspondent à aucun statut, ou se contredisent. "
                        + "Vérifie-les dans les réglages.", action: .settings(source(.gitLab).repository)),
            ])
        let ofCursor = try said(.cursor)
        #expect(ofCursor.map { $0 != nil } == [false, false, true, false, true, true, true])
        #expect(
            Array(ofCursor.suffix(3)) == [
                CloudAdvice(happens: failed, todo: "Lis son dernier message, puis écris-lui pour le relancer."),
                CloudAdvice(
                    happens: cancelled, todo: "Écris-lui pour le relancer si le travail reste à faire.",
                    isProblem: false),
                CloudAdvice(happens: unknown, todo: "Cursor ne donne pas son état. Ouvre l’agent dans Cursor."),
            ])
        // There is nothing to read of an agent that wrote nothing.
        for (service, todo) in [
            (CloudService.gitLab, "Relance-le depuis son ticket."), (.cursor, "Écris-lui pour le relancer."),
        ] {
            var silent = try agent(of: service, .error)
            silent.lastMessage = nil
            #expect(source(service).advice(for: silent)?.todo == todo)
        }
        // Once the bot has the agent, its label is gone.
        var taken = try agent(of: .gitLab, .queued)
        taken.labels = ["agent::queued"]
        #expect(source(.gitLab).advice(for: taken) == nil)
    }

    @Test func eachProblemSaysWhatToDoAndWhetherSomethingCanStillStart() throws {
        let problems: [CloudFollowing.Problem] = [
            .keychain, .provider(.notAllowed), .provider(.notFound), .provider(.unreachable("")),
            .provider(.badAnswer("")),
        ]
        var gitLab = source(.gitLab)
        let said = try problems.map { problem in
            gitLab.problem = problem
            return try #require(gitLab.advice)
        }
        #expect(
            said.map(\.happens) == [
                "macOS n’a pas laissé Pavonis lire le Trousseau.", "GitLab refuse le token.",
                "GitLab ne trouve pas atelier/web.", "GitLab ne répond pas.",
                "GitLab a donné une réponse inattendue.",
            ])
        #expect(
            said.map(\.todo) == [
                "Réessaie, puis choisis « Toujours autoriser ».",
                "Il a peut-être expiré, ou n’a pas le droit « read_api ». Remplace-le dans les réglages.",
                "Vérifie son chemin dans les réglages, et que ton token y a accès.",
                "Vérifie ta connexion. Pavonis réessaie tout seul.",
                "Pavonis réessaie tout seul. Si cela dure, vérifie l’hôte dans les réglages.",
            ])
        let settings = CloudAdvice.Action.settings(gitLab.repository)
        #expect(said.map(\.action) == [.retry, settings, settings, .retry, settings])
        #expect(said.allSatisfy { $0.isProblem })
        #expect(problems.map(\.blocksStarting) == [true, true, true, false, false])

        var ofCursor = source(.cursor)
        ofCursor.problem = .provider(.notAllowed)
        #expect(ofCursor.advice?.happens == "Cursor refuse la clé.")
        #expect(ofCursor.advice?.todo == "Elle a peut-être été supprimée. Remplace-la dans les réglages.")
        ofCursor.problem = .provider(.notFound)
        #expect(ofCursor.advice?.todo == "Vérifie son chemin dans les réglages, et que ta clé y a accès.")
    }

    @Test func aRateLimitSaysWhenPavonisAsksAgainUnlessItsDateMeansNothing() {
        var source = source(.gitLab)
        let until = Date.now.addingTimeInterval(120)
        let dates: [(Date?, String)] = [
            (until, "à \(until.clockTime)"), (Date(timeIntervalSince1970: 1e300), "dans quelques minutes"),
            (nil, "dans quelques minutes"),
        ]
        for (date, when) in dates {
            source.problem = .provider(.tooManyRequests(until: date))
            #expect(
                source.advice
                    == CloudAdvice(happens: "GitLab demande d’attendre.", todo: "Pavonis réessaiera \(when)."))
            #expect(source.problem?.blocksStarting == false)
        }
    }

    /// Closed until it is unlocked, as when the user refuses the question of macOS.
    private final class LockedTokens: TokenStore {
        private let isLocked = Mutex(true)
        private let tokens: FakeTokens

        init(_ tokens: FakeTokens) { self.tokens = tokens }

        func unlock() { isLocked.withLock { $0 = false } }

        func token(for host: String) throws(GitLabProblem) -> GitLabToken? {
            if isLocked.withLock({ $0 }) { throw .keychain(-128) }
            return try tokens.token(for: host)
        }
        func hasToken(for host: String) -> Bool { tokens.hasToken(for: host) }
        func save(_ token: GitLabToken, for host: String) throws(GitLabProblem) {
            try tokens.save(token, for: host)
        }
        func remove(for host: String) throws(GitLabProblem) { try tokens.remove(for: host) }
    }

    @Test func retryingAfterAClosedKeychainReadsTheAgents() async throws {
        try await FakeGitLab.with(agents: true) { server in
            let tokens = LockedTokens(FakeTokens([server.host: try server.token]))
            try await following(server, json([labelled(server)]), tokens: tokens) { model, cloud in
                let said = try #require(cloud.sources.first?.advice)
                #expect(said.action == .retry && cloud.sources.first?.agents == [])
                tokens.unlock()
                let edition = cloud.edition
                model.act(on: .retry)
                #expect(cloud.edition == edition + 1)
                // What the app does at each new edition.
                let again = Task { await cloud.follow() }
                defer { again.cancel() }
                try await eventually("read") { cloud.sources.first?.agents.count == 3 }
                #expect(cloud.sources.first?.advice == nil)
            }
        }
    }

    // MARK: From a ticket

    @Test func theSheetSaysWhyItOffersNoCloudOrNoGitLab() async throws {
        try await FakeGitLab.with(agents: true) { server in
            let configured = try json([labelled(server)])
            try await following(server, configured, allowsWriting: false) { model, _ in
                #expect(model.cloudSources(for: space) == [])
                #expect(
                    model.cloudGap(for: space)
                        == CloudAdvice(
                            happens: "« Via GitLab » n’est pas proposé.",
                            todo: "Autorise les changements dans « Projet GitLab… », dans le menu de l’espace.",
                            isProblem: false))
                #expect(model.cloudGap(for: Space(id: "other", name: "Autre", folder: "/tmp")) == nil)
            }

            try await following(server, json([byCursor("atelier/search")])) { model, _ in
                let gap = try #require(model.cloudGap(for: space))
                let repository = Repository(host: server.host, project: "atelier/web")
                #expect(
                    gap
                        == CloudAdvice(
                            happens: "atelier/web n’a pas d’agents cloud.",
                            todo: "Active un fournisseur dans les réglages pour en lancer depuis ce ticket.",
                            action: .settings(repository), isProblem: false))
                model.act(on: try #require(gap.action))
                #expect(model.page == .cloudSettings && model.cloudSettings.chosen == .repository(repository))
            }

            try await following(server, Data("{".utf8)) { model, cloud in
                let unreadable = CloudAdvice(
                    happens: "Réglages des agents cloud illisibles.",
                    todo: "Pavonis ne suit aucun agent. Ouvre les réglages pour trouver le fichier.",
                    action: .settings(nil))
                #expect(cloud.advice == unreadable && model.cloudGap(for: space) == unreadable)
            }
        }
    }
}
