import AppKit
import Carbon.HIToolbox
import FakeGitLab
import Files
import GitLab
import HerdrCore
import SwiftTerm
import SwiftUI
import Testing

@testable import Pavonis

/// The activity page in a window that is not shown, on a real core.
extension AppModelTests {
    /// The window of the model, and what a test reads and sends there.
    @MainActor struct ActivityWindow {
        let model: AppModel
        let window: HiddenWindow
        let sidebar: SidebarState

        init(_ model: AppModel) {
            self.model = model
            sidebar = SidebarState(model: model)
            let view = MainView(model: model, dialogs: Dialogs(), sidebar: sidebar, openPage: { _ in })
            window = HiddenWindow(showing: NSHostingView(rootView: view), isDeferred: false)
            window.setContentSize(CGSize(width: 1160, height: 740))
        }

        /// The keys of the page.
        var keys: PageKeys.Catcher? { window.firstResponder as? PageKeys.Catcher }
        var split: NSSplitView? { find(NSSplitView.self) }

        private func find<V: NSView>(_ type: V.Type, in view: NSView? = nil) -> V? {
            guard let view = view ?? window.contentView else { return nil }
            return view as? V ?? view.subviews.lazy.compactMap { find(type, in: $0) }.first
        }

        func draw() {
            window.layoutIfNeeded()
            window.displayIfNeeded()
        }

        func expect(_ what: Testing.Comment, _ condition: () -> Bool) async throws {
            try await eventually(what) {
                draw()
                return condition()
            }
        }

