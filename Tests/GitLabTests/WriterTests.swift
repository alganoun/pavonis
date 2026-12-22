import FakeGitLab
import Foundation
import Testing

@testable import GitLab

private let issues = "/api/v4/projects/atelier%2Fweb/issues"

private func settings(of server: FakeGitLab, allowsWriting: Bool = true) throws -> ProjectSettings {
    try ProjectSettings(project: server.project, labels: FakeGitLab.rules, allowsWriting: allowsWriting)
}

private func writer(of server: FakeGitLab) throws -> GitLabWriter {
    try #require(GitLabWriter(settings(of: server), token: server.token, session: server.session))
}

private func reader(of server: FakeGitLab) throws -> GitLabReader {
    try GitLabReader(project: server.project, token: server.token, session: server.session)
}

private func body(_ request: FakeGitLab.Request?) -> String { String(decoding: request?.body ?? Data(), as: UTF8.self) }

/// The method and the path of each request.
private func lines(_ requests: some Sequence<FakeGitLab.Request>) -> [String] {
    requests.map { "\($0.method) \($0.path)" }
}

private let alex = Person(id: 11, username: "alex", name: "Alex Laurent")

private func draft(of issue: GitLab.Issue, _ edit: (inout GitLab.Issue) -> Void) -> TicketDraft {
    var wanted = issue
    edit(&wanted)
    return TicketDraft(base: issue, wanted: wanted)
}

private func sent<Newer, Answer>(_ outcome: GitLabWriter.Outcome<Newer, Answer>) throws -> Answer {
    guard case .sent(let answer) = outcome else {
        Testing.Issue.record("\(outcome)")
        throw CancellationError()
    }
    return answer
}

/// Each way to write, with what it needs.
enum Writing: CaseIterable, Sendable {
    case change, comment, delete, create

    func run(with writer: GitLabWriter, on issue: GitLab.Issue, knowing: Comments) async throws {
        switch self {
        case .change: _ = try await writer.send(draft(of: issue) { $0.state = "closed" })
        case .comment: _ = try await writer.comment("Vu.", on: issue, knowing: knowing)
        case .delete: try await writer.delete(try #require(knowing.items.last), of: issue)
        case .create: _ = try await writer.create(NewTicket(title: "Un ticket"))
        }
    }
}

@Suite struct WriterTests {
    @Test func thereIsNoWriterWhileTheSwitchIsOff() async throws {
        try await FakeGitLab.with { server in
            let off = try settings(of: server, allowsWriting: false)
            #expect(GitLabWriter(off, token: try server.token, session: server.session) == nil)
            let unset = ProjectSettings(project: try server.project)
            #expect(GitLabWriter(unset, token: try server.token, session: server.session) == nil)
            _ = try writer(of: server)
            #expect(server.requests.isEmpty)
        }
    }

    @Test func aChangeIsSentOnceAfterTheTicketIsReadAgain() async throws {
        try await FakeGitLab.with(writes: true) { server in
            let reader = try reader(of: server)
            let issue = try await reader.issue(1842)
            let labels = try await reader.check()
            var moved = try #require(try settings(of: server).labels.moving(issue, to: .inReview, among: labels))
            moved.assignees = []
            moved.description = moved.description?.replacing("- [ ] Afficher", with: "- [x] Afficher")
            let change = TicketDraft(base: issue, wanted: moved)
            let before = server.requests.count

            let answer = try sent(try await writer(of: server).send(change))

            #expect(lines(server.requests.dropFirst(before)) == ["GET \(issues)/1842", "PUT \(issues)/1842"])
            let put = try #require(server.writes.first)
            #expect(put.headers["PRIVATE-TOKEN"] == FakeGitLab.secret)
            #expect(put.headers["Content-Type"] == "application/json")
            #expect(put.query.isEmpty)
            let description = try #require(moved.description).replacing("\n", with: "\\n")
            #expect(
                body(put) == #"{"add_labels":"statut::en revue","assignee_ids":[0],"description":""# + description
                    + #"","remove_labels":"statut::en cours"}"#)
            #expect(change.missing(in: answer) == [])
            #expect(TicketDifference.between(moved, answer) == [])
            #expect(answer.updatedAt > issue.updatedAt)
            #expect(try await reader.issue(1842) == answer)
        }
    }

