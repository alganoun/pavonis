import FakeGitLab
import Foundation
import GitLab
import Testing

@testable import Pavonis

/// Opening, reading and following a merge request, and the words of its page.
@MainActor
@Suite struct RequestPageTests {
    private func withRead(_ body: (FakeGitLab, SpaceTickets) async throws -> Void) async throws {
        try await FakeGitLab.with { server in
            let tickets = SpaceTickets(
                tokens: FakeTokens([server.host: try server.token]), session: server.session, now: { FakeGitLab.now })
            let settings = ProjectSettings(project: try server.project, labels: FakeGitLab.rules)
            try await tickets.save(settings, token: nil, for: "one")
            try await eventually("read") { tickets.entries["one"]?.reading == .done }
            try await body(server, tickets)
        }
    }

    private func eventually(_ what: Testing.Comment, _ isThere: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !isThere() {
            try #require(ContinuousClock.now < deadline, what)
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    private func reading(_ tickets: SpaceTickets, _ iid: Int = 328) -> RequestReading? {
        tickets.entries["one"]?.requests[iid]
    }

    @Test func aMergeRequestOpensOverTheListAndItsTicketOverIt() async throws {
        try await withRead { _, tickets in
            tickets.openRequests(in: "one")
            tickets.open(.request(9), in: "one")
            #expect(tickets.entries["one"]?.path == [])
            tickets.open(.request(328), in: "one")
            #expect(tickets.entries["one"]?.openedRequest?.iid == 328 && tickets.entries["one"]?.opened == nil)
            tickets.open(1842, in: "one")
            #expect(tickets.entries["one"]?.path == [.request(328), .ticket(1842)])
            #expect(tickets.entries["one"]?.openedRequest == nil)
            tickets.goBack("one")
            tickets.goBack("one")
            #expect(tickets.entries["one"]?.path == [] && tickets.entries["one"]?.base == .requests)
            tickets.choose("one") { $0.layout = .board }
            #expect(tickets.entries["one"]?.base == .tickets)
        }
    }

    @Test func oneThatLeftTheListHasNoPageAnyMore() async throws {
        try await withRead { server, tickets in
            tickets.openRequests(in: "one")
            tickets.open(.request(328), in: "one")
            server.answers { $0.path.hasSuffix("/42/merge_requests") ? .status(200, body: "[]") : .project }
            tickets.read("one")
            try await eventually("read again") { tickets.entries["one"]?.reading == .done }
            #expect(tickets.entries["one"]?.path == [] && tickets.entries["one"]?.base == .requests)
        }
    }

    @Test func itsFilesAndItsDiffAreThoseOfGitLab() async throws {
        try await withRead { _, tickets in
            await tickets.readRequest(328, in: "one")?.value
            let found = reading(tickets)
            let read = try #require(found)
            #expect(read.files?.map(\.added) == [3, 9] && read.files?.map(\.removed) == [2, 2])
            #expect(read.counts?.added == 12 && read.counts?.removed == 4)
            let row = read.row(of: "tests/refund.spec.ts")
            #expect(row > 0 && read.diff?.text.rows[row + 1].kind == .hunk)
            #expect(read.row(of: "cut.ts") == (read.diff?.text.rows.count ?? 0) - 1, "where it says that it was cut")
            #expect(read.diff?.parts == [], "no note can be written there")

            await tickets.readRequest(319, in: "one")?.value
            let second = reading(tickets, 319)
            let other = try #require(second)
            #expect(other.counts == nil, "one of the files is not counted")
            #expect(other.files?.map(\.status) == [.added, .renamed, .modified])
            #expect(other.diff?.text.string.contains("GitLab ne donne pas son diff") == true)
            #expect(other.diff?.text.string.contains("Renommé, contenu identique") == true)
        }
    }

    @Test func aPipelineIsFollowedUntilItEnds() async throws {
        try await withRead { server, tickets in
            server.pipeline("running")
            await tickets.readRequest(328, in: "one")?.value
            #expect(reading(tickets)?.isMoving == true)
            let following = Task { await tickets.followRequest(328, in: "one", every: .milliseconds(10)) }
            let asked = { server.requests.count { $0.path.hasSuffix("/merge_requests/328") } }
            try await eventually("asked again") { asked() > 2 }
            server.pipeline("failed")
            await following.value
            #expect(reading(tickets)?.details?.pipeline?.state == .failed)
            let last = asked()
            await tickets.followRequest(328, in: "one", every: .milliseconds(1))
            #expect(asked() == last, "it is over")
        }
    }

    @Test func aFailureEndsTheFollowingAndKeepsWhatIsKnown() async throws {
        try await withRead { server, tickets in
            server.pipeline("running")
            await tickets.readRequest(328, in: "one")?.value
            server.answers { _ in .status(429) }
            await tickets.followRequest(328, in: "one", every: .milliseconds(1))
            #expect(reading(tickets)?.problem == .tooManyRequests(until: nil))
            #expect(reading(tickets)?.details?.jobs?.count == 55 && reading(tickets)?.files?.count == 2)
            server.answers { _ in .project }
            await tickets.readRequest(328, in: "one")?.value
            #expect(reading(tickets)?.problem == nil)
        }
    }

    @Test func theListSaysTheSameAsThePage() async throws {
        try await withRead { server, tickets in
            let request =
                #"{"id":70328,"iid":328,"title":"Autre titre","state":"opened","source_branch":"b","#
                + #""target_branch":"main","updated_at":"2026-12-01T15:02:00.000Z","#
                + #""web_url":"https://gitlab.example/atelier/web/-/merge_requests/328","#
                + #""detailed_merge_status":"mergeable"}"#
            server.answers { $0.path.hasSuffix("/merge_requests/328") ? .status(200, body: request) : .project }
            await tickets.readRequest(328, in: "one")?.value
            let listed = tickets.entries["one"]?.list?.request(328)
            #expect(listed?.title == "Autre titre" && listed?.readiness == .ready)
        }
    }

    @Test func theFirstJobsAreThoseThatSayTheMost() async throws {
        try await withRead { server, tickets in
            @MainActor func jobs(_ pipeline: String) async throws -> [Job] {
                server.pipeline(pipeline)
                await tickets.readRequest(328, in: "one")?.value
                let found = reading(tickets)?.details?.jobs
                return try #require(found)
            }
            let passed = try await jobs("success")
            #expect(
                PipelineStatus.sorted(passed).prefix(3).map(\.name) == [
                    "unit:payments", "integration:refund", "e2e:checkout",
                ])
            #expect(PipelineStatus.counts(of: passed).map(\.count) == [45, 8, 2])
            let failed = try await jobs("failed")
            #expect(PipelineStatus.sorted(failed).first?.name == "integration:refund")
            #expect(PipelineStatus.counts(of: failed).map(\.status) == [.failed, .passed, .skipped])
        }
    }

    @Test(arguments: [
        (0.4, "0 s"), (44.2, "44 s"), (60, "1 min"), (61.4, "1 min 1 s"), (736, "12 min 16 s"), (3600, "1 h"),
        (3840, "1 h 4 min"),
    ])
    func aDurationIsWritten(_ seconds: Double, _ words: String) { #expect(seconds.writtenDuration == words) }

    @Test func theApprovalsAreWritten() async throws {
        try await withRead { _, tickets in
            await tickets.readRequest(328, in: "one")?.value
            await tickets.readRequest(319, in: "one")?.value
            let words = [328, 319].map { reading(tickets, $0)?.details?.approvals?.words }
            #expect(words == ["Une approbation requise", "Approuvée par Jules Dorval"])
        }
    }
}