        func escape() throws {
            NSApplication.shared.sendEvent(
                try #require(
                    NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                        windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
                        charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: UInt16(kVK_Escape))))
        }

        /// What is in the title bar, without the spaces and what macOS puts there.
        var titleItems: [NSToolbarItem] {
            (window.toolbar?.items ?? []).filter { ($0.view?.frame.width ?? 0) > 0 }
        }

        /// The two buttons of the sidebar, the title, the state of the connection and the full screen, all in sight:
        /// macOS puts what does not fit in a menu.
        func expectTitleBar(_ what: Testing.Comment, items: Int = 6) async throws {
            try await expect(what) { titleItems.count == items }
            // It moves what does not fit one moment later.
            try await Task.sleep(for: .milliseconds(100))
            draw()
            #expect(titleItems.count == items && titleItems.allSatisfy(\.isVisible), what)
        }
    }

    /// An agent that reports a status, then repeats what it gets. Without a space, it stays outside any.
    private func agent(
        _ core: TestCore, _ name: String, _ state: String?, in space: Space?, asking question: String? = nil
    ) async throws -> String {
        let message = question.map { ":msg=" + Data($0.utf8).base64EncodedString() } ?? ""
        let report = state.map { #"printf '\033]7501;state=\#($0):app=claude-code\#(message)\007'; "# } ?? ""
        let address = try await core.run(report + #"while read line; do printf "[\#(name):$line]"; done"#)
        if state == nil { try await core.hc("label", address, "\(TerminalRecord.agentLabel)=yes") }
        if let space { try await core.place(address, in: space.id) }
        return address
    }

    private func threeSpaces(_ model: AppModel) async throws -> [Space] {
        let spaces = ["Atelier", "Docs", "Search"].map { Space(name: $0, folder: "/tmp") }
        try await eventually("online") { isOnline(model) }
        try await model.editSpaces { list in spaces.forEach { list.add($0) } }
        return spaces
    }

    @Test func answeringFromTheActivityPageLeadsToTheRightSession() async throws {
        try await TestCore.with { core in
            try await withModel(of: core) { model in
                let spaces = try await threeSpaces(model)
                var waiting: [String] = []
                for (name, space) in zip(["a", "b", "c"], spaces) {
                    waiting.append(
                        try await agent(core, name, "blocked", in: space, asking: "Question \(name) ?"))
                    try await eventually("\(name) waits, after those before") {
                        model.activity.waiting.map(\.id) == waiting
                            && model.activity.waiting.last?.space == space
                    }
                }
                let working = try await agent(core, "w", "working", in: spaces[0])
                try await eventually("one works") { model.activity.groups.map { $0.agents.map(\.id) } == [[working]] }
                #expect(
                    model.activity.waiting.map(\.item.question) == ["Question a ?", "Question b ?", "Question c ?"])

                let page = ActivityWindow(model)
                try await show(waiting[0], in: model)
                model.toggleActivity()
                try await page.expect("the page has the keys") { page.keys != nil }
                #expect(model.page == .activity && model.listed == nil && model.host.access == .watching)

                /// From the page: the session in its space, open to type in, and what is typed goes there.
                @MainActor func answer(_ address: String, in space: Space, typing line: String, as name: String)
                    async throws
                {
                    model.answer(address)
                    #expect(model.selection == address && model.page == .agents && model.currentSpace == space)
                    #expect(model.host.access == .typing)
                    try await page.expect("the keys in \(name)") {
                        model.host.takesKeys && page.window.firstResponder === view(of: model)
                    }
                    try type("\(line)\r", in: view(of: model))
                    try await eventually("\(line) in \(name)") { screen(of: model).contains("[\(name):\(line)]") }
                }

                try await answer(waiting[2], in: spaces[2], typing: "oui", as: "c")

                // The same one, which is the shown session now.
                model.toggleActivity()
                #expect(model.page == .activity && model.host.access == .watching)
                try await page.expect("the page has the keys again") {
                    page.keys != nil && model.host.phase == .live
                }
                try await answer(waiting[2], in: spaces[2], typing: "encore", as: "c")

                for other in [waiting[0], waiting[1], working] {
                    let read = try await core.hc("read", other)
                    #expect(!read.contains("oui") && !read.contains("encore"), "typed in one session only")
                }

                // Without the core, nothing can be typed: the session is shown.
                model.toggleActivity()
                try await core.stop()
                try await eventually("the loss") { model.lostAt != nil }
                model.answer(waiting[1])
                #expect(model.selection == waiting[1] && model.page == .agents && model.currentSpace == spaces[1])
                #expect(model.host.access == .watching)
                try await core.start()
            }
        }
    }

    @Test func escapeGoesBackAndASessionThatGoesAwayLeavesTheActivityPage() async throws {
        try await TestCore.with { core in
            try await withModel(of: core) { model in
                let spaces = try await threeSpaces(model)
                let shown = try await agent(core, "a", "idle", in: spaces[0])
                let asking = try await agent(core, "b", "blocked", in: spaces[1])
                try await eventually("both") {
                    model.activity.waiting.map(\.space) == [spaces[1]] && model.items[shown]?.status == .idle
                }

                let page = ActivityWindow(model)
                try await show(shown, in: model)
                model.toggleActivity()
                try await page.expect("the page has the keys") { page.keys != nil }
                try page.escape()
                #expect(model.page == .agents && model.selection == shown)
                try await page.expect("the keys on the terminal") { page.window.firstResponder === view(of: model) }
                model.toggleActivity()
                model.toggleActivity()
                #expect(model.page == .agents && page.window.firstResponder === view(of: model))

                model.toggleActivity()
                try await core.hc("kill", asking)
                try await eventually("ended") {
                    model.activity.waiting.isEmpty && model.activity.groups.last?.agents.map(\.id) == [asking]
                }
                try await model.close(asking)
                try await eventually("gone from the page") {
                    model.activity.groups.flatMap(\.agents).map(\.id) == [shown]
                }
                #expect(model.page == .activity && model.selection == shown)

                try await core.hc("kill", shown)
                try await eventually("ended too") { model.items[shown]?.isLive == false }
                try await model.close(shown)
                try await eventually("no session left") { model.selection == nil }
                #expect(model.page == .activity && model.activity.groups.isEmpty)
                try await page.expectTitleBar("with no agent")

                // A click on a row of the sidebar shows its session.
                let shell = try await core.run("sleep 60")
                try await eventually("a terminal") { model.items[shell] != nil }
                model.listed = .session(shell)
                #expect(model.page == .agents && model.selection == shell)
            }
        }
    }

    @Test func theActivityPageDrawsInTheSmallestWindowAndInTheOneOfTheBoard() async throws {
        try await TestCore.with { core in
            try await withModel(of: core) { model in
                let spaces = try await threeSpaces(model)
                let long = "Les 12 € de frais de service doivent-ils rester non remboursables ? "
                let states: [(String, String?, Space?, String?)] = [
                    ("q", "blocked", spaces[0], String(repeating: long, count: 8)), ("s", "blocked", nil, nil),
                    ("w", "working", spaces[0], nil), ("d", "done", spaces[1], nil), ("i", "idle", spaces[2], nil),
                    ("e", "error", spaces[2], nil), ("n", nil, spaces[1], nil), ("k", "idle", spaces[0], nil),
                ]
                var addresses: [String] = []
                for (name, state, space, question) in states {
                    addresses.append(try await agent(core, name, state, in: space, asking: question))
                }
                try await eventually("all there") { addresses.allSatisfy { model.items[$0] != nil } }
                try await core.hc("kill", addresses[7])
                try await eventually("every group") {
                    model.activity.waiting.count == 2 && model.activity.groups.count == 6
                }

                let page = ActivityWindow(model)
                model.toggleActivity()
                for size in [CGSize(width: 760, height: 440), CGSize(width: 1160, height: 740)] {
                    page.window.setContentSize(size)
                    try await page.expect("the page at \(size)") { page.keys != nil }
                    try await page.expectTitleBar("at \(size)")
                    #expect(page.window.contentView?.frame.size == size, "the page asks for no more room")
                }
                page.window.setContentSize(CGSize(width: 760, height: 440))
                try #require(page.split).setPosition(380, ofDividerAt: 0)
                try await page.expectTitleBar("beside the widest sidebar")
                page.sidebar.columns = .detailOnly
                try await page.expectTitleBar("without the sidebar")
                page.sidebar.columns = .all

                // Longer words than « En direct ».
                try await core.stop()
                try await eventually("the loss") { model.lostAt != nil }
                for width in [760.0, 1160] {
                    page.window.setContentSize(CGSize(width: width, height: 440))
                    try await page.expectTitleBar("after the loss, \(width) wide")
                }
                try await core.start()
            }
        }
    }

    @Test func theLinesOfADoneAgentAreCountedWhileTheActivityPageIsOpen() async throws {
        let temporary = FolderEvents.realPath(NSTemporaryDirectory()) + "/pavonis-activity-\(UUID().uuidString)"
        let (repository, plain) = (Folder(path: temporary + "/repository"), Folder(path: temporary + "/plain"))
        for folder in [repository, plain] {
            try FileManager.default.createDirectory(atPath: folder.path, withIntermediateDirectories: true)
        }
        defer { try? FileManager.default.removeItem(atPath: temporary) }
        try repository.write("one\ntwo\n", to: "notes.txt")
        try await repository.git("init", "-q", "-b", "main")
        try await repository.commit()
        try repository.write("one\n2\nthree\n", to: "notes.txt")

        try await TestCore.with { core in
            try await withModel(of: core) { model in
                let spaces = try await threeSpaces(model)
                let done = #"printf '\033]7501;state=done:app=codex\007'"#
                let again = #"printf '\033]7501;state=working:app=codex\007'; sleep 0.2; "# + done
                /// An agent that is done, and after each line it gets, adds one to the notes and is done again.
                @MainActor func finished(in folder: Folder, _ space: Space) async throws -> String {
                    let address = try await core.run(
                        "cd '\(folder.path)' && \(done); while read line; do echo more >> notes.txt; \(again); done")
                    try await core.place(address, in: space.id)
                    try await eventually("done in \(folder.path)") {
                        model.items[address]?.status == .done && model.items[address]?.path == folder.path
                            && model.space(of: address) == space
                    }
                    return address
                }
                let shown = try await agent(core, "a", "idle", in: spaces[0])
                try await show(shown, in: model)
                let inRepository = try await finished(in: repository, spaces[1])
                // Done later, so it is read first: a folder outside git is over when the other one has its count.
                _ = try await finished(in: plain, spaces[2])
                #expect(model.lineCounts.isEmpty && model.branches[repository.path] == nil)

                let page = ActivityWindow(model)
                model.toggleActivity()
                try await page.expect("the lines of the repository") {
                    model.lineCounts == [repository.path: LineCount(added: 2, removed: 1)]
                }
                try await eventually("the branch of another space") { model.branches[repository.path]?.name == "main" }

                // A new turn that ends.
                try await core.hc("send", inRepository, "go")
                try await page.expect("counted again") {
                    model.lineCounts[repository.path] == LineCount(added: 3, removed: 1)
                }

                // Closed, nothing is read. The next opening has the last count at once, then reads again.
                model.toggleActivity()
                #expect(model.branches[repository.path] == nil)
                try repository.write("one\n", to: "notes.txt")
                model.toggleActivity()
                #expect(model.lineCounts[repository.path] == LineCount(added: 3, removed: 1))
                try await page.expect("read at this opening") {
                    model.lineCounts[repository.path] == LineCount(added: 0, removed: 1)
                }

                // What « Examiner » does.
                model.showChanges(ofSession: inRepository)
                #expect(model.page == .changes && model.selection == inRepository && model.currentSpace == spaces[1])
                try await page.expect("its changes") {
                    model.review(of: inRepository).changes?.files.map(\.path) == ["notes.txt"]
                }
            }
        }
    }

    @Test func aCoreThatStopsLeavesEachAgentWithItsLastStatus() async throws {
        try await TestCore.with { core in
            try await withModel(of: core) { model in
                let space = try await threeSpaces(model)[0]
                let waiting = try await agent(core, "a", "blocked", in: space, asking: "Question ?")
                let working = try await agent(core, "b", "working", in: space)
                let done = try await agent(core, "c", "done", in: space)
                // Nothing runs in it when the core stops: the core loses it, it does not end.
                let kept = try await core.run(#"printf '\033]7501;state=error\007'; sleep 60"#, kept: true)
                let expected: [String: SessionStatus] = [
                    waiting: .waiting, working: .working, done: .done, kept: .error,
                ]
                @MainActor func statuses() -> [String: SessionStatus] { model.items.compactMapValues(\.status) }
                try await eventually("the statuses") { statuses() == expected }
                let (since, sections) = (model.items[waiting]?.since, model.sections)

                try await core.stop()
                try await eventually("offline") { isOffline(model) }
                #expect(statuses() == expected && model.sections == sections)
                #expect(model.items[waiting]?.question == "Question ?" && model.items[waiting]?.since == since)
                #expect(model.activity.waiting.map(\.id) == [waiting])

                try await core.start()
                try await eventually("what the core says again") { model.items[waiting]?.status == .ended }
                #expect(model.items[kept]?.status == nil, "a new shell")
            }
        }
    }

    @Test func theActivityPageReadsTheTicketOfAnAgentOfAnotherSpace() async throws {
        try await withTicketedSpace { it in
            let other = Space(name: "Docs", folder: "/tmp")
            try await it.model.editSpaces { $0.add(other) }
            // A space that has not been on screen: its tickets are not read.
            it.model.tickets.entries[other.id] = SpaceTickets.Entry(
                ProjectSettings(project: it.project, labels: FakeGitLab.rules))
            let here = try await it.session(in: try it.folder("here", on: "main", from: it.remote()))
            try await show(here, in: it.model)
            let folder = try it.folder("there", on: "feat/1842-refund", from: it.remote())
            let there = try await it.core.run(
                #"cd '\#(folder.path)'; printf '\033]7501;state=blocked:app=codex\007'; read line"#)
            try await it.core.place(there, in: other.id)
            try await eventually("it waits there") { it.model.activity.waiting.map(\.space) == [other] }
            #expect(it.ticket(there) == nil)

            let page = ActivityWindow(it.model)
            it.model.toggleActivity()
            try await page.expect("its ticket, \(it.ticket(there) ?? 0)") { it.ticket(there) == 1842 }
        }
    }
}
