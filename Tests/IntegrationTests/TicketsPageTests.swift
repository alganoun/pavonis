import AppKit
import CloudAgents
import Carbon.HIToolbox
import FakeGitLab
import GitLab
import HerdrCore
import SwiftUI
import Testing

@testable import Pavonis

/// The tickets of a space in a window that is not shown, on a real core and the fake server.
extension AppModelTests {
    /// What the tickets asked to open in the browser.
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
        let server: FakeGitLab
        let dialogs: Dialogs

        var table: NSTableView? { window.firstResponder as? NSTableView }
        var board: BoardKeys.Catcher? { window.firstResponder as? BoardKeys.Catcher }
        /// The keys of the page of a ticket.
        var keys: PageKeys.Catcher? { window.firstResponder as? PageKeys.Catcher }

        /// The numbers of the open tickets, the one on screen last.
        var path: [Int] { model.tickets.entries[space.id]?.path.compactMap(\.ticket) ?? [] }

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
        func escape() throws { try press(kVK_Escape, 27) }
        func keypadEnter() throws { try press(kVK_ANSI_KeypadEnter, 3, .numericPad) }

        func draw() {
            window.layoutIfNeeded()
            window.displayIfNeeded()
        }

        /// Waits until the page of the last of these tickets is drawn and has the keys.
        func expectPage(_ iids: [Int]) async throws {
            try await eventually("the page of \(iids), not \(path)") {
                draw()
                return path == iids && keys != nil
            }
        }

        /// Opens what Return opens, then goes back with Esc to the list or the board.
        func openAndClose(_ iid: Int, with open: () throws -> Void) async throws {
            try open()
            try await expectPage([iid])
            try escape()
            try await eventually("back from \(iid), not \(path)") {
                draw()
                return path == [] && (table != nil || board != nil)
            }
        }

        /// The scroll view of the column of the page: the widest of those that are not a list.
        var pageScroll: NSScrollView? {
            guard let content = window.contentView else { return nil }
            func outer(_ view: NSView) -> [NSScrollView] {
                view.subviews.flatMap { ($0 as? NSScrollView).map { [$0] } ?? outer($0) }
            }
            return outer(content)
                .filter { !($0.documentView is NSTableView) && outer($0.contentView).count < 4 }
                .filter { $0.frame.height > content.bounds.height / 2 }
                .max { $0.frame.width < $1.frame.width }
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

        /// What is in the title bar, without the spaces and what macOS puts there.
        var titleItems: [NSToolbarItem] {
            (window.toolbar?.items ?? []).filter { ($0.view?.frame.width ?? 0) > 0 }
        }

        /// Waits until the title bar has `count` things, all in sight: macOS puts what does not fit in a menu.
        func expectTitleBar(of count: Int, _ what: Testing.Comment) async throws {
            try await eventually(what) {
                draw()
                return titleItems.count == count
            }
            // It moves what does not fit one moment later.
            try await Task.sleep(for: .milliseconds(100))
            draw()
            #expect(titleItems.count == count && titleItems.allSatisfy(\.isVisible), what)
        }

        /// The text view that can be written in, which is the comment field.
        var field: NSTextView? {
            func find(_ view: NSView) -> NSTextView? {
                if let text = view as? NSTextView, text.isEditable { return text }
                return view.subviews.lazy.compactMap(find).first
            }
            return window.contentView.flatMap(find)
        }

        /// ⌘↩, as the window offers it to its buttons.
        func commandReturn() throws {
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
                isARepeat: false, keyCode: UInt16(kVK_Return))
            _ = window.performKeyEquivalent(with: try #require(event))
        }

        /// A key as macOS hands it out, so that what watches the keys of the window sees it. No window is the key one
        /// here, so a key that is left to its view goes no further: `press` types.
        func send(_ key: Int, _ character: Int, _ modifiers: NSEvent.ModifierFlags = []) throws {
            let text = String(try #require(Unicode.Scalar(character)).description)
            NSApplication.shared.sendEvent(
                try #require(
                    NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                        windowNumber: window.windowNumber, context: nil, characters: text,
                        charactersIgnoringModifiers: text, isARepeat: false, keyCode: UInt16(key))))
        }

