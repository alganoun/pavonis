import AppKit
import Carbon.HIToolbox
import FakeGitLab
import GitLab
import HerdrCore
import SwiftUI
import Testing

@testable import Pavonis

/// The inbox in a window that is not shown, on a real core and the fake server.
extension AppModelTests {
    /// Waits until the list has these entries, the keys and this one selected.
    private func expectInbox(
        _ tickets: TicketsWindow, of rows: Int = 5, at row: Int, _ what: Testing.Comment
    ) async throws {
        try await eventually(what) {
            tickets.draw()
            return tickets.table?.numberOfRows == rows && tickets.table?.selectedRow == row
        }
    }

    private func entry(_ tickets: TicketsWindow) throws -> SpaceTickets.Entry {
        try #require(tickets.model.tickets.entries[tickets.space.id])
    }

    /// A click in the middle of a row, as macOS hands it out.
    private func click(_ row: Int, in tickets: TicketsWindow) throws {
        try click(row, of: #require(tickets.table), in: tickets.window)
    }

    func click(_ row: Int, of table: NSTableView, in window: NSWindow) throws {
        let frame = table.rect(ofRow: row)
        let place = table.convert(CGPoint(x: frame.midX, y: frame.midY), to: nil)
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try #require(
                NSEvent.mouseEvent(
                    with: type, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                    pressure: type == .leftMouseDown ? 1 : 0))
        }
        nonisolated(unsafe) let (down, up) = (try event(.leftMouseDown), try event(.leftMouseUp))
        // The end of the click is queued for the table. A loop of its own: posting stops the running one, and the one
        // of the tests must not stop.
        var isDone = false
        RunLoop.main.perform {
            MainActor.assumeIsolated {
                NSApplication.shared.postEvent(up, atStart: false)
                NSApplication.shared.sendEvent(down)
                isDone = true
            }
        }
        while !isDone { RunLoop.main.run(mode: .default, before: .now + 0.05) }
    }

    @Test func theArrowsAndReturnOpenTheTicketOfAnEntryAndEscapeComesBackToIt() async throws {
        try await withTickets { tickets in
            let session = try await tickets.core.run(#"while read line; do printf "[got:$line]"; done"#)
            try await tickets.core.place(session, in: tickets.space.id)
            try await show(session, in: tickets.model)
            try await startTyping(in: tickets.model)

            #expect(tickets.model.toggleInbox())
            #expect(tickets.model.page == .tickets && !tickets.model.host.takesKeys)
            try await expectInbox(tickets, at: 0, "the first entry shows")
            #expect(try entry(tickets).unread == 3, "and stays unread")

            try tickets.down()
            try await expectInbox(tickets, at: 1, "the next one")
            try await eventually("read by choosing it") { try entry(tickets).unread == 2 }
            try tickets.down()
            try tickets.enter()
            try await tickets.expectPage([1844])
            #expect(try entry(tickets).unread == 1)
            try tickets.escape()
            try await expectInbox(tickets, at: 2, "back to the same entry")
            #expect(try entry(tickets).base == .inbox && entry(tickets).path == [])

            try tickets.up()
            try await expectInbox(tickets, at: 1, "and up again")
            try tickets.keypadEnter()
            try await tickets.expectPage([1843])
            try tickets.escape()
            try await expectInbox(tickets, at: 1, "back again")
            #expect(tickets.opened.pages == [], "nothing went to the browser")

            // « Aller » goes back to the agents from the inbox, and to the inbox from a ticket.
            try tickets.enter()
            try await tickets.expectPage([1843])
            #expect(tickets.model.toggleInbox())
            #expect(tickets.model.page == .tickets)
            try await expectInbox(tickets, at: 1, "the inbox again")
            #expect(tickets.model.toggleInbox())
            #expect(tickets.model.page == .agents)

            let read = try await tickets.core.hc("read", session)
            #expect(!read.contains("[got:"), "no key of the inbox reached the session")
        }
    }

    @Test func theEntriesStayInUseWhenTheServerFailsOnAListOfTheInbox() async throws {
        try await withTickets { tickets in
            #expect(tickets.model.toggleInbox())
            try await expectInbox(tickets, at: 0, "the first entry shows")
            try tickets.down()
            try await expectInbox(tickets, at: 1, "the next one")

            tickets.server.answers { $0.path == "/api/v4/todos" ? .status(500) : .project }
            tickets.model.tickets.read(tickets.space.id)
            try await eventually("the problem") {
                try entry(tickets).tickets?.inboxProblem == .serverFailed(status: 500)
            }
            try await expectInbox(tickets, at: 1, "the same entry, with the keys")
            try tickets.down()
            try await expectInbox(tickets, at: 2, "and down again")
        }
    }

    @Test func aClickChoosesAlsoTheEntryThatShowsByDefaultAndANewOneReadsNothing() async throws {
        try await withTickets { tickets in
            #expect(tickets.model.toggleInbox())
            try await expectInbox(tickets, at: 0, "the first entry shows")

            // A newer comment comes in at the top: it shows, and nothing is read for that.
            let newer = """
                [{"id":8001,"created_at":"2026-12-11T14:39:00Z","author":{"id":12,"username":"jules","name":"Jules"},
                "note":{"id":990,"body":"Encore","system":false,"noteable_type":"Issue","noteable_iid":1842}}]
                """
            tickets.server.answers { $0.path == "/api/v4/projects/42/events" ? .status(200, body: newer) : .project }
            tickets.model.tickets.read(tickets.space.id)
            try await eventually("read again") {
                tickets.draw()
                return try entry(tickets).shownInboxEntry?.id == "note 990" && tickets.table?.selectedRow == 0
            }
            try await Task.sleep(for: .milliseconds(100))
            #expect(try entry(tickets).unread == 3 && entry(tickets).inboxMarks == [:])

            try click(0, in: tickets)
            try await eventually("read by a click") { try entry(tickets).inboxMarks == ["note 990": true] }
            try click(2, in: tickets)
            try await eventually("and another one") {
                try entry(tickets).inboxMarks == ["note 990": true, "todo 102": true]
            }
        }
    }

    @Test func theInboxHoldsInTheSmallestWindow() async throws {
        try await withTickets { tickets in
            #expect(tickets.model.toggleInbox())
            tickets.window.setContentSize(CGSize(width: 760, height: 440))
            try await expectInbox(tickets, at: 0, "the list")
            // The two buttons of the sidebar, the title, the count of unread and the full screen.
            try await tickets.expectTitleBar(of: 6, "all in sight")
            let table = try #require(tickets.table)
            let content = try #require(tickets.window.contentView)
            #expect(content.frame.size == CGSize(width: 760, height: 440))
            // Half of the area beside the sidebar at most.
            let area = content.frame.width - table.convert(table.bounds, to: nil).minX
            #expect(table.frame.width <= area / 2 + 1, "\(table.frame.width) of \(area)")
            #expect(table.rect(ofRow: 0).height == 98)
        }
    }

    @Test func withoutAProjectThereIsNoInbox() async throws {
        try await TestCore.with { core in
            try await withModel(of: core) { model in
                try await eventually("online") { isOnline(model) }
                #expect(!model.toggleInbox() && model.page == .agents)
            }
        }
    }
}
