import AppKit
import Carbon.HIToolbox
import CloudAgents
import FakeGitLab
import GitLab
import HerdrCore
import SwiftTerm
import SwiftUI
import Testing

@testable import Pavonis

/// The page of a cloud agent in a window that is not shown, on a real core and the fake server.
extension AppModelTests {
    /// The model with one session and the made-up cloud agents, and its window.
    @MainActor struct CloudWindow {
        let model: AppModel
        let core: TestCore
        let address: String
        let sidebar: SidebarState
        let window: HiddenWindow
        let opened: Browsed
        let server: FakeGitLab

        /// The list of the sidebar, the only table of the window.
        var table: NSTableView? { find(NSTableView.self) }
        /// The keys of the page, when the list does not have them.
        var keys: PageKeys.Catcher? { window.firstResponder as? PageKeys.Catcher }
        var isListFocused: Bool { window.firstResponder === table }

        private func find<V: NSView>(_ type: V.Type, in view: NSView? = nil) -> V? {
            guard let view = view ?? window.contentView else { return nil }
            return view as? V ?? view.subviews.lazy.compactMap { find(type, in: $0) }.first
        }

        /// The scroll view of the column of the page: the widest of those that are neither the list nor the terminal
        /// under it.
        var pageScroll: NSScrollView? {
            guard let content = window.contentView else { return nil }
            func scrolls(_ view: NSView) -> [NSScrollView] {
                view.subviews.flatMap { ($0 as? NSScrollView).map { [$0] } ?? scrolls($0) }
            }
            return scrolls(content)
                .filter { !($0.documentView is NSTableView) && !($0 is TerminalScroll) }
                .filter { $0.frame.height > content.bounds.height / 2 }
                .max { $0.frame.width < $1.frame.width }
        }

        /// What is in the title bar, without the spaces and what macOS puts there.
        var titleItems: [NSToolbarItem] {
            (window.toolbar?.items ?? []).filter { ($0.view?.frame.width ?? 0) > 0 }
        }

        /// The buttons of the sidebar, the title, the ticket, the settings and the full screen, all in sight: macOS puts
        /// what does not fit in a menu.
        func expectTitleBar(_ what: Testing.Comment, items: Int = 6) async throws {
            try await eventually(what) {
                draw()
                return titleItems.count == items
            }
            // It moves what does not fit one moment later.
            try await Task.sleep(for: .milliseconds(100))
            draw()
            #expect(titleItems.count == items && titleItems.allSatisfy(\.isVisible), what)
        }

        /// The text view that can be written in, which is the one of the answer.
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

        /// The split between the sidebar and the page.
        var split: NSSplitView? { find(NSSplitView.self) }

        private func event(_ key: Int, _ character: Int) throws -> NSEvent {
            let text = String(try #require(Unicode.Scalar(character)).description)
            let isFunction = character >= 0xF700
            return try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: isFunction ? [.function, .numericPad] : [],
                    timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: text,
                    charactersIgnoringModifiers: text, isARepeat: false, keyCode: UInt16(key)))
        }

        /// A key as macOS hands it out, so that what watches the keys of the window sees it. No window is the key one
        /// here, so a key that is left to its view goes no further: `press` types.
        func send(_ key: Int, _ character: Int) throws {
            NSApplication.shared.sendEvent(try event(key, character))
        }

        /// A key for the view that has the keys.
        func press(_ key: Int, _ character: Int) throws { window.sendEvent(try event(key, character)) }

        func down() throws { try press(kVK_DownArrow, NSDownArrowFunctionKey) }
        func up() throws { try press(kVK_UpArrow, NSUpArrowFunctionKey) }

        /// The agent on the issue of this number.
        func agent(_ number: Int) throws -> CloudAgent.ID {
            try #require(model.cloud.sources.first?.agents.first { $0.id.key == String(number) }?.id)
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
    }

    /// The addresses that the window asked the browser to open.
    @MainActor final class Browsed {
        var pages: [URL] = []
    }

