import FakeGitLab
import Foundation
import Testing

@testable import GitLab

/// The list of the tickets of a space, on the made-up project.
@Suite struct TicketListTests {
    private func madeUp(count: Int? = nil, _ body: (Tickets) throws -> Void) async throws {
        try await FakeGitLab.with(tickets: count) { server in
            let reader = try GitLabReader(project: server.project, token: server.token, session: server.session)
            try body(await reader.tickets(now: FakeGitLab.now))
        }
    }

    private func view(_ edit: (inout TicketView) -> Void = { _ in }) -> TicketView {
        var view = TicketView()
        edit(&view)
        return view
    }

    private func numbers(_ groups: [TicketList.Group]) -> [TicketGroup: [Int]] {
        Dictionary(uniqueKeysWithValues: groups.map { ($0.id, $0.rows.map(\.issue.iid)) })
    }

    @Test(arguments: [
        ("https://gitlab.example/a/b/-/issues/12", "https://gitlab.example/a/b"),
        ("https://gitlab.example/a/b/-/work_items/12", "https://gitlab.example/a/b"),
        ("http://127.0.0.1:8929/a/b/issues/12", "http://127.0.0.1:8929/a/b"),
        ("https://gitlab.example/a/b", nil),
    ])
    func theAddressOfATicketSaysThatOfItsProject(_ address: String, _ project: String?) async throws {
        try await madeUp { tickets in
            var issue = try #require(tickets.issues.first)
            issue.webUrl = try #require(URL(string: address))
            #expect(issue.projectPage?.absoluteString == project)
        }
    }

