import AppKit
import Carbon.HIToolbox
import HerdrCore
import SwiftUI
import Testing

@testable import Pavonis

/// The sidebar in a window that is not shown, on a real core.
extension AppModelTests {
    private func tableView(in view: NSView) -> NSTableView? {
        (view as? NSTableView) ?? view.subviews.lazy.compactMap { tableView(in: $0) }.first
    }

    /// The view that each row draws its highlight in: it has the size of the row, without the cell around it.
    func contentFrame(of cell: NSView, in table: NSTableView) -> CGRect? {
        if String(describing: Swift.type(of: cell)).contains("SystemHighlightRemover") {
            return table.convert(cell.bounds, from: cell)
        }
        return cell.subviews.lazy.compactMap { contentFrame(of: $0, in: table) }.first
    }

    @Test func theFirstNineTerminalsOfTheSpaceHaveAShortcut() async throws {
        try await TestCore.with { core in
            try await withModel(of: core) { model in
                try await eventually("online") { isOnline(model) }
                try await model.start(["/bin/sh", "-c", "read line"], in: nil)
                for count in 1...10 {
                    try await model.start(in: nil)
                    try await eventually("\(count) terminals") { model.current?.terminals.count == count }
                }
                let terminals = try #require(model.current?.terminals)
                #expect(model.shortcutTerminals == Array(terminals.prefix(9)))
                #expect(model.current?.agents.count == 1, "an agent has none")

                @MainActor func press(_ character: String, _ key: Int) throws -> Bool {
                    model.host.choosesByPlace(
                        try #require(
                            NSEvent.keyEvent(
                                with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                windowNumber: 0, context: nil, characters: character,
                                charactersIgnoringModifiers: character, isARepeat: false, keyCode: UInt16(key))))
                }
                #expect(try press("é", kVK_ANSI_2), "AZERTY")
                #expect(model.selection == terminals[1])
                #expect(try !press("3", kVK_ANSI_3), "a digit is for the menu")
                #expect(model.selection == terminals[1])
            }
        }
    }

    /// Rows of the list once it has drawn them, in a window that is not shown.
    private func expectRows(of model: AppModel, _ count: Int) async throws {
        let hosting = NSHostingView(
            rootView: MainView(model: model, dialogs: Dialogs(), sidebar: SidebarState(model: model)))
        let window = HiddenWindow(showing: hosting)
        window.setContentSize(CGSize(width: 1180, height: 760))
        try await eventually("the list") {
            window.layoutIfNeeded()
            window.displayIfNeeded()
            return tableView(in: hosting)?.numberOfRows == count
        }
    }

    @Test func bothSectionsAreThereWhateverTheSpaceHolds() async throws {
        try await TestCore.with { core in
            try await withModel(of: core) { model in
                try await eventually("online") { isOnline(model) }
                let space = Space(name: "Atelier", folder: "/tmp")
                try await model.editSpaces { $0.add(space) }
                try await eventually("the space") { model.current?.space?.id == space.id }
                // Their titles hold the buttons to add an agent and a terminal, and that of « Cloud » the one of its settings.
                try await expectRows(of: model, 3)
                try await model.start(in: space)
                try await eventually("a terminal") { model.current?.terminals.count == 1 }
                try await expectRows(of: model, 4)
            }
        }
    }

    @Test func theRowsHaveTheSizesOfTheBoard() async throws {
        try await TestCore.with { core in
            try await withModel(of: core) { model in
                try await eventually("online") { isOnline(model) }
                for _ in 1...2 { try await model.start(["/bin/sh", "-c", "read line"], in: nil) }
                for count in 1...2 {
                    try await model.start(in: nil)
                    try await eventually("\(count) terminals") { model.current?.terminals.count == count }
                }
                try await eventually("two agents") { model.current?.agents.count == 2 }
                let hosting = NSHostingView(
                    rootView: MainView(model: model, dialogs: Dialogs(), sidebar: SidebarState(model: model)))
                let window = HiddenWindow(showing: hosting)
                window.setContentSize(CGSize(width: 1180, height: 760))
                var table: NSTableView?
                try await eventually("the list") {
                    window.layoutIfNeeded()
                    window.displayIfNeeded()
                    table = tableView(in: hosting)
                    return table?.numberOfRows == 7
                }
                let list = try #require(table)
                // Row 0 is the title of the agents, 1 and 2 agents, 3 the title of the sessions, 4 and 5 terminals,
                // 6 the title of the cloud agents.
                let width = list.frame.width
                #expect(width == Theme.sidebarWidth)
                for row in [1, 2, 4, 5] {
                    let isAgent = row < 3
                    let cell = try #require(list.view(atColumn: 0, row: row, makeIfNecessary: false))
                    let content = try #require(contentFrame(of: cell, in: list))
                    #expect(content.minX == Theme.Row.margin && content.maxX == width - Theme.Row.margin, "row \(row)")
                    // Half a point is no whole pixel on a screen that is not Retina, as on the pipeline.
                    let height = isAgent ? Theme.Row.agentHeight : Theme.Row.terminalHeight
                    #expect(abs(content.height - height) <= (window.backingScaleFactor < 2 ? 0.5 : 0), "row \(row)")
                    // Two rows are 4 apart.
                    #expect(list.rect(ofRow: row).height == content.height + Theme.Row.spacing, "row \(row)")
                }
                // A title is 16 above the first row, and 24 under the last row of the section before.
                @MainActor func centre(_ row: Int) -> CGFloat { list.rect(ofRow: row).maxY - 14 }
                @MainActor func top(_ row: Int) -> CGFloat { list.rect(ofRow: row).minY + Theme.Row.spacing / 2 }
                @MainActor func bottom(_ row: Int) -> CGFloat { list.rect(ofRow: row).maxY - Theme.Row.spacing / 2 }
                #expect(top(1) - centre(0) == 16 && top(4) - centre(3) == 16)
                #expect(centre(3) - bottom(2) == 24)
            }
        }
    }

    /// Tells what follows the mouse in a view that it came to a place of the window. The real mouse does not move.
    private func bringMouse(to place: CGPoint, in view: NSView) throws {
        for area in view.trackingAreas where view.convert(area.rect, to: nil).contains(place) {
            let event = try #require(
                NSEvent.enterExitEvent(
                    with: .mouseEntered, location: place, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: view.window?.windowNumber ?? 0,
                    context: nil, eventNumber: 0,
                    trackingNumber: Int(bitPattern: Unmanaged.passUnretained(area).toOpaque()),
                    userData: nil))
            (area.owner as? NSResponder)?.mouseEntered(with: event)
        }
        for view in view.subviews { try bringMouse(to: place, in: view) }
    }

    /// The button of a title is the only thing of its size there.
    private func button(in view: NSView) -> CGRect? {
        if view.frame.size == CGSize(width: Theme.Space.x6, height: Theme.Space.x6) {
            return view.convert(view.bounds, to: nil)
        }
        return view.subviews.lazy.compactMap { button(in: $0) }.first
    }

    @Test func noSectionCanBeFoldedAndNoTitleMovesUnderTheMouse() async throws {
        try await TestCore.with { core in
            // No settings there: the section of the cloud agents has a row that says it.
            let cloud = CloudFollowing(file: URL(filePath: "/tmp/pavonis-no-settings-\(UUID().uuidString)"))
            await cloud.follow()
            try await withModel(of: core, cloud: cloud) { model in
                try await eventually("online") { isOnline(model) }
                try await model.start(["/bin/sh", "-c", "read line"], in: nil)
                try await model.start(in: nil)
                let hosting = NSHostingView(
                    rootView: MainView(model: model, dialogs: Dialogs(), sidebar: SidebarState(model: model)))
                let window = HiddenWindow(showing: hosting, isDeferred: false)
                window.setContentSize(CGSize(width: 1180, height: 760))
                @MainActor func draw() {
                    window.layoutIfNeeded()
                    window.displayIfNeeded()
                }
                var table: NSOutlineView?
                try await eventually("three titles, each with a row") {
                    draw()
                    table = tableView(in: hosting) as? NSOutlineView
                    return table?.numberOfRows == 6
                }
                let list = try #require(table)
                // macOS shows its arrow, and moves the button, on what can be folded. It does so in a window on the screen only.
                let foldable = (0..<6).filter { list.isExpandable(list.item(atRow: $0)) }
                #expect(foldable == [])
                for row in [0, 2, 4] {
                    let title = try #require(list.rowView(atRow: row, makeIfNecessary: false))
                    let place = try #require(button(in: title))
                    try bringMouse(to: CGPoint(x: place.midX, y: place.midY), in: title)
                    try await eventuallyStays("the button of row \(row) in its place") {
                        draw()
                        return button(in: title) == place
                    }
                }
            }
        }
    }
}
