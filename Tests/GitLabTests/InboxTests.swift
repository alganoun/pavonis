import FakeGitLab
import Foundation
import Testing

@testable import GitLab

/// What the inbox of the made-up project holds, and what each rule takes in or leaves out. Me is Alex Laurent, id 11.
@Suite struct InboxTests {
    private func reader(of server: FakeGitLab, pageSize: Int = 100) throws -> GitLabReader {
        try GitLabReader(project: server.project, token: server.token, session: server.session, pageSize: pageSize)
    }

    private func list(of server: FakeGitLab, pageSize: Int = 100) async throws -> TicketList {
        let tickets = try await reader(of: server, pageSize: pageSize).tickets(now: FakeGitLab.now)
        return TicketList(tickets, rules: FakeGitLab.rules)
    }

    private static let todos = "/api/v4/todos"
    private static let events = "/api/v4/projects/42/events"
    private static let pipelines = "/api/v4/projects/42/pipelines"
    private static let requests = "/api/v4/projects/42/merge_requests"

    /// The inbox of a project where these lists are not those of the made-up one. To-dos are the pending ones.
    private func inbox(
        todos: [String] = [], events: [String] = [], pipelines: [String] = [], requests: [String]? = nil
    ) async throws -> [InboxEntry] {
        var found: [InboxEntry] = []
        try await FakeGitLab.with { server in
            let lists = [
                Self.todos: todos, Self.events: events, Self.pipelines: pipelines, Self.requests: requests,
            ].compactMapValues { $0.map { "[\($0.joined(separator: ","))]" } }
            server.answers { request in
                guard let body = lists[request.path] else { return .project }
                let isDone = request.query["state"] == "done"
                let isMerged = request.query["state"] == "merged"
                return .status(200, body: isDone || isMerged ? "[]" : body)
            }
            found = try #require(try await list(of: server).inbox)
        }
        return found
    }

    private static let alex = #"{"id":11,"username":"alex","name":"Alex Laurent"}"#
    private static let jules = #"{"id":12,"username":"jules","name":"Jules Dorval"}"#

    private func todo(
        _ id: Int, _ action: String = "mentioned", on type: String = "Issue", target: String, body: String = "",
        url: String = "https://gitlab.example/atelier/web", state: String = "pending",
        at date: String = "2026-12-11T10:00:00Z", by author: String = InboxTests.jules
    ) -> String {
        """
        {"id":\(id),"action_name":"\(action)","target_type":"\(type)","target":\(target),"target_url":"\(url)",
        "body":"\(body)","state":"\(state)","created_at":"\(date)","author":\(author)}
        """
    }

    private func comment(
        _ note: Int, on type: String = "Issue", _ iid: Int, by author: String = InboxTests.jules,
        at date: String = "2026-12-11T10:00:00Z", system: Bool = false
    ) -> String {
        """
        {"id":\(note + 1000),"created_at":"\(date)","author":\(author),"note":{"id":\(note),"body":"Vu \(note)",
        "system":\(system),"noteable_type":"\(type)","noteable_iid":\(iid)}}
        """
    }

    private func pipeline(_ id: Int, _ ref: String, at date: String = "2026-12-11T10:00:00Z") -> String {
        """
        {"id":\(id),"ref":"\(ref)","updated_at":"\(date)",
        "web_url":"https://gitlab.example/atelier/web/-/pipelines/\(id)"}
        """
    }

    private func request(
        _ iid: Int, branch: String, by author: String, description: String = "", assignees: String = ""
    ) -> String {
        """
        {"id":\(iid + 70000),"iid":\(iid),"title":"Demande \(iid)","description":"\(description)","state":"opened",
        "source_branch":"\(branch)","target_branch":"main","author":\(author),"assignees":[\(assignees)],
        "updated_at":"2026-12-10T10:00:00Z","web_url":"https://gitlab.example/atelier/web/-/merge_requests/\(iid)"}
        """
    }

