import FakeGitLab
import Foundation
import Testing

@testable import GitLab

@Suite struct ReaderTests {
    private func reader(of server: FakeGitLab, pageSize: Int = 100) throws -> GitLabReader {
        try GitLabReader(project: server.project, token: server.token, session: server.session, pageSize: pageSize)
    }

    @Test func readsTheWholeProject() async throws {
        try await FakeGitLab.with { server in
            let tickets = try await reader(of: server).tickets(now: FakeGitLab.now)
            #expect(tickets.issues.count == 10)
            #expect(tickets.issues.filter(\.isClosed).map(\.iid).sorted() == [1829, 1831])
            #expect(tickets.labels.count == 14)
            #expect(tickets.members?.map(\.username) == ["alex", "jules", "camille", "nour"])
            #expect(tickets.epics?.map(\.title) == ["Paiements", "Réservations"])
            #expect(tickets.mergeRequests?.map(\.iid) == [328, 319])

            let refund = try #require(tickets.issues.first { $0.iid == 1842 })
            #expect(refund.title == "Autoriser le remboursement partiel")
            #expect(refund.assignees.map(\.name) == ["Alex Laurent"])
            #expect(refund.epic?.title == "Paiements" && refund.milestone?.dueDate == "2026-12-18")
            #expect(refund.webUrl.absoluteString == "https://gitlab.example/atelier/web/-/issues/1842")
            #expect(abs(refund.updatedAt.timeIntervalSince1970 - 1_796_134_951.123) < 0.001)
            let comments = try await reader(of: server).comments(of: refund)
            #expect(comments.items.map(\.system) == [true, false] && comments.unreadable == 0)
        }
    }

    @Test func readsOneTicket() async throws {
        try await FakeGitLab.with { server in
            let reader = try reader(of: server)
            let listed = try await reader.tickets(now: FakeGitLab.now).issues.first { $0.iid == 1842 }
            #expect(try await reader.issue(1842) == listed)
            #expect(server.requests.last?.path == "/api/v4/projects/atelier%2Fweb/issues/1842")
            await #expect(throws: GitLabProblem.projectNotFound) { try await reader.issue(9999) }
        }
    }

    /// Each method of the reader, with every request it makes: `FakeGitLab.with` refuses anything but a GET too.
    @Test func onlyReads() async throws {
        try await FakeGitLab.with { server in
            let reader = try reader(of: server, pageSize: 3)
            _ = try await reader.check()
            let issue = try #require(try await reader.tickets(now: FakeGitLab.now).issues.first { $0.iid == 1842 })
            _ = try await reader.issue(1842)
            _ = try await reader.comments(of: issue)
            _ = try await reader.upload(Self.image)
            #expect(Set(server.requests.map(\.method)) == ["GET"])
            #expect(server.requests.allSatisfy { $0.body.isEmpty })
            let read = Set(server.requests.map(\.path))
            for part in ["issues", "labels", "members/all", "merge_requests", "epics", "notes", "remboursement.png"] {
                #expect(read.contains { $0.hasSuffix("/" + part) }, "\(part)")
            }
        }
    }

    private static let image = Markdown.Upload(secret: "0123456789abcdef0123456789abcdef", name: "remboursement.png")

    @Test func aCommentThatCannotBeReadDoesNotLoseTheOthers() async throws {
        try await FakeGitLab.with { server in
            let reader = try reader(of: server, pageSize: 1)
            let issues = try await reader.tickets(now: FakeGitLab.now).issues
            let comments = try await reader.comments(of: try #require(issues.first { $0.iid == 1843 }))
            #expect(comments.items.map(\.id) == [903, 905] && comments.unreadable == 1)
            let none = try await reader.comments(of: try #require(issues.first { $0.iid == 1801 }))
            #expect(none == Comments(items: []))
        }
    }

    /// Neither a number nor the same one twice must count an entry twice or lose it.
    @Test func eachEntryCountsOnce() async throws {
        try await FakeGitLab.with { server in
            let reader = try reader(of: server)
            let issue = try #require(try await reader.tickets(now: FakeGitLab.now).issues.first)
            let entry = #"{"id":1,"body":"a","system":false,"created_at":"2026-12-01T09:00:00Z","author":null}"#
            server.answers { _ in .status(200, body: "[\(entry),\(entry),{},{},7]") }
            #expect(try await reader.comments(of: issue) == Comments(items: [], unreadable: 4))
        }
    }

    @Test func aFileOfTheProjectIsReadFromItsProject() async throws {
        try await FakeGitLab.with { server in
            let reader = try reader(of: server)
            let data = try await reader.upload(Self.image)
            #expect(data.starts(with: [0x89, 0x50, 0x4E, 0x47]))
            #expect(
                server.requests.last?.path
                    == "/api/v4/projects/atelier%2Fweb/uploads/0123456789abcdef0123456789abcdef/remboursement.png")
            await #expect(throws: GitLabProblem.projectNotFound) {
                try await reader.upload(Markdown.Upload(secret: Self.image.secret, name: "un é?.png"))
            }
            #expect(server.requests.last?.path.hasSuffix("/un%20%C3%A9%3F.png") == true)
        }
    }

