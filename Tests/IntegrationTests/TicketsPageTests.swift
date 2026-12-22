import AppKit
import Carbon.HIToolbox
import FakeGitLab
import GitLab
import HerdrCore
import SwiftUI
import Testing

@testable import Pavonis

/// The tickets of a space in a window that is not shown, on a real core and the fake server.
extension AppModelTests {
    /// What the list of the tickets asked to open.
    private final class Opened {
        var pages: [URL] = []
    }

    @MainActor private struct TicketsWindow {
        let model: AppModel
        let core: TestCore
        let space: Space
        let sidebar: SidebarState
        let window: HiddenWindow
        let opened: Opened

        var table: NSTableView? { window.firstResponder as? NSTableView }
        var board: BoardKeys.Catcher? { window.firstResponder as? BoardKeys.Catcher }

        /// The numbers of the tickets opened so far.
        var numbers: [String] { opened.pages.map(\.lastPathComponent) }

        func press(_ key: Int, _ characters: Int, _ modifiers: NSEvent.ModifierFlags = []) throws {
            let text = String(try #require(Unicode.Scalar(characters)).description)
            window.sendEvent(
                try #require(
                    NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                        windowNumber: window.windowNumber, context: nil, characters: text,
                        charactersIgnoringModifiers: text, isARepeat: false, keyCode: UInt16(key))))
        }

        func down() throws { try press(kVK_DownArrow, NSDownArrowFunctionKey, [.function, .numericPad]) }
        func up() throws { try press(kVK_UpArrow, NSUpArrowFunctionKey, [.function, .numericPad]) }
        func left() throws { try press(kVK_LeftArrow, NSLeftArrowFunctionKey, [.function, .numericPad]) }
        func right() throws { try press(kVK_RightArrow, NSRightArrowFunctionKey, [.function, .numericPad]) }
        func enter() throws { try press(kVK_Return, 13) }
        func keypadEnter() throws { try press(kVK_ANSI_KeypadEnter, 3, .numericPad) }

        func draw() {
            window.layoutIfNeeded()
            window.displayIfNeeded()
        }

        func showBoard() async throws {
            model.tickets.change(space.id) { $0.layout = .board }
            model.page = .tickets
            try await expectBoard("the board has the keys")
        }

        /// Waits until the board is drawn and has the keys.
        func expectBoard(_ what: Testing.Comment) async throws {
            try await eventually(what) {
                draw()
                return board != nil && sideways != nil
            }
        }

        /// The scroll view of the board, and those of its open columns from the left.
        var sideways: NSScrollView? {
            window.contentView.flatMap { scrollViews(in: $0).first { !scrollViews(in: $0.contentView).isEmpty } }
        }
        var columns: [NSScrollView] {
            guard let sideways else { return [] }
            func x(_ view: NSView) -> CGFloat { view.convert(view.bounds, to: nil).minX }
            return scrollViews(in: sideways.contentView).sorted { x($0) < x($1) }
        }

        private func scrollViews(in view: NSView) -> [NSScrollView] {
            view.subviews.flatMap { ($0 as? NSScrollView).map { [$0] } ?? scrollViews(in: $0) }
        }

        /// Changes what is shown, and waits until the board has as many open columns.
        func change(expecting count: Int, _ edit: (inout TicketView) -> Void) async throws {
            model.tickets.change(space.id, edit)
            try await eventually("\(count) open columns, not \(columns.count)") {
                draw()
                return columns.count == count
            }
        }