        /// Waits until the page of a ticket has its comment field.
        func expectField(_ iid: Int) async throws -> NSTextView {
            try await eventually("the comment field of #\(iid)") {
                draw()
                return path.last == iid && field != nil
                    && model.tickets.entries[space.id]?.discussions[iid]?.comments != nil
            }
            return try #require(field)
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
        count: Int? = nil, refused: Bool = false, writing: Bool = false, name: String = "Atelier",
        _ body: (TicketsWindow) async throws -> Void
    ) async throws {
        try await FakeGitLab.with(tickets: count, writes: writing) { server in
            if refused { server.answers { _ in .status(401) } }
            let tickets = SpaceTickets(
                tokens: FakeTokens([server.host: try server.token]), session: server.session, now: { FakeGitLab.now })
            try await TestCore.with { core in
                try await withModel(of: core, tickets: tickets) { model in
                    try await eventually("online") { isOnline(model) }
                    let space = Space(name: name, folder: "/tmp")
                    try await model.editSpaces { $0.add(space) }
                    try await eventually("the space") { model.current?.space?.id == space.id }
                    let settings = ProjectSettings(
                        project: try server.project, labels: FakeGitLab.rules, allowsWriting: writing)
                    try await tickets.save(settings, token: nil, for: space.id)
                    let ending = refused ? SpaceTickets.Reading.failed(.tokenRefused) : .done
                    try await eventually("read") { tickets.entries[space.id]?.reading == ending }

                    let (sidebar, opened, dialogs) = (SidebarState(model: model), Opened(), Dialogs())
                    let view = MainView(model: model, dialogs: dialogs, sidebar: sidebar) { opened.pages.append($0) }
                    let window = HiddenWindow(showing: NSHostingView(rootView: view), isDeferred: false)
                    window.setContentSize(CGSize(width: 1160, height: 740))
                    try await body(
                        TicketsWindow(
                            model: model, core: core, space: space, sidebar: sidebar, window: window, opened: opened,
                            server: server, dialogs: dialogs))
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
            try await tickets.openAndClose(1844, with: tickets.enter)
            try await moves(tickets.up, to: 2)
            try await tickets.openAndClose(1789, with: tickets.enter)

            // « En cours » folds: its three tickets are no longer there to go to.
            tickets.model.tickets.change(tickets.space.id) { $0.folded = [.inProgress] }
            try await tickets.expectList(of: 11, "folded")
            try await moves(tickets.down, to: 5)
            try await tickets.openAndClose(1801, with: tickets.enter)
            #expect(tickets.opened.pages == [], "nothing went to the browser")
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
            try await tickets.openAndClose(1842, with: tickets.enter)
            try tickets.down()
            try tickets.left()
            try await tickets.openAndClose(1810, with: tickets.keypadEnter)
            try tickets.up()
            try await tickets.openAndClose(1830, with: tickets.enter)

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
            try await tickets.openAndClose(1829, with: tickets.enter)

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
            try await tickets.openAndClose(1812, with: tickets.enter)

            // The selected card goes away with its column: the next arrow starts again.
            try await tickets.change(expecting: 2) { $0.folded = [.inReview] }
            try tickets.down()
            try await tickets.openAndClose(1801, with: tickets.enter)
            try tickets.right()
            try await tickets.openAndClose(1831, with: tickets.enter)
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
            try await tickets.openAndClose(1830, with: tickets.enter)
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
            // Then from the page of a ticket, with every key that it takes or leaves.
            try tickets.down()
            try tickets.enter()
            try await eventually("a page") {
                tickets.draw()
                return tickets.keys != nil
            }
            try tickets.press(kVK_ANSI_A, Int(("a" as Unicode.Scalar).value))
            try tickets.enter()
            try tickets.press(kVK_Space, 32)
            try tickets.down()
            try tickets.press(kVK_Tab, 9)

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
            // Three headers and two terminals.
            try await tickets.expectList(of: 5, "the sessions have the keys")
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

    @Test(arguments: [TicketLayout.list, .board])
    func escapeComesBackToTheSameTicketAndTheSameScroll(_ layout: TicketLayout) async throws {
        try await withTickets(count: 1000) { tickets in
            tickets.model.tickets.change(tickets.space.id) { $0.layout = layout }
            tickets.model.page = .tickets
            switch layout {
            case .list: try await tickets.expectList(of: 1004, "the list has the keys")
            case .board: try await tickets.expectBoard("the board has the keys")
            }
            let table = tickets.table
            let scrolled = try #require(layout == .list ? table?.enclosingScrollView : tickets.columns.first)
            var offset: CGFloat { scrolled.documentVisibleRect.minY }
            for _ in 1...30 { try tickets.down() }
            try await eventually("scrolled down") {
                tickets.draw()
                return offset > 0 && (table?.selectedRow ?? 30) == 30
            }
            // Until the scroll is over.
            try await Task.sleep(for: .milliseconds(300))
            tickets.draw()
            let (before, row) = (offset, table?.selectedRow)

            try tickets.enter()
            try await eventually("a page") {
                tickets.draw()
                return tickets.keys != nil
            }
            let first = try #require(tickets.path.last)
            // The list under the page takes neither the keys nor the mouse.
            let content = try #require(tickets.window.contentView)
            let middle = content.convert(CGPoint(x: content.bounds.midX, y: content.bounds.midY), to: content.superview)
            var hit = content.hitTest(middle)
            while let view = hit {
                #expect(view !== scrolled, "the mouse goes to the page")
                hit = view.superview
            }
            try tickets.down()
            try tickets.escape()
            try await eventually("back") {
                tickets.draw()
                return tickets.path == [] && (layout == .list ? tickets.table != nil : tickets.board != nil)
            }
            #expect(offset == before && tickets.table === table && table?.selectedRow == row)
            // The selection is still there: Return opens the same ticket.
            try await tickets.openAndClose(first, with: tickets.enter)
        }
    }

    @Test func aLinkOpensAnotherTicketAndEscapeGoesBackOneStepAtATime() async throws {
        try await withTickets { tickets in
            let model = tickets.model
            model.page = .tickets
            try await tickets.expectList(of: 14, "the list")
            model.tickets.open(1843, in: tickets.space.id)
            try await tickets.expectPage([1843])
            // What the page does with a click on a link.
            let link = try #require(URL(string: "https://gitlab.example/atelier/web/-/issues/1842"))
            #expect(model.tickets.follow(link, in: tickets.space.id) == nil)
            try await tickets.expectPage([1843, 1842])

            // Esc closes the space selector first.
            tickets.sidebar.selector.toggle()
            try await eventually("the search field") {
                tickets.draw()
                return tickets.window.firstResponder is NSTextView
            }
            tickets.window.firstResponder?.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
            #expect(!tickets.sidebar.selector.isOpen)
            try await tickets.expectPage([1843, 1842])

            try tickets.escape()
            try await tickets.expectPage([1843])
            try tickets.escape()
            try await tickets.expectList(of: 14, "the list again")
            #expect(tickets.path == [])

            // Going to the agents and back finds the page.
            model.tickets.open(1842, in: tickets.space.id)
            try await tickets.expectPage([1842])
            model.page = .agents
            try await eventually("no page on the agents") {
                tickets.draw()
                return tickets.keys == nil
            }
            model.page = .tickets
            try await tickets.expectPage([1842])
        }
    }

    @Test func aMergeRequestOpensFromItsListAndEscapeGoesBackOneStepAtATime() async throws {
        try await withTickets { tickets in
            let (model, space) = (tickets.model, tickets.space.id)
            var path: [OpenPage] { model.tickets.entries[space]?.path ?? [] }
            model.page = .tickets
            try await tickets.expectList(of: 14, "the list")
            model.tickets.openRequests(in: space)
            try await eventually("the two merge requests under their titles") {
                tickets.draw()
                return tickets.table?.numberOfRows == 4
            }
            try tickets.down()
            try tickets.enter()
            try await eventually("its page has the keys, not \(path)") {
                tickets.draw()
                return path == [.request(328)] && tickets.keys != nil
            }
            try await eventually("its pipeline") {
                model.tickets.entries[space]?.requests[328]?.details?.pipeline != nil
            }
            // The two buttons of the sidebar, the title, the branch, the menu and the full screen.
            try await tickets.expectTitleBar(of: 6, "the title bar of a merge request")

            model.tickets.open(1842, in: space)
            try await eventually("its ticket") {
                tickets.draw()
                return path == [.request(328), .ticket(1842)] && tickets.keys != nil
            }
            try tickets.escape()
            try await eventually("the merge request again") {
                tickets.draw()
                return path == [.request(328)] && tickets.keys != nil
            }
            try tickets.escape()
            try await eventually("the list again") {
                tickets.draw()
                return path == [] && tickets.table?.numberOfRows == 4
            }
            #expect(tickets.opened.pages == [], "nothing goes to the browser")
        }
    }

    @Test func theLinkedTicketOfACloudAgentOpensHereWhenTheSpaceListsIt() async throws {
        try await withTickets { tickets in
            let (model, space) = (tickets.model, tickets.space.id)
            let project = try #require(model.tickets.entries[space]?.list?.projectPage)
            let address = project.appending(path: "-/issues/1842")
            let agent = CloudAgent(
                id: .init(provider: "p", key: "1842"), name: "Ticket", status: .running,
                repository: .init(host: "gitlab.example", project: "atelier/web"), webURL: address, updatedAt: .now)
            LinkedTicketButton(model: model, agent: agent) { tickets.opened.pages.append($0) }.follow()
            #expect(model.page == .tickets && tickets.path == [1842] && tickets.opened.pages.isEmpty)
        }
    }

    @Test func escapeGoesFromATicketToItsEpicThenToTheList() async throws {
        try await withTickets { tickets in
            let model = tickets.model
            model.page = .tickets
            try await tickets.expectList(of: 14, "the list")
            model.tickets.open(goal: "epic 61", in: tickets.space.id)
            try await tickets.expectPage([])
            let epic = tickets.keys
            model.tickets.open(1842, in: tickets.space.id)
            try await eventually("the ticket has the keys") {
                tickets.draw()
                return tickets.keys != nil && tickets.keys !== epic
            }
            try tickets.escape()
            try await tickets.expectPage([])
            #expect(model.tickets.entries[tickets.space.id]?.goal == "epic 61", "one step at a time")
            try tickets.escape()
            try await tickets.expectList(of: 14, "the list again")
            #expect(model.tickets.entries[tickets.space.id]?.goal == nil)
        }
    }

    /// Stands for a selected text: it has the focus and keeps its keys.
    private final class Keeper: NSView {
        override var acceptsFirstResponder: Bool { true }
        override func keyDown(with event: NSEvent) {}
    }

    @Test func theKeysScrollThePageAlsoAfterAClickInIt() async throws {
        try await withTickets { tickets in
            // The smallest one, so that the page is several screens long.
            tickets.window.setContentSize(CGSize(width: 760, height: 440))
            tickets.model.page = .tickets
            try await tickets.expectList(of: 14, "the list")
            tickets.model.tickets.open(1843, in: tickets.space.id)
            try await tickets.expectPage([1843])
            try await eventually("the description and its comments are drawn") {
                tickets.draw()
                return (tickets.pageScroll?.documentView?.frame.height ?? 0) > 1200
            }
            let page = try #require(tickets.pageScroll)
            var offset: CGFloat { page.documentVisibleRect.minY }
            let top = offset

            @MainActor func press(_ key: Int, _ character: Int, _ what: Testing.Comment, until: () -> Bool)
                async throws
            {
                try tickets.press(key, character, character == 32 ? [] : .function)
                try await eventually("\(what), at \(offset)") {
                    tickets.draw()
                    return until()
                }
            }
            try await press(kVK_DownArrow, NSDownArrowFunctionKey, "a line down") {
                offset == top + Theme.Page.arrowStep
            }
            try await press(kVK_UpArrow, NSUpArrowFunctionKey, "a line up") { offset == top }
            try await press(kVK_Space, 32, "a screen down") { offset > top + 200 }
            let screen = offset
            try await press(kVK_PageDown, NSPageDownFunctionKey, "another screen") { offset > screen }
            try await press(kVK_PageUp, NSPageUpFunctionKey, "a screen back") { offset == screen }
            try await press(kVK_End, NSEndFunctionKey, "the end") { offset > screen }
            let end = offset
            try await press(kVK_DownArrow, NSDownArrowFunctionKey, "no further") { offset == end }
            try await press(kVK_Home, NSHomeFunctionKey, "the top") { offset == top }

            // A text that was selected has the focus: the keys of the page still work, as macOS hands them out.
            let keeper = Keeper()
            page.documentView?.addSubview(keeper)
            #expect(tickets.window.makeFirstResponder(keeper))
            @MainActor func send(_ key: Int, _ character: Int) throws {
                let text = String(try #require(Unicode.Scalar(character)).description)
                NSApplication.shared.sendEvent(
                    try #require(
                        NSEvent.keyEvent(
                            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                            windowNumber: tickets.window.windowNumber, context: nil, characters: text,
                            charactersIgnoringModifiers: text, isARepeat: false, keyCode: UInt16(key))))
            }
            try send(kVK_Space, 32)
            try await eventually("a screen down from the selected text") {
                tickets.draw()
                return offset == screen
            }
            try send(kVK_Escape, 27)
            try await tickets.expectList(of: 14, "Esc goes back from the selected text")
        }
    }

    @Test func aTextBeingWrittenKeepsTheKeysOfThePage() async throws {
        try await withTickets(writing: true) { tickets in
            tickets.window.setContentSize(CGSize(width: 760, height: 440))
            tickets.model.page = .tickets
            try await tickets.expectList(of: 14, "the list")
            tickets.model.tickets.open(1843, in: tickets.space.id)
            let field = try await tickets.expectField(1843)
            try await tickets.expectPage([1843])
            let page = try #require(tickets.pageScroll)
            var offset: CGFloat { page.documentVisibleRect.minY }
            try tickets.send(kVK_End, NSEndFunctionKey, .function)
            try await eventually("the end of the page") {
                tickets.draw()
                return offset > 0
            }

            #expect(tickets.window.makeFirstResponder(field))
            for (key, character) in [(kVK_ANSI_A, 97), (kVK_Space, 32), (kVK_ANSI_B, 98)] {
                try tickets.press(key, character)
            }
            try await eventually("what is typed, not \(field.string)") {
                tickets.draw()
                return field.string == "a b"
            }
            #expect(tickets.model.tickets.entries[tickets.space.id]?.commentDrafts[1843]?.text == "a b")
            let place = offset
            for (key, character) in [
                (kVK_Home, NSHomeFunctionKey), (kVK_UpArrow, NSUpArrowFunctionKey), (kVK_Space, 32),
                (kVK_End, NSEndFunctionKey), (kVK_DownArrow, NSDownArrowFunctionKey),
            ] {
                try tickets.send(key, character, character == 32 ? [] : .function)
            }
            try await Task.sleep(for: .milliseconds(200))
            tickets.draw()
            #expect(abs(offset - place) < Theme.Page.arrowStep / 2, "the page did not scroll: \(offset), \(place)")
            #expect(tickets.window.firstResponder === field && tickets.path == [1843])

            // Esc leaves the field, and only the next one leaves the page.
            try tickets.send(kVK_Escape, 27)
            try await eventually("the page has the keys") {
                tickets.draw()
                return tickets.keys != nil
            }
            #expect(tickets.path == [1843])
            try tickets.send(kVK_Escape, 27)
            try await tickets.expectList(of: 14, "the list has the keys again")
            #expect(tickets.path == [] && tickets.server.writes.isEmpty)
        }
    }

    @Test func commandReturnSendsTheChangeUnlessACommentIsBeingWritten() async throws {
        try await withTickets(writing: true) { tickets in
            let model = tickets.model
            model.page = .tickets
            try await tickets.expectList(of: 14, "the list")
            model.tickets.open(1842, in: tickets.space.id)
            let field = try await tickets.expectField(1842)
            model.tickets.move(1842, to: .inReview, in: tickets.space.id)
            tickets.draw()
            try await Task.sleep(for: .milliseconds(100))

            #expect(tickets.window.makeFirstResponder(field))
            try tickets.press(kVK_ANSI_A, 97)
            try await eventually("the text") {
                tickets.draw()
                return model.tickets.entries[tickets.space.id]?.commentDrafts[1842]?.text == "a"
            }
            try tickets.commandReturn()
            try await eventually("the comment goes") {
                tickets.draw()
                return !tickets.server.writes.isEmpty
            }
            #expect(tickets.server.writes.map(\.method) == ["POST"])
            #expect(model.tickets.entries[tickets.space.id]?.change?.step == .ready, "the change waits")

            try tickets.send(kVK_Escape, 27)
            try await eventually("out of the field") {
                tickets.draw()
                return tickets.keys != nil
            }
            try await Task.sleep(for: .milliseconds(100))
            try tickets.commandReturn()
            try await eventually("the change goes") {
                tickets.draw()
                return tickets.server.writes.map(\.method) == ["POST", "PUT"]
            }
        }
    }

    /// The bar takes its height from the page, never from the window.
    @Test func theBarOfAChangeLeavesTheSmallestWindowAsItIs() async throws {
        try await withTickets(writing: true) { tickets in
            let model = tickets.model
            tickets.window.setContentSize(CGSize(width: 760, height: 440))
            tickets.draw()
            let (frame, selector) = (tickets.window.frame, tickets.sidebar.selector)
            try await eventually("the space button") {
                tickets.draw()
                return selector.anchor != .zero
            }
            let place = selector.anchor
            model.page = .tickets
            try await tickets.expectList(of: 14, "the list")

            @MainActor func settle() async throws {
                for _ in 1...20 {
                    try await Task.sleep(for: .milliseconds(10))
                    tickets.draw()
                }
                #expect(tickets.window.frame == frame && selector.anchor == place, "\(tickets.window.frame)")
            }
            model.tickets.edit(1842, in: tickets.space.id) {
                $0.labels = ["API"]
                $0.assignees = []
                $0.state = "closed"
                $0.description = String(repeating: "- [ ] Une case avec un texte assez long pour la barre\n", count: 20)
            }
            try await settle()
            #expect(tickets.table != nil, "the list keeps the keys")
            tickets.server.change(1842, to: ["title": String(repeating: "Un titre très long ", count: 20)])
            model.tickets.sendChange(in: tickets.space.id)
            try await eventually("asked again") {
                if case .changed = model.tickets.entries[tickets.space.id]?.change?.step { true } else { false }
            }
            try await settle()
            #expect(tickets.server.writes.isEmpty)
        }
    }

    @Test func withTheSwitchOffThePageHasNothingToWriteIn() async throws {
        try await withTickets { tickets in
            tickets.model.page = .tickets
            try await tickets.expectList(of: 14, "the list")
            tickets.model.tickets.open(1842, in: tickets.space.id)
            try await eventually("the comments are read") {
                tickets.draw()
                return tickets.model.tickets.entries[tickets.space.id]?.discussions[1842]?.comments != nil
            }
            try await tickets.expectPage([1842])
            #expect(tickets.field == nil)
        }
    }

    @Test func theKeysGoBackToTheSessionFromACommentBeingWritten() async throws {
        try await withTickets(writing: true) { tickets in
            let model = tickets.model
            let address = try await tickets.core.run(#"while read line; do printf "[got:$line]"; done"#)
            try await tickets.core.place(address, in: tickets.space.id)
            try await show(address, in: model)
            try await startTyping(in: model)

            model.page = .tickets
            try await tickets.expectList(of: 14, "the list")
            model.tickets.open(1842, in: tickets.space.id)
            let field = try await tickets.expectField(1842)
            #expect(tickets.window.makeFirstResponder(field))
            try tickets.press(kVK_ANSI_A, 97)

            #expect(model.typeInShown())
            try await eventually("open to type in") {
                tickets.draw()
                return model.host.takesKeys
            }
            try type("yes\r", in: view(of: model))
            try await eventually("the answer") { screen(of: model).contains("[got:") }
            #expect(screen(of: model).contains("[got:yes]"), "nothing came before: \(screen(of: model))")
            #expect(tickets.window.firstResponder === view(of: model))
        }
    }

    /// The two buttons of the sidebar, the title, the button that adds a ticket and the one of the full screen.
    @Test func theButtonThatAddsATicketLeavesRoomForTheTitle() async throws {
        let name = String(repeating: "Un espace au nom très long ", count: 4)
        try await withTickets(writing: true, name: name) { tickets in
            let model = tickets.model
            tickets.window.setContentSize(CGSize(width: 760, height: 440))
            model.page = .tickets
            try await tickets.expectList(of: 14, "the list")
            try await tickets.expectTitleBar(of: 5, "above the list")
            @MainActor func split(_ view: NSView) -> NSSplitView? {
                view as? NSSplitView ?? view.subviews.lazy.compactMap(split).first
            }
            // The widest sidebar, which leaves the button its `+` only.
            try #require(tickets.window.contentView.flatMap(split)).setPosition(380, ofDividerAt: 0)
            try await eventually("only its +") {
                tickets.draw()
                let items = tickets.titleItems
                return items.count == 5 && (items[3].view?.frame.width ?? 0) <= Theme.NewTicket.shortButton
            }
            try await tickets.expectTitleBar(of: 5, "beside a wide sidebar")
            model.tickets.open(goal: "epic 61", in: tickets.space.id)
            try await tickets.expectTitleBar(of: 5, "above an epic, beside a wide sidebar")
            tickets.sidebar.columns = .detailOnly
            try await tickets.expectTitleBar(of: 5, "above an epic, without the sidebar")
            model.tickets.goBack(tickets.space.id)
            try await tickets.expectTitleBar(of: 5, "above the list, without the sidebar")
        }
    }

    @Test func withTheSwitchOffTheTitleBarOffersNothingMore() async throws {
        try await withTickets { tickets in
            tickets.model.page = .tickets
            try await tickets.expectList(of: 14, "the list")
            try await tickets.expectTitleBar(of: 4, "the buttons of the sidebar, the title and the full screen")
            tickets.model.tickets.open(goal: "epic 61", in: tickets.space.id)
            try await tickets.expectTitleBar(of: 4, "above an epic")
        }
    }

    /// A window that is not on screen shows no sheet, so the sheet is drawn in a window of its own.
    @Test func aTicketIsWrittenInItsSheetThenItsPageOpens() async throws {
        try await withTickets(writing: true) { tickets in
            let model = tickets.model
            model.page = .tickets
            try await tickets.expectList(of: 14, "the list")
            let content = NSHostingView(
                rootView: NewTicketSheet(
                    space: tickets.space, status: .inProgress, goal: nil, tickets: model.tickets))
            let sheet = HiddenWindow(showing: content, isDeferred: false)
            defer { sheet.close() }
            sheet.setContentSize(content.fittingSize)
            @MainActor func field(_ view: NSView) -> NSTextField? {
                if let field = view as? NSTextField, field.isEditable { return field }
                return view.subviews.lazy.compactMap(field).first
            }
            try await eventually("the title has the keys") {
                sheet.layoutIfNeeded()
                sheet.displayIfNeeded()
                return field(content)?.currentEditor() != nil
            }
            let editor = try #require(field(content)?.currentEditor() as? NSTextView)
            editor.insertText("Exporter les reçus", replacementRange: editor.selectedRange())
            try await Task.sleep(for: .milliseconds(100))
            #expect(tickets.server.writes.isEmpty, "nothing before the button")
            sheet.sendEvent(
                try #require(
                    NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                        windowNumber: sheet.windowNumber, context: nil, characters: "\r",
                        charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: UInt16(kVK_Return))))
            try await eventually("the page of the new ticket") { !tickets.path.isEmpty }
            #expect(tickets.server.writes.map(\.method) == ["POST"])
            let body = String(decoding: tickets.server.writes.first?.body ?? Data(), as: UTF8.self)
            #expect(body == #"{"labels":"statut::en cours","title":"Exporter les reçus"}"#)
            let iid = try #require(tickets.path.last)
            #expect(model.tickets.entries[tickets.space.id]?.list?.row(iid)?.group == .inProgress)
        }
    }

    @Test func commentsThatCannotBeReadLeaveTheDescription() async throws {
        try await FakeGitLab.with { server in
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
                    try await eventually("read") { tickets.entries[space.id]?.reading == .done }
                    server.answers { $0.path.hasSuffix("/notes") ? .status(500) : .project }

                    let window = HiddenWindow(
                        showing: NSHostingView(
                            rootView: MainView(model: model, dialogs: Dialogs(), sidebar: SidebarState(model: model))))
                    window.setContentSize(CGSize(width: 1160, height: 740))
                    model.page = .tickets
                    tickets.open(1843, in: space.id)
                    try await eventually("the comments fail") {
                        tickets.entries[space.id]?.discussions[1843]?.problem == .serverFailed(status: 500)
                    }
                    // The description alone is much taller than the window.
                    try await eventually("the description is there") {
                        window.layoutIfNeeded()
                        window.displayIfNeeded()
                        return scrollViews(in: window.contentView).contains {
                            ($0.documentView?.frame.height ?? 0) > 1000
                        }
                    }
                    #expect(tickets.entries[space.id]?.discussions[1843]?.comments == nil)
                    server.answers { _ in .project }
                    tickets.readComments(of: 1843, in: space.id)
                    try await eventually("« Réessayer » reads them") {
                        tickets.entries[space.id]?.discussions[1843]?.comments?.items.count == 2
                    }
                }
            }
        }
    }

    private func scrollViews(in view: NSView?) -> [NSScrollView] {
        (view?.subviews ?? []).flatMap { (($0 as? NSScrollView).map { [$0] } ?? []) + scrollViews(in: $0) }
    }
}