    /// As a GitLab does that keeps its files on another server.
    @Test func aFileKeptElsewhereIsReadWithoutTheToken() async throws {
        try await FakeGitLab.with { store in
            store.answers { _ in .status(200, body: "the file") }
            try await FakeGitLab.with { server in
                let place = "https://\(store.host)/bucket/a.png?signature=1"
                server.answers { _ in .status(302, headers: ["Location": place]) }
                let file = try await reader(of: server).upload(Self.image)
                #expect(file == Data("the file".utf8))
                #expect(server.requests.count == 1)

                server.answers { _ in .status(302, headers: ["Location": "http://\(store.host)/a.png"]) }
                await #expect(throws: GitLabProblem.moved) { try await reader(of: server).upload(Self.image) }
            }
            #expect(store.requests.map(\.path) == ["/bucket/a.png"])
            #expect(store.requests.allSatisfy { $0.headers["PRIVATE-TOKEN"] == nil })
        }
    }

    @Test func readsEveryPageOnce() async throws {
        try await FakeGitLab.with { server in
            let tickets = try await reader(of: server, pageSize: 3).tickets(now: FakeGitLab.now)
            #expect(Set(tickets.issues.map(\.iid)).count == 10 && tickets.issues.count == 10)
            #expect(tickets.labels.count == 14)
            let open = server.requests.filter { $0.path.hasSuffix("/issues") && $0.query["state"] == "opened" }
            #expect(open.compactMap { $0.query["page"] } == ["1", "2", "3"])
        }
    }

    @Test func leavesOutWhatWasClosedLongAgo() async throws {
        try await FakeGitLab.with { server in
            // Both closed tickets are in an open epic, which asks for them apart: see `GoalTests`.
            server.answers { $0.query["updated_before"] == nil ? .project : .status(200, body: "[]") }
            let later = FakeGitLab.now.addingTimeInterval(200 * 86400)
            let tickets = try await reader(of: server).tickets(now: later)
            #expect(tickets.issues.count == 8 && !tickets.issues.contains(where: \.isClosed))
            #expect(tickets.mergeRequests?.map(\.iid) == [328])
        }
    }

    /// A free plan has no epics, and a project can hide its merge requests and its members.
    @Test func aPartThatIsNotThereDoesNotHideTheTickets() async throws {
        try await FakeGitLab.with { server in
            server.answers { request in
                if request.path.hasSuffix("/epics") { return .status(404) }
                return ["/members/all", "/merge_requests"].contains { request.path.hasSuffix($0) }
                    ? .status(403) : .project
            }
            let tickets = try await reader(of: server).tickets(now: FakeGitLab.now)
            #expect(tickets.issues.count == 10)
            #expect(tickets.epics == nil && tickets.members == nil && tickets.mergeRequests == nil)
        }
    }

    @Test(arguments: [
        (FakeGitLab.Answer.status(401), GitLabProblem.tokenRefused),
        (.status(403), .notAllowed),
        (.status(404), .projectNotFound),
        (.status(502, body: "<html>"), .serverFailed(status: 502)),
        (.status(200, body: "<html>"), .notUnderstood),
        (.status(429), .tooManyRequests(until: nil)),
        (.status(429, headers: ["RateLimit-Reset": "1797000060"]), .tooManyRequests(until: FakeGitLab.now + 60)),
        (.failure(.notConnectedToInternet), .noNetwork),
        (.failure(.timedOut), .unreachable),
        (.failure(.cannotFindHost), .unreachable),
        (.failure(.serverCertificateUntrusted), .notTrusted),
    ])
    func saysWhatWentWrong(_ answer: FakeGitLab.Answer, _ problem: GitLabProblem) async throws {
        try await FakeGitLab.with { server in
            server.answers { _ in answer }
            await #expect(throws: problem) { try await reader(of: server).check() }
            await #expect(throws: problem) { try await reader(of: server).tickets() }
        }
    }

    @Test func aWaitInSecondsStartsNow() async throws {
        try await FakeGitLab.with { server in
            server.answers { _ in .status(429, headers: ["Retry-After": "60"]) }
            let start = Date.now
            let problem = await #expect(throws: GitLabProblem.self) { try await reader(of: server).check() }
            guard case .tooManyRequests(let until?) = problem else {
                Testing.Issue.record("\(String(describing: problem))")
                return
            }
            #expect(until >= start + 60 && until <= .now + 60)
        }
    }

    /// The check must not accept a token that shows the project but not its tickets.
    @Test func theCheckReadsTheTicketsToo() async throws {
        try await FakeGitLab.with { server in
            let labels = try await reader(of: server).check()
            #expect(labels.count == 14)
            server.answers { $0.path.hasSuffix("/issues") ? .status(403) : .project }
            await #expect(throws: GitLabProblem.notAllowed) { try await reader(of: server).check() }
        }
    }

    @Test func theTokenNeverFollowsARedirection() async throws {
        try await FakeGitLab.with { other in
            try await FakeGitLab.with { server in
                let place = "http://\(other.host)/api/v4/projects/42"
                server.answers { _ in .status(302, headers: ["Location": place]) }
                await #expect(throws: GitLabProblem.moved) { try await reader(of: server).check() }
            }
            #expect(other.requests.isEmpty)
        }
    }
}