    @Test func aTicketIsClosedReopenedAndGivenToSomeone() async throws {
        try await FakeGitLab.with(writes: true) { server in
            let (reader, writer) = try (reader(of: server), writer(of: server))
            let issue = try await reader.issue(1844)
            let closing = draft(of: issue) { $0.state = "closed" }
            let closed = try sent(try await writer.send(closing))
            #expect(closed.isClosed && closed.closedAt != nil)
            let reopening = draft(of: closed) { ($0.state, $0.assignees) = ("opened", [alex]) }
            let reopened = try sent(try await writer.send(reopening))
            #expect(!reopened.isClosed && reopened.assignees == [alex])
            #expect(
                server.writes.map(body) == [
                    #"{"state_event":"close"}"#, #"{"assignee_ids":[11],"state_event":"reopen"}"#,
                ])
        }
    }

    @Test func whatWasSentIsPutBack() async throws {
        try await FakeGitLab.with(writes: true) { server in
            let (reader, writer) = try (reader(of: server), writer(of: server))
            let issue = try await reader.issue(1842)
            let change = draft(of: issue) {
                ($0.state, $0.labels, $0.assignees, $0.description) = ("closed", ["API"], [], "")
            }
            let answer = try sent(try await writer.send(change))
            #expect(answer.description == "" && answer.labels == ["API"])
            let back = try sent(try await writer.send(change.undo(after: answer)))
            #expect(TicketDifference.between(issue, back) == [])
        }
    }

    @Test(
        arguments: [
            ["title": "Autre titre"], ["labels": ["API"]], ["state": "closed"], ["assignees": [Int]()],
            ["description": "Réécrite"], ["due_date": "2026-12-31"],
        ] as [[String: any Sendable]])
    func aTicketThatChangedMeanwhileIsNotWritten(_ theirs: [String: any Sendable]) async throws {
        try await FakeGitLab.with(writes: true) { server in
            let reader = try reader(of: server)
            let issue = try await reader.issue(1842)
            server.change(1842, to: theirs)
            let outcome = try await writer(of: server).send(draft(of: issue) { $0.labels.append("type::bug") })
            #expect(outcome == .changed(try await reader.issue(1842)))
            #expect(server.writes.isEmpty)
        }
    }

    /// A comment changes when the ticket was updated and how many it has, not the ticket.
    @Test func aCommentOfSomeoneElseDoesNotStopAChange() async throws {
        try await FakeGitLab.with(writes: true) { server in
            let issue = try await reader(of: server).issue(1842)
            try server.comment("Je regarde.", on: 1842)
            _ = try sent(try await writer(of: server).send(draft(of: issue) { $0.state = "closed" }))
            #expect(lines(server.writes) == ["PUT \(issues)/1842"])
        }
    }

    @Test func aDraftWithoutAChangeSendsNothing() async throws {
        try await FakeGitLab.with { server in
            let issue = try await reader(of: server).issue(1842)
            let before = server.requests.count
            let outcome = try await writer(of: server).send(TicketDraft(base: issue, wanted: issue))
            #expect(outcome == .sent(issue))
            #expect(server.requests.count == before)
        }
    }

