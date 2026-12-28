import FakeGitLab
import Foundation
import GitLab
import HerdrCore
import Testing

@testable import Pavonis

/// Adding, reading, keeping and refreshing the project of a space, on the fake server.
@MainActor
@Suite struct SpaceTicketsTests {
    private func withFiles(_ body: (FakeGitLab, GitLabFiles) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try await FakeGitLab.with { try await body($0, GitLabFiles(folder: folder)) }
    }

    private func tickets(
        _ server: FakeGitLab, _ files: GitLabFiles?, _ tokens: FakeTokens, now: Date = FakeGitLab.now
    ) -> SpaceTickets {
        SpaceTickets(files: files, tokens: tokens, session: server.session, now: { now })
    }

    /// The reading it waits for ends.
    private func ended(_ tickets: SpaceTickets, _ space: String = "one") async throws -> SpaceTickets.Entry {
        let deadline = ContinuousClock.now + .seconds(10)
        while [.running, .notYet].contains(tickets.entries[space]?.reading) {
            try #require(ContinuousClock.now < deadline, "the reading does not end")
            try await Task.sleep(for: .milliseconds(5))
        }
        return try #require(tickets.entries[space])
    }

    /// Waits for what the comments of the open ticket become.
    private func opened(
        _ tickets: SpaceTickets, _ space: String = "one",
        until isThere: (SpaceTickets.Discussion) -> Bool = { $0.comments != nil || $0.problem != nil }
    ) async throws -> SpaceTickets.Discussion {
        let deadline = ContinuousClock.now + .seconds(10)
        while true {
            let entry = tickets.entries[space]
            if let ticket = entry?.path.last?.ticket.flatMap({ entry?.discussions[$0] }), isThere(ticket) {
                return ticket
            }
            try #require(ContinuousClock.now < deadline, "\(String(describing: entry?.discussions))")
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    /// A space with the made-up project, read.
    private func withRead(_ body: (FakeGitLab, SpaceTickets) async throws -> Void) async throws {
        try await withFiles { server, files in
            let all = tickets(server, files, FakeTokens([server.host: try server.token]))
            try await all.save(
                ProjectSettings(project: server.project, labels: FakeGitLab.rules), token: nil, for: "one")
            _ = try await ended(all)
            try await body(server, all)
        }
    }

    @Test func aTokenAddedForOneSpaceReadsTheOthersOfItsServerThatWaitedForIt() async throws {
        try await withFiles { server, files in
            let all = tickets(server, files, FakeTokens())
            let elsewhere = try GitLabProject(host: "forge.test", path: "atelier/api")
            for (space, project) in [("one", try server.project), ("two", try server.project), ("other", elsewhere)] {
                try await all.save(ProjectSettings(project: project), token: nil, for: space)
                #expect(try await ended(all, space).reading == .failed(.noToken))
            }
            try await all.save(ProjectSettings(project: server.project), token: server.token, for: "one")
            #expect(try await ended(all, "one").reading == .done)
            #expect(try await ended(all, "two").reading == .done)
            #expect(try await ended(all, "other").reading == .failed(.noToken), "the token is not for its server")
        }
    }

    private func path(_ tickets: SpaceTickets) -> [Int] { tickets.entries["one"]?.path.compactMap(\.ticket) ?? [] }

    @Test func ticketsOpenOverEachOtherAndCloseOneByOneOrAllAtOnce() async throws {
        try await withRead { server, tickets in
            tickets.open(9, in: "one")
            tickets.open(1842, in: "two")
            #expect(path(tickets) == [] && tickets.entries["one"]?.opened == nil)

            tickets.open(1842, in: "one")
            #expect(tickets.entries["one"]?.opened?.issue.iid == 1842)
            #expect(tickets.entries["one"]?.discussions[1842] == .init(), "being read")
            let read = try await opened(tickets).comments
            #expect(read?.items.map(\.id) == [901, 902])
            tickets.open(1842, in: "one")
            tickets.open(1843, in: "one")
            #expect(path(tickets) == [1842, 1843])
            let broken = try await opened(tickets).comments
            #expect(broken?.unreadable == 1)

            tickets.goBack("one")
            #expect(path(tickets) == [1842] && tickets.entries["one"]?.discussions[1842]?.comments?.items.count == 2)
            tickets.goBack("one")
            tickets.goBack("one")
            #expect(path(tickets) == [])
            tickets.open(1842, in: "one")
            tickets.open(1843, in: "one")
            tickets.closePages("one")
            #expect(path(tickets) == [])

            // Choosing a view in the sidebar shows it, also when it is the one that was already chosen.
            tickets.open(1842, in: "one")
            tickets.choose("one") { $0.layout = .board }
            #expect(path(tickets) == [] && tickets.entries["one"]?.view.layout == .board)
            tickets.open(1842, in: "one")
            tickets.choose("one") { $0.layout = .board }
            #expect(path(tickets) == [])
        }
    }

    @Test func aLinkToWhatTheListHasOpensItAndTheOthersAreGivenBack() async throws {
        try await withRead { _, tickets in
            let project = "https://gitlab.example/atelier/web"
            @MainActor func follow(_ address: String) throws -> String? {
                tickets.follow(try #require(URL(string: address)), in: "one")?.absoluteString
            }
            tickets.open(1843, in: "one")
            let ticket = try follow("\(project)/-/issues/1842")
            #expect(ticket == nil && path(tickets) == [1843, 1842])
            for other in ["\(project)/-/issues/9", "\(project)/-/merge_requests/9"] {
                let page = try follow(other)
                #expect(page == other, "not in the list")
            }
            let file = try follow("file:///etc/passwd")
            #expect(file == nil && path(tickets) == [1843, 1842])
            let request = try follow("\(project)/-/merge_requests/328")
            #expect(request == nil && tickets.entries["one"]?.openedRequest?.iid == 328)
        }
    }

    @Test func aNewReadingKeepsTheCommentsUntilItHasOthers() async throws {
        try await withRead { server, tickets in
            tickets.open(1842, in: "one")
            _ = try await opened(tickets)

            server.answers { $0.path.hasSuffix("/notes") ? .status(500) : .project }
            tickets.read("one")
            var ticket = try await opened(tickets) { $0.problem != nil }
            #expect(ticket.problem == .serverFailed(status: 500) && ticket.comments?.items.count == 2)

            server.answers { $0.path.hasSuffix("/notes") ? .held : .project }
            tickets.readComments(of: 1842, in: "one")
            ticket = try #require(tickets.entries["one"]?.discussions[1842])
            #expect(ticket.problem == nil && ticket.comments?.items.count == 2, "while it is read")
            _ = try await ended(tickets)
            let asked = server.requests.count { $0.path.hasSuffix("/notes") }
            #expect(asked >= 2)
            server.release()
            ticket = try await opened(tickets)
            #expect(ticket.problem == nil)
        }
    }

    @Test func aTicketThatIsGoneLeavesThePath() async throws {
        try await withRead { server, tickets in
            tickets.open(1842, in: "one")
            tickets.open(1831, in: "one")
            tickets.open(1842, in: "one")
            // Closed tickets are too old to be read.
            server.answers { request in
                request.query["state"] == "closed" ? .status(200, body: "[]") : .project
            }
            tickets.read("one")
            _ = try await ended(tickets)
            #expect(path(tickets) == [1842])

            // A failure changes nothing of what is open.
            server.answers { _ in .failure(.notConnectedToInternet) }
            tickets.read("one")
            _ = try await ended(tickets)
            #expect(path(tickets) == [1842])
        }
    }

    @Test func aGoalStaysUnderItsTicketsUntilItIsLeftOrGone() async throws {
        try await withRead { server, tickets in
            @MainActor func goal() -> String? { tickets.entries["one"]?.openedGoal?.id }
            tickets.open(goal: "epic 9", in: "one")
            #expect(tickets.entries["one"]?.goal == nil)
            tickets.open(1801, in: "one")
            tickets.open(goal: "epic 61", in: "one")
            #expect(goal() == "epic 61" && path(tickets) == [], "in place of the ticket")

            tickets.open(1842, in: "one")
            tickets.goBack("one")
            #expect(goal() == "epic 61" && path(tickets) == [])
            let same = try #require(tickets.entries["one"]?.settings)
            try await tickets.save(same, token: nil, for: "one")
            _ = try await ended(tickets)
            #expect(goal() == "epic 61", "the same project keeps what is open")
            tickets.goBack("one")
            #expect(goal() == nil)

            tickets.open(goal: "epic 61", in: "one")
            tickets.choose("one") { $0.goals = ["epic 61"] }
            #expect(goal() == nil)

            tickets.open(goal: "epic 61", in: "one")
            tickets.open(1842, in: "one")
            server.answers { $0.path.hasSuffix("/epics") ? .status(200, body: "[]") : .project }
            tickets.read("one")
            _ = try await ended(tickets)
            #expect(tickets.entries["one"]?.goal == nil && path(tickets) == [1842], "the epic was closed")
        }
    }

    @Test func anAnswerForAClosedTicketOrAnotherProjectChangesNothing() async throws {
        try await withRead { server, tickets in
            server.answers { $0.path.hasSuffix("/1843/notes") ? .held : .project }
            tickets.open(1842, in: "one")
            _ = try await opened(tickets)
            tickets.open(1843, in: "one")
            func waitForTheRequest() async throws {
                let deadline = ContinuousClock.now + .seconds(10)
                while !server.requests.contains(where: { $0.path.hasSuffix("/1843/notes") }) {
                    try #require(ContinuousClock.now < deadline, "the comments are not asked")
                    try await Task.sleep(for: .milliseconds(5))
                }
            }
            try await waitForTheRequest()
            tickets.goBack("one")
            let before = tickets.entries["one"]?.path
            server.release()
            // Long enough for the late answer to arrive.
            try await Task.sleep(for: .milliseconds(100))
            #expect(tickets.entries["one"]?.path == before && path(tickets) == [1842])

            server.answers { $0.path.hasSuffix("/1843/notes") ? .held : .project }
            tickets.open(1843, in: "one")
            try await waitForTheRequest()
            let same = try #require(tickets.entries["one"]?.settings)
            try await tickets.save(same, token: nil, for: "one")
            #expect(path(tickets) == [1842, 1843], "the same project keeps what is open")
            _ = try await ended(tickets)

            let other = ProjectSettings(project: try GitLabProject(host: server.host, path: "atelier/mobile"))
            try await tickets.save(other, token: nil, for: "one")
            #expect(path(tickets) == [])
            server.release()
            try await Task.sleep(for: .milliseconds(100))
            #expect(path(tickets) == [])
        }
    }

    @Test func aFileOfTheProjectIsReadForItsSpace() async throws {
        try await withRead { server, tickets in
            let upload = Markdown.Upload(secret: "0123456789abcdef0123456789abcdef", name: "remboursement.png")
            let image = try await tickets.image(upload, in: "one")
            #expect(!image.isEmpty)
            await #expect(throws: GitLabProblem.projectNotFound) { try await tickets.image(upload, in: "two") }
        }
    }

    @Test func aProjectIsAddedReadKeptAndRefreshed() async throws {
        try await withFiles { server, files in
            let tokens = FakeTokens()
            let first = tickets(server, files, tokens)
            let draft = ProjectDraft(host: "https://\(server.host)/", path: "atelier/web", token: FakeGitLab.secret)
            let (project, token) = try draft.checked()
            // FakeGitLab answers whatever the scheme.
            let labels = try await first.check(project, token: token)
            #expect(labels.contains { $0.name == "statut::en cours" })
            #expect(first.entries.isEmpty && !tokens.hasToken(for: server.host), "a check saves nothing")

            let rules = LabelRules(["statut::en cours": .status(.inProgress)])
            try await first.save(ProjectSettings(project: project, labels: rules), token: token, for: "one")
            var entry = try await ended(first)
            #expect(entry.reading == .done && entry.tickets?.issues.count == 10)
            #expect(entry.tickets?.issues.filter { rules.status(of: $0) == .inProgress }.count == 3)

            // Pavonis opens again, without a network: the last tickets are there.
            server.answers { _ in .failure(.notConnectedToInternet) }
            let second = tickets(server, files, tokens)
            #expect(second.entries["one"]?.settings.labels == rules)
            second.readIfDue("one")
            entry = try await ended(second)
            #expect(entry.reading == .failed(.noNetwork) && entry.tickets?.issues.count == 10)

            server.answers { _ in .project }
            second.read("one")
            #expect(try await ended(second).reading == .done)
        }
    }

    @Test func theKeptTicketsShowBeforeTheAnswer() async throws {
        try await withFiles { server, files in
            let tokens = FakeTokens([server.host: try server.token])
            let first = tickets(server, files, tokens)
            try await first.save(ProjectSettings(project: server.project), token: nil, for: "one")
            _ = try await ended(first)

            server.answers { _ in .held }
            let second = tickets(server, files, tokens)
            second.readIfDue("one")
            let deadline = ContinuousClock.now + .seconds(10)
            while second.entries["one"]?.tickets == nil {
                try #require(ContinuousClock.now < deadline, "nothing shows while GitLab is silent")
                try await Task.sleep(for: .milliseconds(5))
            }
            #expect(second.entries["one"]?.reading == .running)
            server.release()
            #expect(try await ended(second).reading == .done)
        }
    }

    @Test(arguments: [
        GitLabProblem.tokenRefused, .notAllowed, .projectNotFound, .tooManyRequests(until: nil), .noNetwork,
        .unreachable, .serverFailed(status: 500),
    ])
    func eachErrorHasItsMessageAndLeavesTheTickets(_ problem: GitLabProblem) async throws {
        try await withFiles { server, _ in
            let tickets = tickets(server, nil, FakeTokens([server.host: try server.token]))
            try await tickets.save(ProjectSettings(project: server.project), token: nil, for: "one")
            _ = try await ended(tickets)
            server.answers { _ in
                switch problem {
                case .tokenRefused: .status(401)
                case .notAllowed: .status(403)
                case .projectNotFound: .status(404)
                case .tooManyRequests: .status(429)
                case .noNetwork: .failure(.notConnectedToInternet)
                case .unreachable: .failure(.cannotConnectToHost)
                default: .status(500)
                }
            }
            tickets.read("one")
            let entry = try await ended(tickets)
            #expect(entry.reading == .failed(problem) && entry.tickets?.issues.count == 10)
            #expect(!problem.title.isEmpty && !problem.advice.isEmpty)
        }
    }

    @Test func withoutATokenNothingIsAsked() async throws {
        try await withFiles { server, _ in
            for (tokens, problem) in [
                (FakeTokens(), GitLabProblem.noToken), (FakeTokens(failing: .keychain(-128)), .keychain(-128)),
            ] {
                let tickets = tickets(server, nil, tokens)
                try await tickets.save(ProjectSettings(project: server.project), token: nil, for: "one")
                #expect(try await ended(tickets).reading == .failed(problem))
            }
            #expect(server.requests.isEmpty)
        }
    }

    @Test func anotherProjectNeverShowsTheTicketsOfTheFirst() async throws {
        try await withFiles { server, files in
            let tokens = FakeTokens([server.host: try server.token])
            let tickets = tickets(server, files, tokens)
            server.answers { _ in .held }
            try await tickets.save(ProjectSettings(project: server.project), token: nil, for: "one")
            let docs = try GitLabProject(host: server.host, path: "atelier/docs")
            try await tickets.save(ProjectSettings(project: docs), token: nil, for: "one")
            server.release()
            let entry = try await ended(tickets)
            #expect(entry.settings.project == docs && entry.tickets == nil)
            #expect(entry.reading == .failed(.projectNotFound))
        }
    }

    @Test func aRemovedProjectLeavesNothingButTheToken() async throws {
        try await withFiles { server, files in
            let tokens = FakeTokens([server.host: try server.token])
            let tickets = tickets(server, files, tokens)
            let project = try server.project
            try await tickets.save(ProjectSettings(project: project), token: nil, for: "one")
            _ = try await ended(tickets)
            try await tickets.remove("one")
            #expect(tickets.entries.isEmpty && files.settings().isEmpty)
            #expect(files.tickets(of: "one", in: project) == nil)
            #expect(await tickets.hasToken(for: server.host))
        }
    }

    @Test func whatIsChosenInASpaceStaysUntilItsProjectChanges() async throws {
        try await withFiles { server, files in
            let tokens = FakeTokens([server.host: try server.token])
            let first = tickets(server, files, tokens)
            let settings = ProjectSettings(project: try server.project, labels: FakeGitLab.rules)
            try await first.save(settings, token: nil, for: "one")
            _ = try await ended(first)
            first.change("one") {
                $0.people = ["nour"]
                $0.folded = [.inReview]
            }

            // Pavonis opens again.
            let second = tickets(server, files, tokens)
            let view = try #require(second.entries["one"]?.view)
            #expect(view.people == ["nour"] && view.folded == [.inReview])
            second.read("one")
            let entry = try await ended(second)
            #expect(entry.list?.groups(for: view).flatMap(\.rows).map(\.issue.iid) == [1812, 1789])

            // Other label rules of the same project: the view stays, the list follows.
            try await second.save(ProjectSettings(project: server.project), token: nil, for: "one")
            #expect(second.entries["one"]?.view == view)
            #expect(second.entries["one"]?.list?.rows.allSatisfy { $0.priority == nil } == true)
            _ = try await ended(second)

            let docs = try GitLabProject(host: server.host, path: "atelier/docs")
            try await second.save(ProjectSettings(project: docs), token: nil, for: "one")
            #expect(second.entries["one"]?.view == TicketView() && files.views().isEmpty)
            #expect(second.entries["one"]?.list == nil)
            _ = try await ended(second)

            second.change("one") { $0.isMine = true }
            try await second.remove("one")
            #expect(files.views().isEmpty)
        }
    }

    @Test func readsAgainByItselfOnlyAfterAWhile() async throws {
        try await withFiles { server, _ in
            let tickets = tickets(server, nil, FakeTokens([server.host: try server.token]))
            try await tickets.save(ProjectSettings(project: server.project), token: nil, for: "one")
            var entry = try await ended(tickets)
            #expect(!entry.isDue(at: FakeGitLab.now + 299) && entry.isDue(at: FakeGitLab.now + 300))
            server.answers { _ in .status(429, headers: ["RateLimit-Reset": "1797000600"]) }
            tickets.read("one")
            entry = try await ended(tickets)
            #expect(!entry.isDue(at: FakeGitLab.now + 599) && entry.isDue(at: FakeGitLab.now + 600))
        }
    }

    @Test func eachHomeAndEachCoreHasItsFolder() {
        func path(_ home: String, _ session: String) -> String {
            SpaceTickets.folder(for: .named(session), ["HOME": home]).path
        }
        #expect(path("/tmp/one", "pavonis") == "/tmp/one/Library/Application Support/Pavonis/GitLab/pavonis")
        #expect(path("/tmp/one", "pavonis") != path("/tmp/one", "other"))
    }

    @Test func theDraftSaysWhatToCorrect() {
        #expect(throws: ProjectDraft.Problem.project(.host)) { try ProjectDraft(path: "a/b").checked() }
        #expect(throws: ProjectDraft.Problem.project(.path)) { try ProjectDraft(host: "x.test", path: "a").checked() }
        #expect(throws: ProjectDraft.Problem.token) {
            try ProjectDraft(host: "x.test", path: "a/b", token: "two words").checked()
        }
    }

    @Test func verifyingAProjectKeepsLabelRulesAndTheSwitchOnlyForThatProject() throws {
        let original = try GitLabProject(host: "gitlab.example", path: "atelier/web")
        let rules = LabelRules(["work": .status(.inProgress)])
        let previous = ProjectSettings(project: original, labels: rules, allowsWriting: true)
        for (host, path, expected, allowsWriting) in [
            ("https://GitLab.example/", "/atelier/web/", rules, true),
            ("gitlab.example", "atelier/docs", LabelRules(), false),
            ("another.example", "atelier/web", LabelRules(), false),
        ] {
            let draft = ProjectDraft(host: host, path: path)
            let project = try draft.checked().project
            let verified = ProjectDraft.Verified(draft: draft, project: project, labels: [], keeping: previous)
            #expect(
                verified.settings
                    == ProjectSettings(project: project, labels: expected, allowsWriting: allowsWriting))
        }
    }
}
