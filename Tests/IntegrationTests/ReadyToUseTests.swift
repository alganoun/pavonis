import AppKit
import Carbon.HIToolbox
import HerdrCore
import Testing

import class SwiftUI.NSHostingView

@testable import Pavonis

/// A session that the user chooses takes what is typed at once, at the size of the window, unless another window uses it.
extension AppModelTests {
    /// Says its size, then repeats each line that it gets.
    private static let program =
        "stty -echo; echo ready; while read line; do printf \"<<$line $(stty size)>>\"; done"

    /// The size that Core gives to a session that no window has opened.
    private static let untouched = Grid(cols: 200, rows: 120)

    private func size(of address: String, in core: TestCore) async throws -> Grid? {
        try await core.terminal(address).map { Grid(cols: $0.cols, rows: $0.rows) }
    }

    /// The whole grid is in the window, with the normal font.
    private func isWhole(_ model: AppModel) -> Bool {
        guard let view = view(of: model) else { return false }
        return view.font.pointSize == 13 && !model.host.container.scroll.hidesSome
    }

    @Test func aFreeSessionHasTheSizeOfTheWindowAndTakesKeysAtOnce() async throws {
        try await TestCore.with { core in
            let address = try await core.run("echo line 1; echo line 2; " + Self.program)
            #expect(try await size(of: address, in: core) == Self.untouched)
            try await withModel(of: core) { model in
                model.host.container.setFrameSize(CGSize(width: 916, height: 664))
                try await show(address, in: model)
                #expect(model.host.takesKeys)
                #expect(isWhole(model))
                #expect(try await size(of: address, in: core) == model.host.grid)
                #expect(screen(of: model).hasPrefix("line 1"), "from its first line")
                let grid = try #require(model.host.grid)
                try type("hello\r", in: view(of: model))
                try await eventually("the answer") {
                    screen(of: model).contains("<<hello \(grid.rows) \(grid.cols)>>")
                }
            }
        }
    }