    @Test func aCommentIsSentAfterTheOthersAreReadAgain() async throws {
        try await FakeGitLab.with(writes: true) { server in
            let reader = try reader(of: server)
            let issue = try await reader.issue(1842)
            // What GitLab wrote by itself need not be known.
            let known = Comments(items: try await reader.comments(of: issue).items.filter { !$0.system })
            let before = server.requests.count

            let text = "Vu : 10 % + « frais » / jour."
            let comment = try sent(try await writer(of: server).comment(text, on: issue, knowing: known))

            #expect(
                lines(server.requests.dropFirst(before)) == ["GET \(issues)/1842/notes", "POST \(issues)/1842/notes"])
            let post = try #require(server.writes.first)
            #expect(post.headers["PRIVATE-TOKEN"] == FakeGitLab.secret)
            #expect(post.headers["Content-Type"] == "application/json")
            #expect(body(post) == #"{"body":"Vu : 10 % + « frais » / jour."}"#)
            #expect(comment.body == text && comment.author == alex && !comment.system)
            #expect(try await reader.comments(of: issue).items.last == comment)
        }
    }

    @Test func aCommentWaitsForTheUserToReadTheNewOnes() async throws {
        try await FakeGitLab.with(writes: true) { server in
            let reader = try reader(of: server)
            let writer = try writer(of: server)
            let issue = try await reader.issue(1842)
            let known = try await reader.comments(of: issue)
            let theirs = try server.comment("Attends.", on: 1842)

            let outcome = try await writer.comment("Je livre.", on: issue, knowing: known)

            guard case .changed(let unseen) = outcome else {
                Testing.Issue.record("\(outcome)")
                return
            }
            #expect(unseen.map(\.id) == [theirs] && unseen.map(\.body) == ["Attends."])
            #expect(server.writes.isEmpty)
        }
    }

    /// As when the answer to the first try was lost: the user tries again, knowing what they knew.
    @Test func theSameCommentIsNotSentTwice() async throws {
        try await FakeGitLab.with(writes: true) { server in
            let reader = try reader(of: server)
            let writer = try writer(of: server)
            let issue = try await reader.issue(1842)
            let known = try await reader.comments(of: issue)
            let first = try sent(try await writer.comment("Je livre.", on: issue, knowing: known))
            let second = try await writer.comment("Je livre.", on: issue, knowing: known)
            #expect(second == .changed([first]))
            #expect(server.writes.count == 1)
        }
    }

    @Test func aCommentIsDeleted() async throws {
        try await FakeGitLab.with(writes: true) { server in
            let reader = try reader(of: server)
            let issue = try await reader.issue(1842)
            let comment = try #require(try await reader.comments(of: issue).items.last)
            let before = server.requests.count

            try await writer(of: server).delete(comment, of: issue)

            #expect(lines(server.requests.dropFirst(before)) == ["DELETE \(issues)/1842/notes/902"])
            let delete = try #require(server.writes.first)
            #expect(delete.headers["PRIVATE-TOKEN"] == FakeGitLab.secret && delete.body.isEmpty)
            #expect(try await reader.comments(of: issue).items.map(\.id) == [901])
        }
    }

    @Test func aTicketIsCreatedWithWhatIsSet() async throws {
        try await FakeGitLab.with(writes: true) { server in
            let reader = try reader(of: server)
            let tickets = try await reader.tickets(now: FakeGitLab.now)
            let epic = try #require(TicketList(tickets, rules: FakeGitLab.rules).goals.first?.goal)
            let writer = try writer(of: server)
            let before = server.requests.count

            let full = try await writer.create(
                NewTicket(
                    title: "Exporter", description: "En CSV.", labels: ["API", "statut::en cours"], assignee: alex,
                    goal: epic))
            let bare = try await writer.create(NewTicket(title: "Seul"))

            #expect(lines(server.requests.dropFirst(before)) == ["POST \(issues)", "POST \(issues)"])
            #expect(server.writes.allSatisfy { $0.headers["Content-Type"] == "application/json" })
            #expect(server.writes.allSatisfy { $0.headers["PRIVATE-TOKEN"] == FakeGitLab.secret })
            #expect(
                server.writes.map(body) == [
                    #"{"assignee_ids":[11],"description":"En CSV.","epic_id":61,"labels":"API,statut::en cours","#
                        + #""title":"Exporter"}"#,
                    #"{"title":"Seul"}"#,
                ])
            #expect(full.iid == 1845 && full.title == "Exporter" && full.assignees == [alex])
            #expect(full.epic?.title == epic.title)
            #expect(bare.iid == 1846 && bare.labels.isEmpty && bare.description == nil)
            let listed = try await reader.tickets(now: FakeGitLab.now).issues
            #expect(listed.contains(full) && listed.contains(bare))
        }
    }

    @Test func aTicketIsCreatedInAMilestone() async throws {
        try await FakeGitLab.with(writes: true) { server in
            server.answers { $0.path.hasSuffix("/epics") ? .status(404) : .project }
            let tickets = try await reader(of: server).tickets(now: FakeGitLab.now)
            let milestone = try #require(TicketList(tickets, rules: FakeGitLab.rules).goals.first?.goal)
            server.answers { _ in .project }
            let created = try await writer(of: server).create(NewTicket(title: "Daté", goal: milestone))
            #expect(server.writes.map(body) == [#"{"milestone_id":\#(milestone.number),"title":"Daté"}"#])
            #expect(created.milestone?.title == milestone.title)
        }
    }

    @Test(
        arguments: Writing.allCases,
        [
            (FakeGitLab.Answer.status(403), GitLabProblem.notAllowed), (.status(401), .tokenRefused),
            (.status(422), .serverFailed(status: 422)), (.failure(.notConnectedToInternet), .noNetwork),
            (.failure(.timedOut), .unreachable),
        ])
    func aRefusedWriteSaysWhyAndIsNotTriedAgain(
        _ writing: Writing, _ refusal: (answer: FakeGitLab.Answer, problem: GitLabProblem)
    ) async throws {
        try await FakeGitLab.with(writes: true) { server in
            let reader = try reader(of: server)
            let issue = try await reader.issue(1842)
            let known = try await reader.comments(of: issue)
            server.answers { $0.method == "GET" ? .project : refusal.answer }
            await #expect(throws: refusal.problem) {
                try await writing.run(with: writer(of: server), on: issue, knowing: known)
            }
            #expect(server.writes.count == 1)
        }
    }

    /// The reading that comes before a write can fail too.
    @Test(arguments: [Writing.change, .comment])
    func nothingIsSentWhenTheReadingBeforeFails(_ writing: Writing) async throws {
        try await FakeGitLab.with { server in
            let reader = try reader(of: server)
            let issue = try await reader.issue(1842)
            let known = try await reader.comments(of: issue)
            server.answers { _ in .failure(.notConnectedToInternet) }
            await #expect(throws: GitLabProblem.noNetwork) {
                try await writing.run(with: writer(of: server), on: issue, knowing: known)
            }
        }
    }

    /// 307 keeps the method and the body: followed, it would write on another server, with the token.
    @Test(arguments: Writing.allCases)
    func aWriteNeverFollowsARedirection(_ writing: Writing) async throws {
        try await FakeGitLab.with { other in
            try await FakeGitLab.with(writes: true) { server in
                let reader = try reader(of: server)
                let issue = try await reader.issue(1842)
                let known = try await reader.comments(of: issue)
                let place = "http://\(other.host)/api/v4/projects/42"
                server.answers { $0.method == "GET" ? .project : .status(307, headers: ["Location": place]) }
                await #expect(throws: GitLabProblem.moved) {
                    try await writing.run(with: writer(of: server), on: issue, knowing: known)
                }
                #expect(server.writes.count == 1)
            }
            #expect(other.requests.isEmpty)
        }
    }

    @Test(arguments: Writing.allCases)
    func aWriteThatIsCancelledBeforeItLeavesIsNotSent(_ writing: Writing) async throws {
        try await FakeGitLab.with { server in
            let reader = try reader(of: server)
            let issue = try await reader.issue(1842)
            let known = try await reader.comments(of: issue)
            let writer = try writer(of: server)
            let task = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                try await writing.run(with: writer, on: issue, knowing: known)
            }
            await #expect(throws: CancellationError.self) { try await task.value }
        }
    }

    /// As when the switch goes off while the ticket is read again.
    @Test(arguments: [Writing.change, .comment])
    func aWriteThatIsCancelledWhileItReadsIsNotSent(_ writing: Writing) async throws {
        try await FakeGitLab.with { server in
            let reader = try reader(of: server)
            let issue = try await reader.issue(1842)
            let known = try await reader.comments(of: issue)
            let writer = try writer(of: server)
            let before = server.requests.count
            server.answers { _ in .held }
            let task = Task { try await writing.run(with: writer, on: issue, knowing: known) }
            while server.requests.count == before { try await Task.sleep(for: .milliseconds(5)) }
            task.cancel()
            server.release()
            await #expect(throws: CancellationError.self) { try await task.value }
        }
    }
}
