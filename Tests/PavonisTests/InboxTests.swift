import FakeGitLab
import Foundation
import GitLab
import Testing

@testable import Pavonis

/// What the user has read of the inbox of a space, and what is chosen in it, on the fake server.
@MainActor
@Suite struct InboxReadingTests {
    private func withFiles(_ body: (FakeGitLab, GitLabFiles) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try await FakeGitLab.with { try await body($0, GitLabFiles(folder: folder)) }
    }

    private func tickets(_ server: FakeGitLab, _ files: GitLabFiles) throws -> SpaceTickets {
        SpaceTickets(
            files: files, tokens: FakeTokens([server.host: try server.token]), session: server.session,
            now: { FakeGitLab.now })
    }

    /// The reading it waits for ends.
    private func ended(_ tickets: SpaceTickets) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while [.running, .notYet].contains(tickets.entries["one"]?.reading) {
            try #require(ContinuousClock.now < deadline, "the reading does not end")
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    /// A space with the made-up project, read.
    private func read(_ server: FakeGitLab, _ files: GitLabFiles) async throws -> SpaceTickets {
        let all = try tickets(server, files)
        try await all.save(ProjectSettings(project: server.project, labels: FakeGitLab.rules), token: nil, for: "one")
        try await ended(all)
        return all
    }

    private func unread(_ tickets: SpaceTickets) -> [String] {
        guard let entry = tickets.entries["one"] else { return [] }
        return entry.list?.inbox?.filter { !entry.isRead($0) }.map(\.id) ?? []
    }

    private func shown(_ tickets: SpaceTickets) -> String? { tickets.entries["one"]?.shownInboxEntry?.id }

    @Test func theFirstEntryShowsAndStaysUnreadUntilItIsChosen() async throws {
        try await withFiles { server, files in
            let tickets = try await read(server, files)
            tickets.openInbox(in: "one")
            #expect(tickets.entries["one"]?.base == .inbox && shown(tickets) == "note 902")
            #expect(unread(tickets) == ["note 902", "todo 103", "todo 102"])
            #expect(tickets.entries["one"]?.unread == 3)

            tickets.chooseInboxEntry("todo 102", in: "one")
            #expect(shown(tickets) == "todo 102" && unread(tickets) == ["note 902", "todo 103"])
            tickets.chooseInboxEntry("note 902", in: "one")
            #expect(unread(tickets) == ["todo 103"])

            tickets.markInbox(["note 902", "todo 101"], read: false, in: "one")
            #expect(unread(tickets) == ["note 902", "todo 103", "todo 101"])
            tickets.markAllInboxRead(in: "one")
            #expect(unread(tickets) == [] && tickets.entries["one"]?.unread == 0)
        }
    }

    @Test func openingAnEntryOpensItsTicketAndReadsIt() async throws {
        try await withFiles { server, files in
            let tickets = try await read(server, files)
            tickets.openInbox(in: "one")
            #expect(tickets.openInboxEntry("todo 103", in: "one") == nil)
            #expect(tickets.entries["one"]?.opened?.issue.iid == 1843 && shown(tickets) == "todo 103")
            #expect(unread(tickets) == ["note 902", "todo 102"])
            tickets.goBack("one")
            #expect(tickets.entries["one"]?.base == .inbox && tickets.entries["one"]?.path == [])
            #expect(shown(tickets) == "todo 103")
        }
    }

    @Test func whatPavonisDoesNotShowIsGivenBackForTheBrowser() async throws {
        try await withFiles { server, files in
            let todo = """
                [{"id":1,"action_name":"mentioned","target_type":"Commit","target":{"id":"5f0c","title":"Un commit"},
                "target_url":"https://gitlab.example/atelier/web/-/commit/5f0c","body":"a","state":"pending",
                "created_at":"2026-12-11T10:00:00Z"}]
                """
            server.answers { $0.path == "/api/v4/todos" ? .status(200, body: todo) : .project }
            let tickets = try await read(server, files)
            tickets.openInbox(in: "one")
            #expect(
                tickets.openInboxEntry("todo 1", in: "one")?.absoluteString
                    == "https://gitlab.example/atelier/web/-/commit/5f0c")
            #expect(tickets.entries["one"]?.path == [] && !unread(tickets).contains("todo 1"))
        }
    }