    /// With `writing`, a space has the project of the agents and allows its changes. Without `configured`, the settings
    /// have no repository.
    func withCloud(
        writing: Bool = false, configured: Bool = true, _ body: (CloudWindow) async throws -> Void
    ) async throws {
        try await FakeGitLab.with(writes: writing, agents: true) { server in
            let file = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString).json")
            defer { try? FileManager.default.removeItem(at: file) }
            let settings: [String: Any] = [
                "host": server.host, "project": "atelier/web", "triggerLabel": "agent::start",
                "followLabel": "cloud-agent", "botMarker": "atelier-bot",
                "statuses": [
                    "agent::queued": "queued", "agent::working": "running", "agent::done": "finished",
                    "agent::needs_input": "needsInput",
                ],
            ]
            try JSONSerialization.data(withJSONObject: configured ? [settings] : []).write(to: file)
            let tokens = FakeTokens([server.host: try server.token])
            let cloud = CloudFollowing(file: file, tokens: tokens, session: server.session)
            let tickets = SpaceTickets(tokens: tokens, session: server.session, now: { FakeGitLab.now })
            try await TestCore.with { core in
                let address = try await core.run("sleep 60")
                try await withModel(of: core, tickets: tickets, cloud: cloud) { model in
                    try await show(address, in: model)
                    if writing {
                        let space = Space(name: "Atelier", folder: "/tmp")
                        try await model.editSpaces { $0.add(space) }
                        try await tickets.save(
                            ProjectSettings(project: server.project, allowsWriting: true), token: nil, for: space.id)
                    }
                    let follow = Task { await cloud.follow() }
                    let (sidebar, opened) = (SidebarState(model: model), Browsed())
                    let view = MainView(
                        model: model, dialogs: Dialogs(), sidebar: sidebar, openPage: { opened.pages.append($0) })
                    let window = HiddenWindow(showing: NSHostingView(rootView: view), isDeferred: false)
                    window.setContentSize(CGSize(width: 1160, height: 740))
                    let result: Result<Void, any Error>
                    do {
                        try await eventually("the agents") {
                            configured ? cloud.sources.first?.agents.count == 3 : cloud.hasReadSettings
                        }
                        try await body(
                            CloudWindow(
                                model: model, core: core, address: address, sidebar: sidebar, window: window,
                                opened: opened, server: server))
                        result = .success(())
                    } catch {
                        result = .failure(error)
                    }
                    follow.cancel()
                    await follow.value
                    try result.get()
                }
            }
        }
    }

    @Test func thePageOfACloudAgentTakesThePlaceOfTheTerminal() async throws {
        try await withCloud { it in
            let model = it.model
            let (first, second) = (try it.agent(1812), try it.agent(1830))
            let session = SidebarRow.session(it.address)

            model.listed = .cloud(first)
            #expect(model.page == .cloud(first) && model.listed == .cloud(first))
            #expect(model.selection == it.address, "the session stays under the page")
            model.listed = .cloud(second)
            #expect(model.page == .cloud(second) && model.listed == .cloud(second))
            // What a list writes when the row it lit is gone.
            model.listed = nil
            #expect(model.page == .cloud(second) && model.selection == it.address)
            // The list of the sidebar has the row of the agent: the page stays when the keys go there.
            it.sidebar.takeKeyboard()
            #expect(model.page == .cloud(second))

            // A click on the row of the shown session.
            model.listed = session
            #expect(model.page == .agents && model.listed == session)

            model.listed = .cloud(first)
            let other = try await it.core.run("sleep 60")
            try await eventually("the other one") { model.items[other] != nil }
            model.selection = other
            #expect(model.page == .agents, "another session")

            model.listed = .cloud(first)
            #expect(model.toggleFiles() && model.page == .files && model.listed == nil)
            model.listed = .cloud(first)
            #expect(model.page == .cloud(first))

            // A session that only goes away takes no page of an agent with it.
            try await it.core.hc("kill", other)
            try await eventually("ended") { model.items[other]?.isLive == false }
            try await model.close(other)
            try await eventually("removed") { model.selection == nil }
            #expect(model.page == .cloud(first) && model.listed == .cloud(first))
        }
    }

    @Test func theArrowsGoFromRowToRowAndTheOtherKeysAreForThePage() async throws {
        try await withCloud { it in
            let model = it.model
            let (first, second) = (try it.agent(1812), try it.agent(1830))
            // The smallest one, so that the page is longer than the window.
            it.window.setContentSize(CGSize(width: 760, height: 440))
            // Three titles, the terminal, three agents and the line of their forge.
            try await it.expect("the list") { it.table?.numberOfRows == 8 }
            #expect(it.window.makeFirstResponder(it.table))

            @MainActor func expect(_ page: Page, _ what: Testing.Comment) async throws {
                try await it.expect(what) { model.page == page && it.isListFocused }
            }
            try it.down()
            try await expect(.cloud(first), "the first agent, and the list keeps the keys")
            try it.down()
            try await expect(.cloud(second), "the next one")
            try it.up()
            try await expect(.cloud(first), "back")
            try it.up()
            try await expect(.agents, "the session above")
            try it.down()
            try await expect(.cloud(first), "the first agent again")

            try await it.expect("the page is drawn") {
                (it.pageScroll?.documentView?.frame.height ?? 0) > (it.pageScroll?.frame.height ?? .infinity)
            }
            var offset: CGFloat { it.pageScroll?.documentVisibleRect.minY ?? 0 }
            let top = offset
            // ↑ and ↓ are left to the list, the others scroll the page.
            try it.send(kVK_DownArrow, NSDownArrowFunctionKey)
            try it.send(kVK_Space, 32)
            try await it.expect("a screen down, at \(offset)") { offset > top + Theme.Page.arrowStep }
            try it.send(kVK_Home, NSHomeFunctionKey)
            try await it.expect("the top") { offset == top }
            #expect(model.page == .cloud(first) && it.isListFocused)
            try it.send(kVK_Escape, 27)
            try await it.expect("the terminal, with the keys") {
                model.page == .agents && it.window.firstResponder is TerminalView
            }
        }
    }

    @Test func openingThePageStopsTypingAndItsKeysAreItsOwnWithoutTheList() async throws {
        try await withCloud { it in
            let model = it.model
            let first = try it.agent(1812)
            it.window.setContentSize(CGSize(width: 760, height: 440))
            try await startTyping(in: model)
            #expect(it.window.firstResponder is TerminalView)
            model.page = .cloud(first)
            #expect(model.host.access == .watching)
            try await it.expect("the page has the keys") { it.keys != nil }
            try await it.expect("the page is drawn") {
                (it.pageScroll?.documentView?.frame.height ?? 0) > (it.pageScroll?.frame.height ?? .infinity)
            }
            var offset: CGFloat { it.pageScroll?.documentVisibleRect.minY ?? 0 }
            let top = offset
            try it.press(kVK_DownArrow, NSDownArrowFunctionKey)
            try await it.expect("a line down") { offset == top + Theme.Page.arrowStep }

            // ⌥⌘←: the keys go to the list, and the page stays.
            it.sidebar.takeKeyboard()
            try await it.expect("the list has the keys") { it.isListFocused }
            #expect(model.page == .cloud(first))
        }
    }

    @Test func thePageDrawsInTheSmallestWindowAndAWiderOne() async throws {
        try await withCloud { it in
            let model = it.model
            for size in [CGSize(width: 760, height: 440), CGSize(width: 1160, height: 740)] {
                it.window.setContentSize(size)
                for number in [1812, 1830] {
                    model.page = .cloud(try it.agent(number))
                    try await it.expect("the page of #\(number) at \(size)") { it.pageScroll != nil }
                    try await it.expectTitleBar("at \(size)")
                    #expect(it.window.contentView?.frame.size == size, "the page asks for no more room")
                }
            }
            it.window.setContentSize(CGSize(width: 760, height: 440))
            try #require(it.split).setPosition(380, ofDividerAt: 0)
            try await it.expectTitleBar("beside the widest sidebar")
            it.sidebar.columns = .detailOnly
            try await it.expectTitleBar("without the sidebar")
            it.sidebar.columns = .all
            // An agent that left the list: its page says so, and Esc still goes back.
            model.page = .cloud(.init(provider: "gone", key: "1"))
            try await it.expect("the keys of the message") { it.keys != nil }
            #expect(it.pageScroll == nil)
            try it.send(kVK_Escape, 27)
            #expect(model.page == .agents)
        }
    }

    @Test func aPageWithAnAdviceAsksForNoMoreRoom() async throws {
        try await withCloud { it in
            let model = it.model
            let id = try it.agent(1830)
            var advice: CloudAdvice? {
                guard let source = model.cloud.source(of: id), let agent = model.cloud.agent(id) else { return nil }
                return source.advice(for: agent)
            }
            var height: CGFloat { it.pageScroll?.documentView?.frame.height ?? 0 }
            func relabel(_ labels: [String]) async {
                it.server.change(1830, to: ["labels": labels + ["cloud-agent"]])
                await model.cloud.refresh(id)
            }
            // Narrow, so that the page is longer than the window.
            it.window.setContentSize(CGSize(width: 760, height: 440))
            await relabel(["agent::queued"])
            #expect(advice == nil)
            model.page = .cloud(id)
            try await it.expect("the page without an advice") { height > 440 }
            let bare = height

            // The same status, with the trigger label still there.
            await relabel(["agent::start"])
            #expect(advice != nil && advice?.action == nil)
            try await it.expect("the advice on the page") { height > bare }

            // Labels that contradict each other: the advice has a button.
            await relabel(["agent::working", "agent::done"])
            #expect(advice?.action != nil)
            for size in [CGSize(width: 760, height: 440), CGSize(width: 1160, height: 740)] {
                it.window.setContentSize(size)
                try await it.expect("the page at \(size)") { it.pageScroll != nil }
                try await it.expectTitleBar("at \(size)")
                #expect(it.window.contentView?.frame.size == size, "the page asks for no more room")
            }
        }
    }

    @Test func theSectionWithoutARepositoryDrawsOneRowForItsAdvice() async throws {
        try await withCloud(configured: false) { it in
            #expect(it.model.cloud.sources == [] && it.model.cloud.advice != nil)
            for size in [CGSize(width: 760, height: 440), CGSize(width: 1160, height: 740)] {
                it.window.setContentSize(size)
                // Three titles, the terminal and the advice.
                try await it.expect("the list at \(size)") { it.table?.numberOfRows == 5 }
                #expect(it.window.contentView?.frame.size == size, "the section asks for no more room")
            }
            var height: CGFloat { it.table?.rect(ofRow: 4).height ?? 0 }
            try #require(it.split).setPosition(380, ofDividerAt: 0)
            try await it.expect("the widest sidebar") { it.table?.bounds.width ?? 0 > 300 }
            let wide = height
            try #require(it.split).setPosition(200, ofDividerAt: 0)
            try await it.expect("its words wrap in a narrow sidebar, at \(height) for \(wide)") { height > wide }
        }
    }

    @Test func theAnswerIsTypedOnThePageAndGoesWithCommandReturn() async throws {
        try await withCloud(writing: true) { it in
            let model = it.model
            let waiting = try it.agent(1812)
            model.page = .cloud(try it.agent(1830))
            try await it.expect("a page without a question") { it.keys != nil && it.pageScroll != nil }
            #expect(it.field == nil)
            model.page = .cloud(waiting)
            try await it.expect("the field, which does not take the keys by itself") {
                it.field != nil && it.keys != nil
            }
            let field = try #require(it.field)

            #expect(it.window.makeFirstResponder(field))
            for (key, character) in [(kVK_ANSI_A, 97), (kVK_Space, 32), (kVK_ANSI_B, 98)] {
                try it.press(key, character)
            }
            try await it.expect("what is typed") { model.cloud.answers[waiting]?.text == "a b" }
            // Esc leaves the field, the text stays, and the next one leaves the page.
            try it.send(kVK_Escape, 27)
            try await it.expect("the page has the keys") { it.keys != nil }
            #expect(model.page == .cloud(waiting) && it.server.writes.isEmpty)

            #expect(it.window.makeFirstResponder(field))
            try await Task.sleep(for: .milliseconds(100))
            it.draw()
            try it.commandReturn()
            try await it.expect("the agent goes on, without a field") {
                model.cloud.agent(waiting)?.status == .queued && it.field == nil
            }
            #expect(
                it.server.writes.map { String(decoding: $0.body, as: UTF8.self) } == [
                    #"{"body":"a b"}"#, #"{"add_labels":"agent::start"}"#,
                ])
            // The field took the keys away with it, and the page still hears them.
            try it.send(kVK_Escape, 27)
            #expect(model.page == .agents)
        }
    }

    @Test func theSettingsTakeTheWholeWindowAndGoBackWhereTheyWereOpened() async throws {
        try await withCloud { it in
            let model = it.model
            let save = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                    windowNumber: it.window.windowNumber, context: nil, characters: "s",
                    charactersIgnoringModifiers: "s", isARepeat: false, keyCode: UInt16(kVK_ANSI_S)))
            let agent = try it.agent(1812)
            model.page = .cloud(agent)
            model.openCloudSettings(on: try it.server.project)
            #expect(model.page == .cloudSettings)
            try await it.expect("the repositories in place of the sessions") { it.table == nil && it.keys != nil }
            for size in [CGSize(width: 760, height: 440), CGSize(width: 1160, height: 740)] {
                it.window.setContentSize(size)
                // The files are of a session: their button is not there.
                try await it.expectTitleBar("the settings at \(size)", items: 4)
                #expect(it.window.contentView?.frame.size == size, "the page asks for no more room")
            }
            // What is typed is there again after the page was closed.
            model.cloudSettings.draft.branch = "main"
            let other = try await it.core.run("sleep 60")
            try await eventually("the other one") { model.items[other] != nil }
            try it.send(kVK_Escape, 27)
            #expect(model.page == .cloud(agent) && model.cloudSettings.draft.branch == "main")

            // A session that only goes away does not close them, and one that is chosen does.
            model.selection = other
            model.openCloudSettings()
            try await it.core.hc("kill", other)
            try await eventually("ended") { model.items[other]?.isLive == false }
            try await model.close(other)
            try await eventually("removed") { model.selection == nil }
            #expect(model.page == .cloudSettings)
            model.show(session: it.address)
            #expect(model.page == .agents)
            try await it.expect("the list again") { it.table?.numberOfRows == 8 }

            model.openCloudSettings()
            model.cloudSettings.draft.bot = "another-bot"
            try await it.expect("⌘S saves") {
                _ = it.window.performKeyEquivalent(with: save)
                return !model.cloudSettings.isChanged
            }
            #expect(model.cloud.settings.first?.labels?.botMarker == "another-bot")

            // The message about a file that cannot be read asks for no more room either.
            try Data("{".utf8).write(to: try #require(model.cloud.file))
            await model.cloud.follow()
            #expect(model.cloud.hasUnreadableSettings)
            it.draw()
            #expect(it.split?.frame.height == it.window.contentView?.frame.height)
        }
    }

    @Test func theLinkedTicketOpensInTheBrowserWhenPavonisDoesNotListIt() async throws {
        try await withCloud { it in
            let agent = try #require(it.model.cloud.agent(try it.agent(1812)))
            let button = LinkedTicketButton(model: it.model, agent: agent) { it.opened.pages.append($0) }
            button.follow()
            #expect(it.opened.pages == [agent.webURL] && it.model.page == .agents)
        }
    }
}
