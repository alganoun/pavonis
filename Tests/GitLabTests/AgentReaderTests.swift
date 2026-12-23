import FakeGitLab
import Foundation
import GitLab
import Testing

/// What the reader gives to follow cloud agents.
@Suite struct AgentReaderTests {
    private func reader(of server: FakeGitLab, pageSize: Int = 100) throws -> GitLabReader {
        try GitLabReader(project: server.project, token: server.token, session: server.session, pageSize: pageSize)
    }

    @Test func saysWhoseTokenItIs() async throws {
        try await FakeGitLab.with { server in
            let me = try await reader(of: server).user()
            #expect(me.username == "alex")
        }
    }

    @Test func readsTheOpenAndTheLatelyClosedIssuesOfALabel() async throws {
        try await FakeGitLab.with(agents: true) { server in
            let reader = try reader(of: server, pageSize: 2)
            let found = try await reader.issues(labelled: "cloud-agent", now: FakeGitLab.now)
            #expect(found.map(\.iid).sorted() == [1812, 1829, 1830, 1843, 1844])
            #expect(try await reader.issues(labelled: "agent::done", now: FakeGitLab.now).map(\.iid) == [1829])
            let aYearLater = FakeGitLab.now.addingTimeInterval(365 * 86400)
            #expect(try await reader.issues(labelled: "agent::done", now: aYearLater) == [])
        }
    }

    @Test func readsEveryPageOfTheLabelChanges() async throws {
        try await FakeGitLab.with(agents: true) { server in
            let events = try await reader(of: server, pageSize: 3).labelEvents(of: 1812)
            #expect(events.count == 8)
            #expect(events.first?.user?.username == "alex")
            #expect(events.first?.label?.name == "agent::start" && events.first?.action == "add")
            #expect(events.last?.label?.name == "agent::needs_input")
        }
    }

    @Test func readsTheCommentsUntilTheNewestThatMatches() async throws {
        try await FakeGitLab.with(agents: true) { server in
            // Newest first: a system note of the bot, a comment of jules, then the question of the bot.
            let found = try await reader(of: server, pageSize: 1).lastComment(of: 1812) {
                $0.author.username == "atelier-bot"
            }
            #expect(found?.id == 9002)
            #expect(server.requests.map { $0.query["page"] } == ["1", "2", "3"])
            #expect(try await reader(of: server).lastComment(of: 1830) { _ in true } == nil)
        }
    }

    @Test func readsTheMergeRequestsOfAnIssue() async throws {
        try await FakeGitLab.with(agents: true) { server in
            let requests = try await reader(of: server).relatedRequests(of: 1812)
            #expect(requests.map(\.iid) == [297, 314])
            #expect(requests.last?.createdAt == Date(timeIntervalSince1970: 1_796_295_600))
            server.answers { _ in .status(403) }
            #expect(try await reader(of: server).relatedRequests(of: 1812) == [])
        }
    }
}
