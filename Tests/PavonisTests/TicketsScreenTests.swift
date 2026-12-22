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
