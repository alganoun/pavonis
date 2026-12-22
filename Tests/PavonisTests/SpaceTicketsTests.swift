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

    @Test func verifyingAProjectKeepsLabelRulesOnlyForThatProject() throws {
        let original = try GitLabProject(host: "gitlab.example", path: "atelier/web")
        let rules = LabelRules(["work": .status(.inProgress)])
        let previous = ProjectSettings(project: original, labels: rules)
        for (host, path, expected) in [
            ("https://GitLab.example/", "/atelier/web/", rules),
            ("gitlab.example", "atelier/docs", LabelRules()),
            ("another.example", "atelier/web", LabelRules()),
        ] {
            let draft = ProjectDraft(host: host, path: path)
            let project = try draft.checked().project
            let verified = ProjectDraft.Verified(draft: draft, project: project, labels: [], keeping: previous)
            #expect(verified.settings == ProjectSettings(project: project, labels: expected))
        }
    }
}