    @Test func theMarksAreKeptForTheSameProject() async throws {
        try await withFiles { server, files in
            let first = try await read(server, files)
            first.chooseInboxEntry("note 902", in: "one")
            first.markInbox(["todo 101"], read: false, in: "one")

            let again = try tickets(server, files)
            again.read("one")
            try await ended(again)
            #expect(unread(again) == ["todo 103", "todo 102", "todo 101"])

            // Another setting of the same project.
            try await again.save(
                ProjectSettings(project: server.project, labels: FakeGitLab.rules, allowsWriting: true), token: nil,
                for: "one")
            try await ended(again)
            #expect(unread(again) == ["todo 103", "todo 102", "todo 101"])
        }
    }

    @Test func anotherProjectOrARemovedOneForgetsTheMarks() async throws {
        try await withFiles { server, files in
            let tickets = try await read(server, files)
            tickets.markAllInboxRead(in: "one")
            #expect(files.inboxMarks()["one"]?.count == 5)

            let other = try GitLabProject(host: server.host, path: "atelier/autre")
            try await tickets.save(ProjectSettings(project: other), token: nil, for: "one")
            #expect(files.inboxMarks() == [:] && tickets.entries["one"]?.inboxMarks == [:])
            try await ended(tickets)

            try await tickets.save(
                ProjectSettings(project: server.project, labels: FakeGitLab.rules), token: nil, for: "one")
            try await ended(tickets)
            #expect(tickets.entries["one"]?.unread == 3)
            tickets.markAllInboxRead(in: "one")
            try await tickets.remove("one")
            #expect(files.inboxMarks() == [:])
        }
    }

    @Test func aReadingDropsTheMarksOfWhatIsGoneUnlessTheInboxIsNotShown() async throws {
        try await withFiles { server, files in
            let tickets = try await read(server, files)
            tickets.markAllInboxRead(in: "one")

            server.answers { $0.path == "/api/v4/todos" ? .status(403) : .project }
            tickets.read("one")
            try await ended(tickets)
            #expect(tickets.entries["one"]?.list?.inbox == nil && files.inboxMarks()["one"]?.count == 5)

            server.answers { $0.path == "/api/v4/todos" ? .status(200, body: "[]") : .project }
            tickets.read("one")
            try await ended(tickets)
            #expect(files.inboxMarks()["one"]?.keys.sorted() == ["note 902", "pipeline 5001"])
        }
    }

    @Test func aListThatTheServerFailsToGiveStaysAsItWasLastReadWithItsMarks() async throws {
        try await withFiles { server, files in
            let tickets = try await read(server, files)
            tickets.markInbox(["todo 102"], read: true, in: "one")
            let all = tickets.entries["one"]?.list?.inbox

            server.change(1842, to: ["title": "Un autre titre"])
            server.answers { $0.path == "/api/v4/todos" ? .status(502, body: "<html>") : .project }
            tickets.read("one")
            try await ended(tickets)
            let entry = try #require(tickets.entries["one"])
            #expect(entry.reading == .done && entry.list?.row(1842)?.issue.title == "Un autre titre")
            #expect(entry.list?.inbox?.map(\.id) == all?.map(\.id) && unread(tickets) == ["note 902", "todo 103"])
            #expect(files.inboxMarks()["one"] == ["todo 102": true])
            #expect(entry.tickets?.inboxProblem == .serverFailed(status: 502))

            server.answers { _ in .project }
            tickets.read("one")
            try await ended(tickets)
            #expect(tickets.entries["one"]?.tickets?.inboxProblem == nil)
        }
    }

    @Test func theFirstLineOfACommentIsItsTitleWithoutItsMarks() {
        #expect(Markdown.firstLine(of: "\n\n## Une **précision**\nLa suite.") == "Une précision")
        #expect(Markdown.firstLine(of: "```swift\nlet a = 1\n```") == "let a = 1")
        #expect(Markdown.firstLine(of: "---\n- [x] Testé avec `frais`") == "Testé avec frais")
        #expect(Markdown.firstLine(of: "> [Le reçu](https://gitlab.example/a) manque") == "Le reçu manque")
        #expect(Markdown.firstLine(of: "  \n") == nil)
    }
}
