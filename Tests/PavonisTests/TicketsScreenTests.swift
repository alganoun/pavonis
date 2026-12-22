import FakeGitLab
import Foundation
import GitLab
import Testing

@testable import Pavonis

/// What the tickets page says when it lists nothing, and how it writes what it lists.
@MainActor
@Suite struct TicketsScreenTests {
    private func read(_ body: (Tickets) throws -> Void) async throws {
        try await FakeGitLab.with { server in
            let reader = try GitLabReader(project: server.project, token: server.token, session: server.session)
            try body(await reader.tickets(now: FakeGitLab.now))
        }
    }

    private func entry(_ tickets: Tickets?, _ view: TicketView = TicketView()) throws -> SpaceTickets.Entry {
        let project = try GitLabProject(host: "gitlab.example", path: "atelier/web")
        var entry = SpaceTickets.Entry(ProjectSettings(project: project, labels: FakeGitLab.rules), view: view)
        entry.tickets = tickets
        return entry
    }

    private func view(_ edit: (inout TicketView) -> Void) -> TicketView {
        var view = TicketView()
        edit(&view)
        return view
    }

    @Test func theFirstReasonForAnEmptyListIsSaid() async throws {
        try await read { tickets in
            func reason(_ entry: SpaceTickets.Entry?, hasSpace: Bool = true, shown: Int = 0) -> NoTickets? {
                NoTickets(hasSpace: hasSpace, entry: entry, shown: shown)
            }
            #expect(reason(nil, hasSpace: false) == .noSpace)
            #expect(reason(nil) == .noProject)

            var unread = try entry(nil)
            #expect(reason(unread) == .reading)
            unread.reading = .running
            #expect(reason(unread) == .reading)
            unread.reading = .failed(.tokenRefused)
            #expect(reason(unread) == .failed(.tokenRefused))
            #expect(reason(unread)?.title == "GitLab · token refusé")

            // What was read before stays, whatever the last reading did.
            var kept = try entry(tickets)
            kept.reading = .failed(.noNetwork)
            #expect(reason(kept, shown: 10) == nil)

            var none = tickets
            none.issues = []
            #expect(reason(try entry(none, view { $0.isMine = true })) == .noTicket)
            #expect(reason(try entry(none))?.text.contains("depuis 90 jours") == true)

            var unknown = tickets
            unknown.me = nil
            let mine = view { $0.isMine = true }
            #expect(reason(try entry(unknown, mine)) == .unknownAccount)
            #expect(reason(try entry(unknown), shown: 10) == nil)

            let filtered = view {
                $0.stage = .active
                $0.labels = ["API"]
            }
            #expect(reason(try entry(tickets, filtered)) == .filtered)
            #expect(reason(try entry(tickets, view { $0.stage = .active })) == .noActive)
            #expect(reason(try entry(tickets, view { $0.stage = .backlog })) == .emptyBacklog)
            #expect(reason(try entry(tickets, mine)) == .noneMine)
        }
    }

    @Test func aBoardWithEveryColumnHiddenSaysSo() async throws {
        try await read { tickets in
            @MainActor func reason(_ edit: (inout TicketView) -> Void) throws -> NoTickets? {
                let entry = try entry(tickets, view(edit))
                let shown = entry.list?.groups(for: entry.view).map(\.rows.count).reduce(0, +) ?? 0
                return NoTickets(hasSpace: true, entry: entry, shown: shown)
            }
            let every: Set<TicketGroup> = [.backlog, .inProgress, .inReview, .done]
            let all = try reason { ($0.layout, $0.hidden) = (.board, every) }
            let list = try reason { $0.hidden = every }
            let one = try reason { ($0.layout, $0.hidden) = (.board, every.subtracting([.done])) }
            // Only the columns of the stage count.
            let active = try reason { ($0.layout, $0.stage, $0.hidden) = (.board, .active, [.inProgress, .inReview]) }
            // Without a ticket, the reason is the one of the list.
            let none = try reason { ($0.layout, $0.hidden, $0.labels) = (.board, every, ["gone"]) }
            #expect(all == .allHidden && active == .allHidden)
            #expect(list == nil, "the list hides none")
            #expect(one == nil && none == .filtered)
        }
    }