    @Test func theMadeUpProjectShowsAsOnTheBoard() async throws {
        try await madeUp { tickets in
            #expect(tickets.me?.name == "Alex Laurent")
            let groups = TicketList(tickets, rules: FakeGitLab.rules).groups(for: TicketView())
            #expect(groups.map(\.id) == [.inReview, .inProgress, .backlog, .done])
            #expect(
                groups.flatMap(\.rows).map(\.issue.iid)
                    == [1812, 1789, 1844, 1842, 1843, 1801, 1830, 1810, 1831, 1829])
            let refund = try #require(groups.flatMap(\.rows).first { $0.issue.iid == 1842 })
            #expect(refund.priority == .high && refund.type == .task)
            #expect(refund.projects.map(\.name) == ["projet::Paiements"] && refund.mergeRequest?.iid == 328)
            #expect(groups.flatMap(\.rows).filter { $0.mergeRequest != nil }.map(\.issue.iid) == [1842])
        }
    }

    @Test func inAGroupThePriorityComesBeforeTheDateThenTheNumber() async throws {
        try await madeUp { tickets in
            var tickets = tickets
            let dated = try #require(tickets.issues.first { $0.iid == 1842 }).updatedAt
            tickets.issues = tickets.issues.map { issue in
                var issue = issue
                issue.updatedAt = dated
                if issue.iid != 1801 { issue.labels.removeAll { $0.hasPrefix("priorité::") } }
                return issue
            }
            let backlog = TicketList(tickets, rules: FakeGitLab.rules).groups(for: view { $0.stage = .backlog })
            #expect(numbers(backlog) == [.backlog: [1801, 1830, 1810]], "without a priority, the highest number first")
        }
    }

    @Test func theStagesAndMyTickets() async throws {
        try await madeUp { tickets in
            let list = TicketList(tickets, rules: FakeGitLab.rules)
            #expect(
                numbers(list.groups(for: view { $0.stage = .active }))
                    == [.inReview: [1812, 1789], .inProgress: [1844, 1842, 1843]])
            #expect(numbers(list.groups(for: view { $0.stage = .backlog })) == [.backlog: [1801, 1830, 1810]])
            let mine = view { $0.isMine = true }
            #expect(numbers(list.groups(for: mine)) == [.inProgress: [1842], .backlog: [1810], .done: [1829]])

            var unknown = tickets
            unknown.me = nil
            #expect(TicketList(unknown, rules: FakeGitLab.rules).groups(for: mine).isEmpty)
        }
    }

    @Test func aFilterTakesAnyOfItsChoicesAndEveryKindMustMatch() async throws {
        try await madeUp { tickets in
            let list = TicketList(tickets, rules: FakeGitLab.rules)
            func shown(_ edit: (inout TicketView) -> Void) -> [Int] {
                list.groups(for: view(edit)).flatMap(\.rows).map(\.issue.iid)
            }
            #expect(shown { $0.people = ["nour", "camille"] } == [1812, 1789, 1844, 1831])
            #expect(shown { $0.labels = ["type::bug"] } == [1812, 1844, 1810])
            #expect(shown { $0.projects = ["projet::Réservations", "projet::Sécurité"] } == [1812, 1801, 1810])
            #expect(
                shown {
                    $0.people = ["nour", "camille"]
                    $0.labels = ["type::bug"]
                    $0.projects = ["projet::Paiements"]
                } == [1844])
            #expect(shown { $0.labels = ["API"] } == [1842])
        }
    }

    @Test func theFiltersOfferWhatTheProjectHasAndWhatIsStillChosen() async throws {
        try await madeUp { tickets in
            let list = TicketList(tickets, rules: FakeGitLab.rules)
            func names(_ filter: TicketList.Filter, _ view: TicketView = TicketView()) -> [String] {
                list.choices(filter, for: view).map(\.name)
            }
            #expect(names(.person) == ["Alex Laurent", "Camille Marin", "Jules Dorval", "Nour Selmi"])
            #expect(names(.project) == ["Facturation", "Paiements", "Plateforme", "Réservations", "Sécurité"])
            #expect(names(.label).contains("API") && names(.label).contains("statut::en cours"))
            #expect(!names(.label).contains("projet::Paiements"))

            let old = view {
                $0.people = ["gone"]
                $0.projects = ["projet::Ancien"]
            }
            #expect(names(.person, old).contains("gone") && names(.project, old).first == "Ancien")
            var cleared = old
            #expect(cleared.hasFilters)
            cleared.clearFilters()
            #expect(!cleared.hasFilters && names(.person, cleared).count == 4)
        }
    }

    @Test func contradictoryLabelsMakeAGroupOfTheirOwnWhichIsActive() async throws {
        try await madeUp { tickets in
            var tickets = tickets
            let index = try #require(tickets.issues.firstIndex { $0.iid == 1842 })
            tickets.issues[index].labels.append("statut::en revue")
            let list = TicketList(tickets, rules: FakeGitLab.rules)
            #expect(
                list.groups(for: TicketView()).map(\.id)
                    == [.inReview, .inProgress, .contradictory, .backlog, .done])
            #expect(numbers(list.groups(for: view { $0.stage = .active }))[.contradictory] == [1842])
            #expect(numbers(list.groups(for: view { $0.stage = .backlog }))[.contradictory] == nil)
        }
    }

    @Test func theBoardHasAColumnForEachStatusOfTheStageInItsOrder() async throws {
        try await madeUp { tickets in
            let list = TicketList(tickets, rules: FakeGitLab.rules)
            func columns(_ view: TicketView) -> [TicketList.Group] {
                TicketList.columns(of: list.groups(for: view), for: view.stage)
            }
            let all = columns(TicketView())
            #expect(all.map(\.id) == [.backlog, .inProgress, .inReview, .done])
            #expect(
                numbers(all) == [
                    .backlog: [1801, 1830, 1810], .inProgress: [1844, 1842, 1843], .inReview: [1812, 1789],
                    .done: [1831, 1829],
                ])
            #expect(columns(view { $0.stage = .active }).map(\.id) == [.inProgress, .inReview])
            #expect(columns(view { $0.stage = .backlog }).map(\.id) == [.backlog])

            let bugs = columns(view { $0.labels = ["type::bug"] })
            #expect(bugs.map(\.id) == [.backlog, .inProgress, .inReview, .done])
            #expect(numbers(bugs) == [.backlog: [1810], .inProgress: [1844], .inReview: [1812], .done: []])

            #expect(
                columns(view { $0.hidden = [.done] }).map(\.id) == all.map(\.id), "a hidden column is still offered")
        }
    }

    @Test func theColumnOfContradictoryLabelsIsThereOnlyWithTickets() async throws {
        try await madeUp { tickets in
            var tickets = tickets
            let index = try #require(tickets.issues.firstIndex { $0.iid == 1842 })
            tickets.issues[index].labels.append("statut::en revue")
            let list = TicketList(tickets, rules: FakeGitLab.rules)
            func columns(_ view: TicketView) -> [TicketGroup] {
                TicketList.columns(of: list.groups(for: view), for: view.stage).map(\.id)
            }
            #expect(columns(TicketView()) == [.backlog, .inProgress, .inReview, .contradictory, .done])
            #expect(columns(view { $0.stage = .active }) == [.inProgress, .inReview, .contradictory])
            #expect(columns(view { $0.stage = .backlog }) == [.backlog])
            #expect(columns(view { $0.labels = ["type::bug"] }) == [.backlog, .inProgress, .inReview, .done])
        }
    }

    @Test(arguments: [
        ("Closes #1842", true), ("closes: #1842", true), ("Fix #1842.", true), ("This resolved #1842", true),
        ("Implementing #1842", true), ("Closes #12, #1842", true), ("Closes #12 and #1842", true),
        ("Closes #12, and #1842", true), ("Closes issue #1842", true), ("Fixes atelier/web#1842", true),
        ("Closes https://gitlab.example/atelier/web/-/issues/1842", true),
        ("Closes #18420", false), ("Closes #184", false), ("Closes other/project#1842", false),
        ("See #1842", false), ("Refs #1842, closes #12", false), ("Closes #12, see #1842", false),
        ("A prefix #1842", false), ("Closes https://gitlab.example/atelier/web/-/issues/18420", false),
        ("Closes https://gitlab.example/other/project/-/issues/1842", false), ("Closes#1842", false),
    ])
    func aMergeRequestIsShownOnlyOnTheTicketsItCloses(_ description: String, _ closes: Bool) async throws {
        try await madeUp { tickets in
            var tickets = tickets
            tickets.mergeRequests?[0].description = description
            let row = TicketList(tickets, rules: FakeGitLab.rules).rows.first { $0.issue.iid == 1842 }
            #expect((row?.mergeRequest?.iid == 328) == closes)
        }
    }

    @Test func onlyOpenMergeRequestsCountAndTheNewestOneShows() async throws {
        try await madeUp { tickets in
            var tickets = tickets
            func request(of list: TicketList) -> Int? { list.rows.first { $0.issue.iid == 1842 }?.mergeRequest?.iid }
            tickets.mergeRequests?[1].description = "Closes #1842"
            #expect(request(of: TicketList(tickets, rules: FakeGitLab.rules)) == 328, "319 is merged")
            tickets.mergeRequests?[0].description = "Closes #1842"
            tickets.mergeRequests?[1].state = "opened"
            tickets.mergeRequests?.reverse()
            #expect(request(of: TicketList(tickets, rules: FakeGitLab.rules)) == 328)
            tickets.mergeRequests?.removeAll { $0.iid == 328 }
            #expect(request(of: TicketList(tickets, rules: FakeGitLab.rules)) == 319)
            tickets.mergeRequests = []
            #expect(request(of: TicketList(tickets, rules: FakeGitLab.rules)) == nil, "never the branch name")
        }
    }

    @Test func aTicketHasEveryMergeRequestThatClosesItTheNewestFirst() async throws {
        try await madeUp { tickets in
            var tickets = tickets
            tickets.mergeRequests?[1].description = "Closes #1842, closes #1842"
            var list = TicketList(tickets, rules: FakeGitLab.rules)
            #expect(list.row(1842)?.mergeRequests.map(\.iid) == [328, 319])
            #expect(list.row(1842)?.mergeRequest?.iid == 328, "the newest open one")
            #expect(list.row(1829)?.mergeRequests == [] && list.row(9) == nil)
            tickets.mergeRequests?[0].state = "closed"
            list = TicketList(tickets, rules: FakeGitLab.rules)
            #expect(list.row(1842)?.mergeRequests.map(\.iid) == [319] && list.row(1842)?.mergeRequest == nil)
        }
    }

    @Test func theLabelsOfARowAreThoseThatNothingElseTells() async throws {
        try await madeUp { tickets in
            var tickets = tickets
            func labels(_ iid: Int) -> [String]? {
                TicketList(tickets, rules: FakeGitLab.rules).row(iid)?.labels.map(\.name)
            }
            #expect(labels(1842) == ["API"] && labels(1844) == [])
            let refund = try #require(tickets.issues.firstIndex { $0.iid == 1842 })
            tickets.issues[refund].labels += ["statut::en revue", "priorité::basse", "type::bug"]
            #expect(
                labels(1842) == [
                    "priorité::haute", "type::tâche", "statut::en cours", "API", "statut::en revue", "priorité::basse",
                    "type::bug",
                ])
            // Closed, it is done whatever its status labels say.
            tickets.issues[refund].state = "closed"
            #expect(labels(1842)?.contains { $0.hasPrefix("statut::") } == false)
        }
    }

    /// The bounds are dozens of times the measured time: only work that grows with the square of the tickets breaks them.
    @Test func aThousandTicketsAreListedAtOnce() async throws {
        try await madeUp(count: 1000) { tickets in
            #expect(tickets.issues.count == 1000)
            let clock = ContinuousClock()
            var list: TicketList?
            let made = clock.measure { list = TicketList(tickets, rules: FakeGitLab.rules) }
            var shown = 0
            let grouped = clock.measure {
                shown = list?.groups(for: view { $0.labels = ["type::tâche"] }).map(\.rows.count).reduce(0, +) ?? 0
            }
            print("1,000 tickets: list \(made), groups \(grouped)")
            #expect(list?.rows.count == 1000 && shown == 700)
            #expect(made < .seconds(1) && grouped < .milliseconds(250))
        }
    }
}