    @Test func theLastSessionIsReadyWhenTheAppOpens() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "core.json")
        try await TestCore.with { core in
            let address = try await core.run(Self.program)
            try await withModel(of: core, lastFile: file) { try await show(address, in: $0) }
            try await eventually("nobody uses it") { try await size(of: address, in: core) == Self.untouched }
            try await withModel(of: core, lastFile: file) { model in
                try await eventually("ready to type in") { model.host.takesKeys }
                #expect(model.selection == address && isWhole(model))
                try type("back\r", in: view(of: model))
                try await eventually("the answer") { screen(of: model).contains("<<back ") }
            }
        }
    }

    enum OtherWindow: CaseIterable, Sendable {
        case larger, asThisOne
    }

    /// Another window of the same size is the hard case: the size alone does not tell that it is there.
    @Test(arguments: OtherWindow.allCases)
    func aSessionThatAnotherWindowUsesKeepsItsSizeAndItsKeys(_ window: OtherWindow) async throws {
        try await TestCore.with { core in
            let address = try await core.run(Self.program)
            let (connection, _) = try await CoreConnection.connect(to: core.endpoint)
            defer { connection.disconnect() }
            let recorder = Recorder()
            _ = try await connection.observe(address, handler: recorder.onEvent)
            try await withModel(of: core) { model in
                // What this window asks for, before the other one is there.
                try await show(address, in: model)
                let mine = try #require(model.host.grid)
                model.selection = nil
                try await eventually("left") { recorder.grids.last == Self.untouched }

                let theirs = window == .larger ? Grid(cols: 210, rows: 70) : mine
                let other = try await connection.attach(address, size: theirs) { _ in }
                try await eventually("the size of the other") {
                    recorder.grids.last == theirs && model.items[address] != nil
                }
                let before = recorder.grids
                // The record of the list follows by an event of its own.
                try await Task.sleep(for: .milliseconds(100))

                try await show(address, in: model)
                #expect(model.host.access == .watching && model.host.isUsedElsewhere)
                model.host.container.setFrameSize(CGSize(width: 800, height: 520))
                try type("lost\r", in: view(of: model))
                other.send(keys: Data("theirs\r".utf8))
                try await eventually("the keys of the other") { screen(of: model).contains("<<theirs ") }
                #expect(!screen(of: model).contains("lost"))
                try await eventuallyStays("the size of the other still", for: .milliseconds(300)) {
                    recorder.grids == before
                }

                // The button of the footer.
                #expect(model.canWrite(in: address))
                model.write(in: address)
                try await eventually("typing") { model.host.takesKeys }
                #expect(!model.host.isUsedElsewhere)
                try type("mine\r", in: view(of: model))
                try await eventually("the keys of this window") { screen(of: model).contains("<<mine ") }
                other.close()
            }
        }
    }

    /// Two windows of Pavonis that only opened the session: the first one has it, also before its first key.
    @Test func theFirstOfTwoWindowsKeepsTheSession() async throws {
        try await TestCore.with { core in
            let address = try await core.run(Self.program)
            try await withModel(of: core) { first in
                try await show(address, in: first)
                try await withModel(of: core) { second in
                    second.host.container.setFrameSize(CGSize(width: 700, height: 500))
                    try await show(address, in: second)
                    #expect(second.host.access == .watching && first.host.takesKeys)
                    #expect(second.host.grid == first.host.grid)
                    #expect(try await size(of: address, in: core) == first.host.grid)
                }
            }
        }
    }

    /// Another page is over the session. It stays open, so its program is not resized at each look, and hears nothing.
    @Test func aLookAtAnotherPageKeepsTheSessionAsItIs() async throws {
        try await TestCore.with { core in
            let address = try await core.run(Self.program)
            let (connection, _) = try await CoreConnection.connect(to: core.endpoint)
            defer { connection.disconnect() }
            let recorder = Recorder()
            _ = try await connection.observe(address, handler: recorder.onEvent)
            try await withModel(of: core) { model in
                try await show(address, in: model)
                let (terminal, grids) = (view(of: model), recorder.grids)
                for page in [Page.activity, .tickets, .files] {
                    model.page = page
                    #expect(!model.host.takesKeys)
                    try type("lost\r", in: terminal)
                    // A page can be wider than the terminal was, as the changes without the sidebar.
                    let size = model.host.container.frame.size
                    model.host.container.setFrameSize(CGSize(width: size.width + 200, height: size.height))
                    try await Task.sleep(for: .milliseconds(200))
                    model.host.container.setFrameSize(size)
                    model.show(session: address)
                    #expect(model.page == .agents && model.host.takesKeys && view(of: model) === terminal)
                    try type("kept\r", in: terminal)
                }
                try await eventually("the keys of the session") {
                    screen(of: model).components(separatedBy: "<<kept ").count == 4
                }
                #expect(!screen(of: model).contains("lost"))
                try await eventuallyStays("the same size", for: .milliseconds(200)) { recorder.grids == grids }
            }
        }
    }

    /// In the window of the app: ↑ and ↓ go on in the list, and a click or a shortcut gives the keys to the session.
    @Test func aClickGivesTheKeysToTheSessionAndTheArrowsLeaveThemInTheList() async throws {
        try await TestCore.with { core in
            try await withModel(of: core) { model in
                let sidebar = SidebarState(model: model)
                let window = HiddenWindow(
                    showing: NSHostingView(rootView: MainView(model: model, dialogs: Dialogs(), sidebar: sidebar)),
                    isDeferred: false)
                window.setContentSize(CGSize(width: 1180, height: 760))
                @MainActor func expect(_ what: Testing.Comment, _ condition: () -> Bool) async throws {
                    try await eventually(what) {
                        window.layoutIfNeeded()
                        window.displayIfNeeded()
                        return condition()
                    }
                }
                @MainActor func table(in view: NSView?) -> NSTableView? {
                    (view as? NSTableView) ?? view?.subviews.lazy.compactMap { table(in: $0) }.first
                }
                var addresses: [String] = []
                for count in 1...3 {
                    addresses.append(try await core.run(Self.program))
                    try await eventually("\(count) sessions") { model.items.count == count }
                }
                model.show(session: addresses[0])
                try await expect("the keys in the first one") {
                    model.host.takesKeys && window.firstResponder === view(of: model)
                }

                sidebar.takeKeyboard()
                try await expect("the keys in the list") { window.firstResponder is NSTableView }
                let down = String(try #require(Unicode.Scalar(NSDownArrowFunctionKey)))
                window.sendEvent(
                    try #require(
                        NSEvent.keyEvent(
                            with: .keyDown, location: .zero, modifierFlags: [.function, .numericPad], timestamp: 0,
                            windowNumber: window.windowNumber, context: nil, characters: down,
                            charactersIgnoringModifiers: down, isARepeat: false, keyCode: UInt16(kVK_DownArrow))))
                try await expect("the next one, ready") { model.selection == addresses[1] && model.host.takesKeys }
                #expect(window.firstResponder is NSTableView, "the list goes on")

                // The titles of the agents and of the sessions are above the three.
                try click(4, of: #require(table(in: window.contentView)), in: window)
                try await expect("the keys in the clicked one") {
                    model.selection == addresses[2] && model.host.takesKeys
                        && window.firstResponder === view(of: model)
                }
                try type("clicked\r", in: view(of: model))
                try await eventually("the answer") { screen(of: model).contains("<<clicked ") }
            }
        }
    }
}