        /// Waits until the list of the tickets has `rows` rows and the keys.
        func expectList(of rows: Int, _ what: Testing.Comment) async throws {
            try await eventually(what) {
                draw()
                return table?.numberOfRows == rows
            }
        }
    }

    /// The made-up project in a space, with the window on screen.
    private func withTickets(
        count: Int? = nil, refused: Bool = false, _ body: (TicketsWindow) async throws -> Void
    ) async throws {
        try await FakeGitLab.with(tickets: count) { server in
            if refused { server.answers { _ in .status(401) } }
            let tickets = SpaceTickets(
                tokens: FakeTokens([server.host: try server.token]), session: server.session, now: { FakeGitLab.now })
            try await TestCore.with { core in
                try await withModel(of: core, tickets: tickets) { model in
                    try await eventually("online") { isOnline(model) }
                    let space = Space(name: "Atelier", folder: "/tmp")
                    try await model.editSpaces { $0.add(space) }
                    try await eventually("the space") { model.current?.space?.id == space.id }
                    let settings = ProjectSettings(project: try server.project, labels: FakeGitLab.rules)
                    try await tickets.save(settings, token: nil, for: space.id)
                    let ending = refused ? SpaceTickets.Reading.failed(.tokenRefused) : .done
                    try await eventually("read") { tickets.entries[space.id]?.reading == ending }

                    let (sidebar, opened) = (SidebarState(model: model), Opened())
                    let view = MainView(model: model, dialogs: Dialogs(), sidebar: sidebar) { opened.pages.append($0) }
                    let window = HiddenWindow(showing: NSHostingView(rootView: view))
                    window.setContentSize(CGSize(width: 1160, height: 740))
                    try await body(
                        TicketsWindow(
                            model: model, core: core, space: space, sidebar: sidebar, window: window, opened: opened))
                }
            }
        }
    }

    @Test func theArrowsAndReturnGoFromTicketToTicket() async throws {
        try await withTickets { tickets in
            tickets.model.page = .tickets
            // Four headers and ten tickets.
            try await tickets.expectList(of: 14, "the list has the keys")
            let table = try #require(tickets.table)

            @MainActor func moves(_ move: @MainActor () throws -> Void, to row: Int) async throws {
                try move()
                try await eventually("row \(row), not \(table.selectedRow)") { table.selectedRow == row }
            }
            // Row 0 is a header, as are 3, 7 and 11.
            try await moves(tickets.down, to: 1)
            try await moves(tickets.down, to: 2)
            try await moves(tickets.down, to: 4)
            try tickets.enter()
            try await eventually("1844 opens") { tickets.numbers == ["1844"] }
            try await moves(tickets.up, to: 2)
            try tickets.enter()
            try await eventually("1789 opens") { tickets.numbers == ["1844", "1789"] }

            // « En cours » folds: its three tickets are no longer there to go to.
            tickets.model.tickets.change(tickets.space.id) { $0.folded = [.inProgress] }
            try await tickets.expectList(of: 11, "folded")
            try await moves(tickets.down, to: 5)
            try tickets.enter()
            try await eventually("1801 opens") { tickets.numbers.last == "1801" }
        }
    }

    @Test func theArrowsAndReturnGoFromCardToCardOnTheBoard() async throws {
        try await withTickets { tickets in
            try await tickets.showBoard()
            #expect(tickets.columns.count == 4)
            // Backlog: 1801, 1830, 1810. En cours: 1844, 1842, 1843. En revue: 1812, 1789. Terminé: 1831, 1829.
            try tickets.down()
            try tickets.down()
            try tickets.right()
            try tickets.enter()
            try await eventually("1842 opens, not \(tickets.numbers)") { tickets.numbers == ["1842"] }
            try tickets.down()
            try tickets.left()
            try tickets.keypadEnter()
            try await eventually("1810 opens, not \(tickets.numbers)") { tickets.numbers == ["1842", "1810"] }
            try tickets.up()
            try tickets.enter()
            try await eventually("1830 opens, not \(tickets.numbers)") { tickets.numbers.last == "1830" }

            // The last column is out of sight in this window.
            let width = tickets.window.frame.width
            @MainActor func edges(_ column: NSScrollView) -> (left: CGFloat, right: CGFloat) {
                let frame = column.convert(column.bounds, to: nil)
                return (frame.minX, frame.maxX)
            }
            let first = try edges(#require(tickets.columns.first)).left
            #expect(try edges(#require(tickets.columns.last)).right > width)
            try tickets.right()
            try tickets.right()
            try tickets.right()
            try await eventually("the last column comes into sight") {
                tickets.draw()
                return edges(tickets.columns[3]).right <= width
            }
            try tickets.enter()
            try await eventually("1829 opens, not \(tickets.numbers)") { tickets.numbers.last == "1829" }

            try tickets.left()
            try tickets.left()
            try tickets.left()
            try await eventually("and the first one comes back, beside the sidebar") {
                tickets.draw()
                return edges(tickets.columns[0]).left == first
            }
        }
    }

    @Test func theArrowsSkipTheColumnsThatAreFoldedOrHidden() async throws {
        try await withTickets { tickets in
            try await tickets.showBoard()
            try await tickets.change(expecting: 3) { $0.hidden = [.inProgress] }
            try tickets.down()
            try tickets.right()
            try tickets.enter()
            try await eventually("1812 opens, not \(tickets.numbers)") { tickets.numbers == ["1812"] }

            // The selected card goes away with its column: the next arrow starts again.
            try await tickets.change(expecting: 2) { $0.folded = [.inReview] }
            try tickets.down()
            try tickets.enter()
            try await eventually("1801 opens, not \(tickets.numbers)") { tickets.numbers.last == "1801" }
            try tickets.right()
            try tickets.enter()
            try await eventually("1831 opens, not \(tickets.numbers)") { tickets.numbers.last == "1831" }
        }
    }

    @Test func theSpaceSelectorGivesTheKeysBackToTheBoard() async throws {
        try await withTickets { tickets in
            try await tickets.showBoard()
            try tickets.down()
            tickets.sidebar.selector.toggle()
            try await eventually("the search field") {
                tickets.window.layoutIfNeeded()
                return tickets.window.firstResponder is NSTextView
            }
            tickets.sidebar.selector.close()
            try await tickets.expectBoard("the board again")
            // The selection stayed.
            try tickets.down()
            try tickets.enter()
            try await eventually("1830 opens, not \(tickets.numbers)") { tickets.numbers == ["1830"] }
        }
    }

    @Test func theRowsOfTheTicketsHaveTheSizesOfTheBoard() async throws {
        try await withTickets { tickets in
            tickets.model.page = .tickets
            try await tickets.expectList(of: 14, "the list")
            let table = try #require(tickets.table)
            let width = table.convert(table.bounds, to: nil).width
            @MainActor func content(_ row: Int) throws -> CGRect {
                let cell = try #require(table.view(atColumn: 0, row: row, makeIfNecessary: false))
                return try #require(contentFrame(of: cell, in: table))
            }
            let (header, first, second, next) = (try content(0), try content(1), try content(2), try content(3))
            for frame in [header, first, second, next] {
                #expect(frame.minX == Theme.Tickets.margin && frame.maxX == width - Theme.Tickets.margin, "\(frame)")
            }
            // Half a point is no whole pixel on a screen that is not Retina, as on the pipeline.
            let slack: CGFloat = tickets.window.backingScaleFactor < 2 ? 0.5 : 0
            func isNear(_ one: CGFloat, _ other: CGFloat) -> Bool { abs(one - other) <= slack }
            #expect(isNear(header.height, Theme.Tickets.header) && isNear(first.height, Theme.Tickets.row))
            #expect(isNear(first.minY - header.maxY, Theme.Tickets.headerBottom), "\(first.minY - header.maxY)")
            #expect(isNear(second.minY, first.maxY))
            #expect(isNear(next.minY - second.maxY, Theme.Tickets.headerTop), "\(next.minY - second.maxY)")
        }
    }

    @Test(arguments: [TicketLayout.list, .board])
    func noKeyReachesASessionFromTheTickets(_ layout: TicketLayout) async throws {
        try await withTickets { tickets in
            let model = tickets.model
            let address = try await tickets.core.run(#"while read line; do printf "[got:$line]"; done"#)
            try await tickets.core.place(address, in: tickets.space.id)
            try await show(address, in: model)
            try await startTyping(in: model)
            let typed = try #require(view(of: model))

            model.tickets.change(tickets.space.id) { $0.layout = layout }
            model.page = .tickets
            #expect(model.host.access == .watching)
            switch layout {
            case .list: try await tickets.expectList(of: 14, "the list has the keys")
            case .board: try await tickets.expectBoard("the board has the keys")
            }
            // Neither the terminal that was typed in, nor the one that now watches, nor the window sends anything.
            typed.send(txt: "old\r")
            try await eventually("watched again") { model.host.phase == .live }
            try type("new\r", in: view(of: model))
            try tickets.press(kVK_ANSI_A, Int(("a" as Unicode.Scalar).value))
            try tickets.enter()

            #expect(model.typeInShown(), "⌥⌘→ brings the session back")
            #expect(model.page == .agents)
            try await eventually("open to type in") { model.host.takesKeys }
            try type("yes\r", in: view(of: model))
            try await eventually("the answer") { screen(of: model).contains("[got:") }
            #expect(screen(of: model).contains("[got:yes]"), "nothing came before: \(screen(of: model))")
        }
    }

    @Test func whatShowsASessionLeavesTheTickets() async throws {
        try await withTickets { tickets in
            let model = tickets.model
            try await model.start(in: tickets.space)
            try await eventually("a terminal") { model.current?.terminals.count == 1 }
            let terminal = try #require(model.current?.terminals.first)

            model.page = .tickets
            #expect(model.showSession(1) && model.page == .agents && model.selection == terminal)
            model.page = .tickets
            model.show(session: terminal)
            #expect(model.page == .agents, "the same session again, as with ⌘1")

            model.page = .tickets
            try await model.start(in: tickets.space)
            try await eventually("the new session, on screen to type in") {
                tickets.window.layoutIfNeeded()
                return model.page == .agents && model.selection != terminal && model.host.takesKeys
            }

            // ⌥⌘← gives the keys to the list of the sessions, which was not on screen.
            model.page = .tickets
            try await tickets.expectList(of: 14, "the tickets have the keys")
            tickets.sidebar.takeKeyboard()
            // Two headers and two terminals.
            try await tickets.expectList(of: 4, "the sessions have the keys")
            #expect(model.page == .agents)
        }
    }

    @Test func theSpaceSelectorGivesTheKeysBackToTheTickets() async throws {
        try await withTickets { tickets in
            tickets.model.page = .tickets
            try await tickets.expectList(of: 14, "the list has the keys")
            tickets.sidebar.selector.toggle()
            try await eventually("the search field") {
                tickets.window.layoutIfNeeded()
                return tickets.window.firstResponder is NSTextView
            }
            tickets.sidebar.selector.close()
            try await tickets.expectList(of: 14, "the list again")

            // Another space, without a project, then back: the window stays on the tickets.
            let other = Space(name: "Docs", folder: "/tmp")
            try await tickets.model.editSpaces { $0.add(other) }
            try await eventually("two spaces") { tickets.model.sections.count == 2 }
            tickets.model.show(section: other.id)
            try await eventually("no list") {
                tickets.window.layoutIfNeeded()
                return tickets.table == nil
            }
            #expect(tickets.model.page == .tickets)
            tickets.model.show(section: tickets.space.id)
            try await tickets.expectList(of: 14, "the list of this space has the keys")
        }
    }

    /// The card that says why once made the page taller than the window, sidebar included.
    @Test func theSidebarStaysInPlaceWhenGitLabRefuses() async throws {
        try await withTickets(refused: true) { tickets in
            let selector = tickets.sidebar.selector
            try await eventually("the space button") {
                tickets.window.layoutIfNeeded()
                return selector.anchor != .zero
            }
            let place = selector.anchor
            tickets.model.page = .tickets
            // Long enough for a few turns of the layout: nothing says when it is over.
            for _ in 1...20 {
                try await Task.sleep(for: .milliseconds(10))
                tickets.window.layoutIfNeeded()
                tickets.window.displayIfNeeded()
            }
            #expect(selector.anchor == place, "\(selector.anchor), not \(place)")
        }
    }

    @Test func aThousandTicketsAreListedAndMovedThrough() async throws {
        try await withTickets(count: 1000) { tickets in
            let clock = ContinuousClock()
            var start = clock.now
            tickets.model.page = .tickets
            try await tickets.expectList(of: 1004, "the list")
            print("1,000 tickets: the list shows in \(clock.now - start)")
            let table = try #require(tickets.table)
            try tickets.down()
            try await eventually("the first ticket") { table.selectedRow == 1 }
            var steps: [Duration] = []
            for _ in 1...20 {
                let row = table.selectedRow
                start = clock.now
                try tickets.down()
                try await eventually("the next one") {
                    tickets.window.layoutIfNeeded()
                    tickets.window.displayIfNeeded()
                    return table.selectedRow > row
                }
                steps.append(clock.now - start)
            }
            print("1,000 tickets: a step takes \(steps.sorted()[10]) (median), \(steps.sorted()[19]) at most")
        }
    }

    @Test func aThousandTicketsAreShownOnTheBoardAndMovedThrough() async throws {
        try await withTickets(count: 1000) { tickets in
            let clock = ContinuousClock()
            var start = clock.now
            try await tickets.showBoard()
            print("1,000 tickets: the board shows in \(clock.now - start)")
            let column = try #require(tickets.columns.first)
            var offset: CGFloat { column.documentVisibleRect.minY }
            #expect(offset == 0)
            // Down to the bottom of what is in sight: from there each step scrolls, so its end can be seen.
            for _ in 1...10 { try tickets.down() }
            try await eventually("the column follows the selection") {
                tickets.draw()
                return offset > 0
            }
            var steps: [Duration] = []
            for _ in 1...20 {
                let before = offset
                start = clock.now
                try tickets.down()
                try await eventually("the next one") {
                    tickets.draw()
                    return offset > before
                }
                steps.append(clock.now - start)
            }
            print("1,000 tickets: a board step takes \(steps.sorted()[10]) (median), \(steps.sorted()[19]) at most")
        }
    }
}
