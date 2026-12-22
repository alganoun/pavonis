import FakeGitLab
import Foundation
import Testing

@testable import GitLab

/// The epics and the milestones of the made-up project, and how far they are.
@Suite struct GoalTests {
    private func read(_ server: FakeGitLab, now: Date = FakeGitLab.now) async throws -> Tickets {
        try await GitLabReader(project: server.project, token: server.token, session: server.session).tickets(now: now)
    }

    private func madeUp(_ body: (Tickets) throws -> Void) async throws {
        try await FakeGitLab.with { try body(await read($0)) }
    }

    private func goals(_ tickets: Tickets) -> [GoalProgress] { TicketList(tickets, rules: FakeGitLab.rules).goals }

    private func numbers(_ progress: GoalProgress?) -> [TicketGroup: [Int]] {
        Dictionary(uniqueKeysWithValues: (progress?.groups ?? []).map { ($0.id, $0.rows.map(\.issue.iid)) })
    }

    @Test func theEpicsShowAsOnTheBoard() async throws {
        try await madeUp { tickets in
            let goals = goals(tickets)
            #expect(goals.map(\.goal.title) == ["Paiements", "Réservations"] && goals.map(\.total) == [6, 3])
            let payments = try #require(goals.first)
            #expect(payments.goal.kind == .epic && payments.goal.dueDate == "2026-12-18")
            #expect(payments.goal.author?.name == "Alex Laurent" && payments.goal.description?.isEmpty == false)
            #expect(payments.done == 2 && payments.status == .inProgress)
            #expect(
                numbers(payments) == [.inProgress: [1844, 1842, 1843], .backlog: [1830], .done: [1831, 1829]])
        }
    }

    @Test func aProjectWithoutEpicsShowsItsMilestones() async throws {
        try await FakeGitLab.with { server in
            server.answers { $0.path.hasSuffix("/epics") ? .status(403) : .project }
            let goals = goals(try await read(server))
            #expect(goals.map(\.goal.title) == ["Remboursements", "Haute saison"] && goals.map(\.total) == [6, 3])
            let first = try #require(goals.first)
            #expect(first.goal.kind == .milestone && first.goal.dueDate == "2026-12-18" && first.goal.author == nil)
            #expect(first.goal.description?.isEmpty == false && first.done == 2)
        }
    }

    @Test func onlyOpenGoalsWithATicketShow() async throws {
        try await madeUp { tickets in
            var tickets = tickets
            tickets.epics?[0].state = "closed"
            #expect(goals(tickets).map(\.goal.title) == ["Réservations"])
            // No open epic has a ticket: the milestones take their place, also those kept without their state.
            tickets.epics?.removeLast()
            for index in tickets.issues.indices {
                let isRefund = tickets.issues[index].milestone?.title == "Remboursements"
                tickets.issues[index].milestone?.state = isRefund ? nil : "closed"
            }
            #expect(goals(tickets).map(\.goal.title) == ["Remboursements"])
            for index in tickets.issues.indices { tickets.issues[index].milestone = nil }
            #expect(goals(tickets).isEmpty)
        }
    }

    @Test func theFirstOneDueComesFirstThenTheTitle() async throws {
        try await madeUp { tickets in
            var tickets = tickets
            tickets.epics?[1].dueDate = "2026-02-01"
            #expect(goals(tickets).map(\.goal.title) == ["Réservations", "Paiements"])
            tickets.epics?[0].dueDate = "2026-02-01"
            #expect(goals(tickets).map(\.goal.title) == ["Paiements", "Réservations"])
        }
    }

    @Test func aGoalIsStartedWithItsFirstTicketAndDoneWithItsLast() async throws {
        try await madeUp { tickets in
            var tickets = tickets
            func status() -> TicketStatus? { goals(tickets).first?.status }
            for index in tickets.issues.indices {
                (tickets.issues[index].state, tickets.issues[index].labels) = ("opened", [])
            }
            #expect(status() == .backlog)
            tickets.issues[try #require(tickets.issues.firstIndex { $0.iid == 1842 })].state = "closed"
            #expect(status() == .inProgress)
            for index in tickets.issues.indices { tickets.issues[index].state = "closed" }
            #expect(status() == .done)
        }
    }

    /// Else the progress would go backward as the first tickets get old.
    @Test(arguments: [true, false])
    func theTicketsClosedLongAgoStillCount(_ hasEpics: Bool) async throws {
        try await FakeGitLab.with { server in
            if !hasEpics { server.answers { $0.path.hasSuffix("/epics") ? .status(404) : .project } }
            let tickets = try await read(server, now: FakeGitLab.now.addingTimeInterval(200 * 86400))
            let first = try #require(goals(tickets).first)
            #expect(first.total == 6 && first.done == 2 && tickets.issues.count == 10)
        }
    }

    /// The old tickets of a milestone can be in an open epic that nothing newer names: it takes the place of the
    /// milestones, and must have all of its own tickets too.
    @Test func anEpicFoundInOldTicketsIsReadInFull() async throws {
        try await FakeGitLab.with { server in
            func body(_ tickets: [(iid: Int, epic: Int?, milestone: Int?)], _ state: String) throws -> String {
                let issues = tickets.map { ticket -> [String: Any] in
                    var issue: [String: Any] = [
                        "id": ticket.iid, "iid": ticket.iid, "title": "T", "state": state, "labels": [String](),
                        "assignees": [String](), "created_at": "2026-01-01T00:00:00Z",
                        "updated_at": "2026-01-02T00:00:00Z",
                        "web_url": "https://gitlab.example/atelier/web/-/issues/\(ticket.iid)",
                    ]
                    if let epic = ticket.epic { issue["epic"] = ["id": epic, "iid": 7, "title": "Paiements"] }
                    if let id = ticket.milestone { issue["milestone"] = ["id": id, "iid": 1, "title": "Sprint +1"] }
                    return issue
                }
                return String(decoding: try JSONSerialization.data(withJSONObject: issues), as: UTF8.self)
            }
            let open = try body([(1, nil, 51)], "opened")
            let ofMilestone = try body([(2, 61, 51)], "closed")
            let ofEpic = try body([(2, 61, 51), (3, 61, nil)], "closed")
            server.answers { request in
                guard request.path.hasSuffix("/issues") else { return .project }
                if request.query["state"] == "opened" { return .status(200, body: open) }
                if request.query["epic_id"] == "61" { return .status(200, body: ofEpic) }
                return .status(200, body: request.query["milestone"] == nil ? "[]" : ofMilestone)
            }
            let goals = goals(try await read(server))
            #expect(goals.map(\.id) == ["epic 61"] && goals.first?.total == 2)
            // A server reads a bare "+" as a space.
            #expect(server.requests.contains { $0.rawQuery.contains("milestone=Sprint%20%2B1") })
        }
    }

    @Test func theListShowsTheTicketsOfAGoalAndNamesOneThatIsClosed() async throws {
        try await madeUp { tickets in
            var tickets = tickets
            var view = TicketView()
            view.goals = ["epic 61"]
            func shown() -> [Int] {
                TicketList(tickets, rules: FakeGitLab.rules).groups(for: view).flatMap(\.rows).map(\.issue.iid)
            }
            #expect(shown() == [1844, 1842, 1843, 1830, 1831, 1829])
            tickets.epics?[0].state = "closed"
            let list = TicketList(tickets, rules: FakeGitLab.rules)
            #expect(shown().count == 6 && list.choices(.goal, for: view).map(\.name) == ["Paiements", "Réservations"])
            #expect(list.choices(.goal, for: TicketView()).map(\.name) == ["Réservations"])
            tickets.issues.removeAll { $0.epic?.id == 61 }
            let without = TicketList(tickets, rules: FakeGitLab.rules).choices(.goal, for: view)
            #expect(without.contains { $0.name == "Epic 61" } && Goal.Kind(ofGoal: "milestone 5") == .milestone)
            view.clearFilters()
            #expect(!view.hasFilters && shown().count == 4)
        }
    }
}