    @Test func theMadeUpProjectHasFiveEntriesTheNewestFirst() async throws {
        try await FakeGitLab.with { server in
            let entries = try #require(try await list(of: server).inbox)
            #expect(entries.map(\.id) == ["note 902", "todo 103", "todo 102", "pipeline 5001", "todo 101"])
            #expect(
                entries.map(\.kind) == [
                    .comment, .reviewRequested, .mentioned, .pipelinePassed, .assigned(isRequest: false),
                ])
            #expect(
                entries.map(\.place) == [.ticket(1842), .ticket(1843), .ticket(1844), .ticket(1842), .ticket(1810)])
            #expect(entries.map(\.reference) == ["#1842", "#1843", "#1844", "#1842", "#1810"])
            #expect(entries.map(\.title)[1] == "Déduire les frais de service")
            #expect(
                entries.map { $0.person?.name } == [
                    "Jules Dorval", "Camille Marin", "Nina Simon", nil, "Alex Laurent",
                ])
            // Those of the request for a review and of the assignment are only the titles of their targets.
            #expect(
                entries.map(\.body) == [
                    "Les frais doivent rester hors du montant remboursable, même en cas d’annulation tardive.", nil,
                    "@alex faut-il bloquer aussi les montants à zéro ?", nil, nil,
                ])
            #expect(entries.map(\.isDone) == [false, false, false, true, true])
            #expect(entries[0].page?.absoluteString == "https://gitlab.example/atelier/web/-/issues/1842#note_902")
            #expect(entries[3].page?.absoluteString == "https://gitlab.example/atelier/web/-/pipelines/5001")

            let asked = Dictionary(grouping: server.requests, by: \.path)
            #expect(asked[Self.todos]?.allSatisfy { $0.query["project_id"] == "42" } == true)
            #expect(Set(asked[Self.todos]?.compactMap { $0.query["state"] } ?? []) == ["pending", "done"])
            #expect(asked[Self.events]?.first?.query["action"] == "commented")
            #expect(asked[Self.events]?.first?.query["target_type"] == "note")
            // Fourteen days before the reading.
            #expect(asked[Self.events]?.first?.query["after"] == "2026-11-27")
            #expect(asked[Self.pipelines]?.first?.query["username"] == "alex")
            #expect(asked[Self.pipelines]?.first?.query["status"] == "success")
            #expect(asked[Self.pipelines]?.first?.query["updated_after"] == "2026-11-27T14:40:00Z")
        }
    }

    @Test func everyPageIsReadExceptTheOlderOnesOfWhatIsDone() async throws {
        try await FakeGitLab.with { server in
            let entries = try await list(of: server, pageSize: 1).inbox
            #expect(entries?.count == 5)
            let done = server.requests.filter { $0.path == Self.todos && $0.query["state"] == "done" }
            #expect(done.map { $0.query["page"] } == ["1"])
        }
    }

    @Test func aToDoLeadsToWhatTheListHasAndElseToGitLab() async throws {
        let entries = try await inbox(
            todos: [
                todo(1, on: "WorkItem", target: #"{"iid":1842,"title":"a"}"#),
                todo(2, target: #"{"iid":99,"title":"Ailleurs"}"#, url: "https://gitlab.example/elsewhere"),
                // A listed merge request leads to the ticket of its branch.
                todo(3, on: "MergeRequest", target: #"{"iid":328,"title":"b"}"#),
                todo(4, on: "MergeRequest", target: #"{"iid":400,"title":"Sans ticket"}"#),
                todo(5, on: "MergeRequest", target: #"{"iid":401,"title":"c","description":"Fixes #1801"}"#),
                todo(6, on: "Commit", target: #"{"id":"5f0c1d2e","title":"Un commit"}"#),
                todo(7, on: "Epic", target: "null"),
            ])
        let places = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0.place) })
        #expect(
            places == [
                "todo 1": .ticket(1842), "todo 2": .elsewhere, "todo 3": .ticket(1842), "todo 4": .elsewhere,
                "todo 5": .ticket(1801), "todo 6": .elsewhere, "todo 7": .elsewhere,
            ])
        let other = try #require(entries.first { $0.id == "todo 2" })
        #expect(other.reference == "#99" && other.title == "Ailleurs")
        #expect(other.page?.absoluteString == "https://gitlab.example/elsewhere")
        let commit = try #require(entries.first { $0.id == "todo 6" })
        #expect(commit.reference == nil && commit.title == "Un commit")
    }

    @Test func aListedMergeRequestWithoutATicketHasItsOwnPage() async throws {
        let entries = try await inbox(
            todos: [todo(1, on: "MergeRequest", target: #"{"iid":500,"title":"b"}"#)],
            requests: [request(500, branch: "essai", by: Self.jules)])
        #expect(entries.map(\.place) == [.request(500)])
        #expect(entries.map(\.reference) == ["!500"] && entries.map(\.title) == ["Demande 500"])
    }

    @Test func theActionsOfGitLabHaveTheirKindsAndTheUnknownOnesAreKept() async throws {
        let target = #"{"iid":1842,"title":"a"}"#
        let actions = [
            "directly_addressed", "build_failed", "approval_required", "unmergeable", "review_submitted",
            "review_approved", "review_changes_requested", "marked", "member_access_requested",
        ]
        let entries = try await inbox(
            todos: actions.enumerated().map { todo(10 + $0.offset, $0.element, target: target) }
                + [todo(30, "assigned", on: "MergeRequest", target: #"{"iid":328,"title":"b"}"#)])
        let kinds = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0.kind) })
        #expect(
            (10...18).map { kinds["todo \($0)"] } == [
                .mentioned, .buildFailed, .approvalRequired, .unmergeable, .reviewSubmitted, .reviewApproved,
                .changesRequested, .marked, .other,
            ])
        // It leads to a ticket, and is still about a merge request.
        #expect(kinds["todo 30"] == .assigned(isRequest: true))
        // The CI is nobody, although GitLab names who pushed.
        #expect(entries.first { $0.kind == .buildFailed }?.person == nil)
    }

    @Test func aCommentCountsWhenSomeoneElseWroteItOnWhatIsMine() async throws {
        let mine = request(500, branch: "a", by: Self.alex)
        let assigned = request(501, branch: "b", by: Self.jules, assignees: Self.alex)
        let other = request(502, branch: "c", by: Self.jules)
        let entries = try await inbox(
            events: [
                comment(1, 1842),
                comment(2, 1843),
                comment(3, 1842, by: Self.alex),
                comment(4, 1842, system: true),
                comment(5, on: "MergeRequest", 500),
                comment(6, on: "MergeRequest", 501),
                comment(7, on: "MergeRequest", 502),
                comment(8, on: "Snippet", 1842),
                comment(9, on: "WorkItem", 1810),
            ], requests: [mine, assigned, other])
        #expect(Set(entries.map(\.id)) == ["note 1", "note 5", "note 6", "note 9"])
    }

    @Test func aCommentThatAToDoNamesIsNotThereTwice() async throws {
        let url = "https://gitlab.example/atelier/web/-/issues/1842#note_1"
        let entries = try await inbox(
            todos: [todo(1, target: #"{"iid":1842,"title":"a"}"#, body: "Vu 1", url: url)],
            events: [comment(1, 1842), comment(12, 1842)])
        #expect(Set(entries.map(\.id)) == ["todo 1", "note 12"])
    }

    @Test func aCommentIsDoneOnceIWroteOnTheSameThing() async throws {
        let entries = try await inbox(
            events: [
                comment(1, 1842, at: "2026-12-10T10:00:00Z"),
                comment(2, 1842, by: Self.alex, at: "2026-12-10T11:00:00Z"),
                comment(3, 1842, at: "2026-12-10T12:00:00Z"),
                comment(4, 1810, at: "2026-12-10T09:00:00Z"),
            ])
        #expect(
            Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0.isDone) }) == [
                "note 1": true, "note 3": false, "note 4": false,
            ])
    }

    @Test func aPipelineCountsForMyMergeRequestsAndOnlyTheNewestOfEach() async throws {
        let entries = try await inbox(
            pipelines: [
                pipeline(1, "a", at: "2026-12-10T10:00:00Z"),
                pipeline(2, "a", at: "2026-12-11T10:00:00Z"),
                pipeline(3, "refs/merge-requests/501/head"),
                pipeline(4, "refs/merge-requests/502/merge"),
                pipeline(5, "refs/merge-requests/503/train"),
                pipeline(6, "c"),
                pipeline(7, "main"),
            ],
            requests: [
                request(500, branch: "a", by: Self.alex), request(501, branch: "b", by: Self.alex),
                request(502, branch: "c", by: Self.jules), request(503, branch: "d", by: Self.alex),
            ])
        #expect(Set(entries.map(\.id)) == ["pipeline 2", "pipeline 3", "pipeline 5"])
        #expect(entries.allSatisfy { $0.isDone && $0.person == nil && $0.body == nil })
    }

    @Test func withoutKnowingWhoIAmThereAreOnlyToDos() async throws {
        try await FakeGitLab.with { server in
            server.answers { $0.path == "/api/v4/user" ? .status(403) : .project }
            let entries = try await list(of: server).inbox
            #expect(entries?.map(\.id) == ["todo 103", "todo 102", "todo 101"])
            #expect(!server.requests.contains { $0.path == Self.pipelines })
        }
    }

    @Test func aToDoThatCannotBeReadDoesNotLoseTheOthers() async throws {
        let entries = try await inbox(
            todos: ["{}", "7", todo(1, target: #"{"iid":1842,"title":"a"}"#), #"{"id":2,"target":"text"}"#])
        #expect(entries.map(\.id) == ["todo 1"])
    }

    @Test func whatWasDoneMoreThanTwoWeeksAgoIsGone() async throws {
        try await FakeGitLab.with { server in
            let target = #"{"iid":1842,"title":"a"}"#
            let recent = todo(1, target: target, state: "done", at: "2026-11-28T10:00:00Z")
            let old = todo(2, target: target, state: "done", at: "2026-11-26T10:00:00Z")
            let pending = todo(3, target: target, at: "2026-10-01T10:00:00Z")
            server.answers { request in
                guard request.path == Self.todos else { return .project }
                return .status(200, body: request.query["state"] == "done" ? "[\(recent),\(old)]" : "[\(pending)]")
            }
            let ids = try await list(of: server).inbox?.map(\.id).filter { $0.hasPrefix("todo") }
            #expect(ids == ["todo 1", "todo 3"])
        }
    }

    @Test(arguments: [403, 404])
    func toDosThatGitLabRefusesLeaveTheTicketsToRead(_ status: Int) async throws {
        try await FakeGitLab.with { server in
            server.answers { $0.path == Self.todos ? .status(status) : .project }
            let list = try await list(of: server)
            #expect(list.inbox == nil && list.rows.count == 10)
        }
    }

    @Test func commentsAndPipelinesThatGitLabRefusesLeaveTheToDos() async throws {
        try await FakeGitLab.with { server in
            server.answers { [Self.events, Self.pipelines].contains($0.path) ? .status(403) : .project }
            let entries = try await list(of: server).inbox
            #expect(entries?.map(\.id) == ["todo 103", "todo 102", "todo 101"])
        }
    }

    @Test(arguments: [
        (todos, ["note 902", "pipeline 5001"]), (events, ["todo 103", "todo 102", "pipeline 5001", "todo 101"]),
        (pipelines, ["note 902", "todo 103", "todo 102", "todo 101"]),
    ])
    func aListThatTheServerFailsToGiveLeavesTheOthers(_ path: String, _ left: [String]) async throws {
        try await FakeGitLab.with { server in
            server.answers { $0.path == path ? .status(500) : .project }
            let tickets = try await reader(of: server).tickets(now: FakeGitLab.now)
            let list = TicketList(tickets, rules: FakeGitLab.rules)
            #expect(list.inbox?.map(\.id) == left && list.rows.count == 10)
            #expect(tickets.inboxProblem == .serverFailed(status: 500))
        }
    }

    @Test func aListThatFailsIsTheLastOneOfTheSamePersonOnly() async throws {
        try await FakeGitLab.with { server in
            let reader = try reader(of: server)
            var last = try await reader.tickets(now: FakeGitLab.now)
            #expect(last.inboxProblem == nil)
            server.answers { $0.path == Self.todos ? .status(500) : .project }
            #expect(try await reader.tickets(now: FakeGitLab.now, after: last).inbox == last.inbox)
            last.me = last.members?.first { $0.id != last.me?.id }
            #expect(try await reader.tickets(now: FakeGitLab.now, after: last).inbox?.todos == [])
        }
    }

    @Test(arguments: [
        (FakeGitLab.Answer.status(401), GitLabProblem.tokenRefused), (.status(429), .tooManyRequests(until: nil)),
        (.failure(.notConnectedToInternet), .noNetwork),
    ])
    func aProblemThatIsNotOfOneListStopsTheReading(_ answer: FakeGitLab.Answer, _ problem: GitLabProblem) async throws {
        try await FakeGitLab.with { server in
            server.answers { $0.path == Self.events ? answer : .project }
            await #expect(throws: problem) { try await reader(of: server).tickets(now: FakeGitLab.now) }
        }
    }

    @Test func theInboxIsKeptWithTheTicketsAndAnOlderCacheStillOpens() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try await FakeGitLab.with { server in
            let files = GitLabFiles(folder: folder)
            var tickets = try await reader(of: server).tickets(now: FakeGitLab.now)
            try files.save(tickets, of: "one")
            let kept = try #require(files.tickets(of: "one", in: try server.project))
            #expect(
                TicketList(kept, rules: FakeGitLab.rules).inbox == TicketList(tickets, rules: FakeGitLab.rules).inbox)

            // Without an inbox, the file is what an earlier version wrote.
            tickets.inbox = nil
            try files.save(tickets, of: "one")
            let older = try #require(files.tickets(of: "one", in: try server.project))
            #expect(older.inbox == nil && older.issues.count == 10)
        }
    }
}