    @Test func theArrowsMoveFromCardToCard() {
        let columns = [[1, 2, 3], [4], [5, 6, 7]]
        func target(_ move: BoardMove, from selected: Int?) -> Int? { move.target(from: selected, in: columns) }
        for move in [BoardMove.up, .down, .left, .right] {
            #expect(target(move, from: nil) == 1, "without a selection")
            #expect(target(move, from: 99) == 1, "from a ticket that is not shown")
            #expect(move.target(from: nil, in: []) == nil)
        }
        #expect(target(.down, from: 1) == 2 && target(.up, from: 2) == 1)
        #expect(target(.up, from: 1) == 1 && target(.down, from: 3) == 3, "the ends of a column")
        #expect(target(.right, from: 1) == 4 && target(.right, from: 3) == 4, "the last one of a shorter column")
        #expect(target(.right, from: 4) == 5 && target(.left, from: 6) == 4 && target(.left, from: 4) == 1)
        #expect(target(.left, from: 2) == 2 && target(.right, from: 7) == 7, "the ends of the board")
    }

    @Test func theBoardScrollsByColumnAndNoMoreThanItMust() {
        let scroll = BoardScroll()
        let (column, folded, gap) = (Theme.Board.column, Theme.Board.folded, Theme.Board.gap)
        scroll.widths = [column, folded, column, column]
        let content = scroll.widths.reduce(0, +) + 3 * gap + 2 * Theme.Board.margin
        let width: CGFloat = 600
        func moved(to offset: CGFloat) { scroll.moved(to: .init(offset: offset, width: width, content: content)) }

        moved(to: 0)
        #expect(!scroll.canGoBack && scroll.canGoForward)
        #expect(scroll.offset(stepping: true) == column + gap)
        moved(to: column + gap)
        #expect(scroll.canGoBack && scroll.canGoForward)
        #expect(scroll.offset(stepping: true) == column + folded + 2 * gap)
        #expect(scroll.offset(stepping: false) == 0)
        moved(to: column + folded + 2 * gap)
        #expect(scroll.offset(stepping: true) == content - width, "not past the end")
        moved(to: content - width)
        #expect(scroll.canGoBack && !scroll.canGoForward)
        #expect(scroll.offset(stepping: false) == column + folded + 2 * gap)

        // The first column comes back whole, and the last one only as far as needed.
        #expect(scroll.offset(revealing: 0) == 0)
        #expect(scroll.offset(revealing: 3) == nil, "already in sight")
        moved(to: 0)
        #expect(scroll.offset(revealing: 0) == nil && scroll.offset(revealing: 1) == nil)
        #expect(scroll.offset(revealing: 3) == content - width)

        scroll.moved(to: .init(offset: 0, width: content, content: content))
        #expect(!scroll.canGoBack && !scroll.canGoForward, "everything is in sight")
    }

    @Test func theDateOfATicketSaysTheYearOnlyWhenItIsAnotherOne() throws {
        func date(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
            try #require(Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12)))
        }
        let now = try date(2026, 12, 22)
        #expect(try date(2026, 12, 4).ticketDay(seenAt: now) == "4 déc.")
        #expect(try date(2025, 12, 4).ticketDay(seenAt: now) == "déc. 2025")
    }

    @Test func anAvatarHasTheInitialsOfTheFirstAndLastWords() async throws {
        try await read { tickets in
            var person = try #require(tickets.me)
            #expect(person.initials == "AL")
            person.name = "Jean de la fontaine"
            #expect(person.initials == "JF")
            person.name = "nour"
            #expect(person.initials == "N")
        }
    }

    @Test func onlyAPageOfTheWebIsOpened() throws {
        for (address, opens) in [
            ("https://gitlab.example/a/b/-/issues/1", true), ("HTTP://127.0.0.1:8929/a/b", true),
            ("file:///etc/passwd", false), ("javascript:alert(1)", false), ("ssh://host/x", false),
        ] {
            #expect(try #require(URL(string: address)).isWebPage == opens, "\(address)")
        }
    }
}
