import AppKit
import FakeGitLab
import GitLab
import HerdrCore
import SwiftUI
import Testing

@testable import Pavonis

/// The ticket of a session, on a real core and the fake server.
extension AppModelTests {
    /// A space with the made-up project, and folders to work in.
    @MainActor struct TicketedSpace {
        let model: AppModel
        let core: TestCore
        let space: Space
        let project: GitLabProject
        let server: FakeGitLab
        let folders: URL

        /// The ssh address of a repository on the fake server.
        func remote(_ path: String = "atelier/web") -> String { "git@\(project.host):\(path).git" }

        /// A folder on a branch, with what git needs to say so and where it comes from.
        func folder(_ name: String, on branch: String, from origin: String) throws -> URL {
            let folder = folders.appending(path: name)
            try FileManager.default.createDirectory(
                at: folder.appending(path: ".git"), withIntermediateDirectories: true)
            try "[remote \"origin\"]\n\turl = \(origin)\n".write(
                to: folder.appending(path: ".git/config"), atomically: true, encoding: .utf8)
            try switchBranch(of: folder, to: branch)
            return folder
        }

        func switchBranch(of folder: URL, to branch: String) throws {
            try "ref: refs/heads/\(branch)\n".write(
                to: folder.appending(path: ".git/HEAD"), atomically: true, encoding: .utf8)
        }

        /// A session that waits for a line in a folder, in the space unless said otherwise.
        func session(in folder: URL, agent: Bool = true, placed: Bool = true) async throws -> String {
            let address = try await core.run("cd '\(folder.path)'; read line")
            if agent { try await core.hc("label", address, "\(TerminalRecord.agentLabel)=yes") }
            if placed { try await core.place(address, in: space.id) }
            return address
        }

        /// The numbers of the open tickets of the space, the one on screen last.
        var path: [Int] { model.tickets.entries[space.id]?.path.compactMap(\.ticket) ?? [] }

        /// The number of the ticket of a session.
        func ticket(_ address: String) -> Int? { model.ticket(of: address)?.issue.iid }

        func expect(_ address: String, on iid: Int?) async throws {
            try await eventually("\(address) on \(iid ?? 0), not \(ticket(address) ?? 0)") { ticket(address) == iid }
        }

        /// Waits until the session is listed as it was set up, and until the branch of its folder is read. Without
        /// that, a session has no ticket yet, whatever it will have.
        func expectRead(_ address: String, on branch: String) async throws {
            try await eventually("\(address) on \(branch)") {
                guard let item = model.items[address] else { return false }
                return model.space(of: address) == space && item.isAgent && model.branches[item.path]?.name == branch
            }
        }

        /// Waits until the core has told the choice back.
        func choose(_ choice: TicketChoice, for address: String) async throws {
            try await model.choose(choice, for: address)
            try await eventually("chosen") { model.items[address]?.ticketChoice == choice }
        }
    }

    /// The shell of the model and the folder of the space, for a test that starts programs itself.
    func withTicketedSpace(
        shell: LoginShell = LoginShell(), folder: String = "/tmp", _ body: (TicketedSpace) async throws -> Void
    ) async throws {
        let folders = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folders) }
        try await FakeGitLab.with { server in
            let tickets = SpaceTickets(
                tokens: FakeTokens([server.host: try server.token]), session: server.session, now: { FakeGitLab.now })
            try await TestCore.with { core in
                try await withModel(of: core, shell: shell, tickets: tickets) { model in
                    try await eventually("online") { isOnline(model) }
                    let space = Space(name: "Atelier", folder: folder)
                    try await model.editSpaces { $0.add(space) }
                    let project = try server.project
                    let settings = ProjectSettings(project: project, labels: FakeGitLab.rules)
                    try await tickets.save(settings, token: nil, for: space.id)
                    try await eventually("read") { tickets.entries[space.id]?.reading == .done }
                    try await body(
                        TicketedSpace(
                            model: model, core: core, space: space, project: project, server: server, folders: folders))
                }
            }
        }
    }

    @Test func aSessionIsOnTheTicketOfItsBranchOrOnNone() async throws {
        try await withTicketedSpace { it in
            let right = try it.folder("right", on: "feat/1842-refund", from: it.remote())
            let elsewhere = try it.folder("elsewhere", on: "feat/1843-fees", from: it.remote("atelier/web-old"))
            let unknown = try it.folder("unknown", on: "feat/9999-gone", from: it.remote())
            let unnamed = try it.folder("unnamed", on: "main", from: it.remote())
            let outside = try it.folder("outside", on: "1844-negative", from: it.remote())

            let linked = try await it.session(in: right)
            var others: [(String, String)] = []
            for (folder, branch) in [(elsewhere, "feat/1843-fees"), (unknown, "feat/9999-gone"), (unnamed, "main")] {
                others.append((try await it.session(in: folder), branch))
            }
            try await it.expectRead(linked, on: "feat/1842-refund")
            try await it.expect(linked, on: 1842)
            #expect(it.model.ticket(of: linked)?.issue.title == "Autoriser le remboursement partiel")
            for (address, branch) in others {
                try await it.expectRead(address, on: branch)
                #expect(it.ticket(address) == nil, "\(branch)")
            }

            let alone = try await it.session(in: outside, placed: false)
            try await eventually("listed") { it.model.items[alone] != nil }
            it.model.selection = alone
            try await eventually("its branch") { it.model.branch == "1844-negative" }
            #expect(it.ticket(alone) == nil)
        }
    }

    @Test func theTicketFollowsTheBranch() async throws {
        try await withTicketedSpace { it in
            let folder = try it.folder("work", on: "1842-refund", from: it.remote())
            let session = try await it.session(in: folder)
            try await it.expect(session, on: 1842)
            try it.switchBranch(of: folder, to: "ticket/1843")
            try await it.expect(session, on: 1843)
            try it.switchBranch(of: folder, to: "main")
            try await it.expect(session, on: nil)
        }
    }

    @Test func aChoiceByHandStaysWhateverTheBranchSays() async throws {
        try await withTicketedSpace { it in
            let folder = try it.folder("work", on: "1842-refund", from: it.remote())
            let session = try await it.session(in: folder)
            try await it.expect(session, on: 1842)

            try await it.choose(.ticket(1830, in: it.project), for: session)
            #expect(it.ticket(session) == 1830)
            try it.switchBranch(of: folder, to: "1843-fees")
            try await it.expectRead(session, on: "1843-fees")
            #expect(it.ticket(session) == 1830)

            try await it.choose(TicketChoice.none, for: session)
            #expect(it.ticket(session) == nil)
            try it.switchBranch(of: folder, to: "1844-negative")
            try await it.expectRead(session, on: "1844-negative")
            #expect(it.ticket(session) == nil)

            try await it.choose(.byBranch, for: session)
            #expect(it.ticket(session) == 1844)

            // The same number in another project says nothing of this one, nor does the branch then.
            let other = try GitLabProject(host: it.project.host, path: "atelier/mobile")
            try await it.choose(.ticket(1842, in: other), for: session)
            #expect(it.ticket(session) == nil)
        }
    }

    @Test func aSessionStartedAgainKeepsItsChoice() async throws {
        try await withTicketedSpace { it in
            let folder = try it.folder("work", on: "1842-refund", from: it.remote())
            let session = try await it.session(in: folder)
            try await it.expect(session, on: 1842)
            try await it.choose(.ticket(1830, in: it.project), for: session)
            try await it.core.hc("send", session, "go")
            try await eventually("ended") { it.model.items[session]?.isLive == false }

            try await it.model.startAgain(session)
            try await eventually("the new one") {
                it.model.selection.map { $0 != session && it.ticket($0) == 1830 } == true
            }
        }
    }

    @Test func aTicketHasItsAgentsAndTheirSessionsLeadToIt() async throws {
        try await withTicketedSpace { it in
            let refund = try it.folder("refund", on: "1842-refund", from: it.remote())
            let fees = try it.folder("fees", on: "1843-fees", from: it.remote())
            let byBranch = try await it.session(in: refund)
            let byHand = try await it.session(in: fees)
            let other = try await it.session(in: fees)
            let terminal = try await it.session(in: refund, agent: false)
            try await it.expect(byBranch, on: 1842)
            try await it.expect(other, on: 1843)
            try await it.expect(terminal, on: 1842)
            try await it.expect(byHand, on: 1843)
            try await it.choose(.ticket(1842, in: it.project), for: byHand)

            try await eventually("both agents") {
                Set(it.model.agents(on: 1842).map(\.address)) == [byBranch, byHand]
            }
            #expect(it.model.agents(on: 1843).map(\.address) == [other])
            #expect(it.model.agents(on: 1830).isEmpty)

            it.model.show(.ticket(1843), in: it.space)
            #expect(it.model.page == .tickets && it.path == [1843])
            it.model.show(.ticket(1842), in: it.space)
            #expect(it.model.page == .tickets && it.path == [1842], "in place of the one that was open")
        }
    }

    // MARK: The ticket beside its terminal

    /// The window of a space with tickets, with what the ticket panel and its shortcut change in it.
    @MainActor private struct PanelWindow {
        let model: AppModel
        let dialogs = Dialogs()
        let window: HiddenWindow

        init(_ model: AppModel) {
            self.model = model
            let view = MainView(model: model, dialogs: dialogs, sidebar: SidebarState(model: model))
            window = HiddenWindow(showing: NSHostingView(rootView: view), isDeferred: false)
            window.setContentSize(CGSize(width: 1160, height: 740))
        }

        var width: CGFloat { model.host.container.frame.width }

        func expect(_ what: Testing.Comment, _ condition: () -> Bool) async throws {
            try await eventually(what) {
                window.layoutIfNeeded()
                window.displayIfNeeded()
                return condition()
            }
        }
    }

    @Test func theTicketOpensBesideItsTerminalAndIsRememberedForEachSession() async throws {
        try await withTicketedSpace { it in
            let folder = try it.folder("work", on: "1842-refund", from: it.remote())
            let (one, two) = (try await it.session(in: folder), try await it.session(in: folder))
            let none = try await it.session(in: try it.folder("none", on: "main", from: it.remote()))
            try await it.expect(one, on: 1842)
            try await it.expect(two, on: 1842)
            let screen = PanelWindow(it.model)
            try await show(one, in: it.model)
            try await screen.expect("the whole width") { screen.width > 850 }
            let whole = screen.width

            #expect(screen.dialogs.toggleTicketPanel(in: it.model))
            try await screen.expect("the panel") { screen.width < whole - 300 }
            #expect(it.model.ticketBeside?.issue.iid == 1842)
            try await screen.expect("its comments") {
                it.model.tickets.entries[it.space.id]?.discussions[1842]?.comments?.items.count == 2
            }
            #expect(it.path == [], "no page is open for it")

            it.model.selection = two
            try await screen.expect("hidden for the other") { screen.width == whole }
            it.model.selection = one
            try await screen.expect("still there") { screen.width < whole - 300 }
            // Without a ticket there is nothing to show, and the shortcut says so.
            it.model.selection = none
            try await screen.expect("no ticket") { screen.width == whole }
            #expect(!screen.dialogs.toggleTicketPanel(in: it.model))

            it.model.selection = one
            try await it.core.hc("send", one, "go")
            try await eventually("ended") { it.model.items[one]?.isLive == false }
            try await it.model.startAgain(one)
            try await screen.expect("started again, with its panel") {
                it.model.selection != one && it.model.ticketBeside?.issue.iid == 1842
            }
            #expect(screen.dialogs.toggleTicketPanel(in: it.model))
            try await screen.expect("hidden") { screen.width == whole }
        }
    }

    @Test func theTerminalGetsEachNewWidthOnce() async throws {
        try await withTicketedSpace { it in
            let folder = try it.folder("work", on: "1842-refund", from: it.remote())
            let (one, two) = (try await it.session(in: folder), try await it.session(in: folder))
            try await it.expect(one, on: 1842)
            try await it.expect(two, on: 1842)
            let (connection, _) = try await CoreConnection.connect(to: it.core.endpoint)
            defer { connection.disconnect() }
            let (first, second) = (Recorder(), Recorder())
            let streams = [
                try await connection.observe(one, handler: first.onEvent),
                try await connection.observe(two, handler: second.onEvent),
            ]
            defer { for stream in streams { stream.close() } }

            let screen = PanelWindow(it.model)
            try await show(one, in: it.model)
            try await screen.expect("the whole width") { screen.width > 850 }
            try await startTyping(in: it.model)
            try await eventually("its size") { first.grids.last == it.model.host.grid }
            let before = first.grids
            #expect(screen.dialogs.toggleTicketPanel(in: it.model))
            try await screen.expect("a smaller size") { first.grids.last != before.last }
            let narrow = try #require(first.grids.last)
            // Longer than the terminal waits for the next size.
            try await Task.sleep(for: .milliseconds(300))
            #expect(first.grids == before + [narrow])

            // The other one opens at the whole width, not first at the one that is on screen.
            let untouched = second.grids
            it.model.write(in: two)
            try await screen.expect("the other") { it.model.host.takesKeys && it.model.host.grid == before.last }
            try await Task.sleep(for: .milliseconds(300))
            #expect(second.grids == untouched + [try #require(before.last)])
        }
    }

    @Test func hidingTheTicketGivesTheKeysBackToTheTerminal() async throws {
        try await withTicketedSpace { it in
            let folder = try it.folder("work", on: "1842-refund", from: it.remote())
            let session = try await it.session(in: folder)
            try await it.expect(session, on: 1842)
            let screen = PanelWindow(it.model)
            try await it.model.setTicketPanel(true, for: session)
            try await show(session, in: it.model)
            try await startTyping(in: it.model)
            try await screen.expect("the panel") { it.model.ticketBeside != nil && screen.width < 700 }
            let terminal = try #require(view(of: it.model))

            // As a selected text of the panel: SwiftUI still has it in the window when the panel is gone.
            let text = NSTextView()
            text.isEditable = false
            screen.window.contentView?.addSubview(text)
            #expect(screen.window.makeFirstResponder(text))
            #expect(screen.dialogs.toggleTicketPanel(in: it.model))
            try await screen.expect("the keys") { screen.window.firstResponder === terminal }
        }
    }

    @Test func aSilentGitLabKeepsTheTicketAndHoldsNoKey() async throws {
        try await withTicketedSpace { it in
            let folder = try it.folder("work", on: "1842-refund", from: it.remote())
            let session = try await it.session(in: folder)
            try await it.expect(session, on: 1842)
            let screen = PanelWindow(it.model)
            try await it.model.setTicketPanel(true, for: session)
            try await show(session, in: it.model)
            @MainActor func discussion() -> SpaceTickets.Discussion? {
                it.model.tickets.entries[it.space.id]?.discussions[1842]
            }
            try await screen.expect("the comments") { discussion()?.comments != nil }

            it.server.answers { _ in .held }
            it.model.tickets.read(it.space.id)
            it.model.tickets.readComments(of: 1842, in: it.space.id)
            try await startTyping(in: it.model)
            try type("still here", in: view(of: it.model))
            try await screen.expect("the echo") { self.screen(of: it.model).contains("still here") }
            #expect(it.model.tickets.entries[it.space.id]?.reading == .running, "GitLab has not answered")
            #expect(it.model.ticketBeside?.issue.iid == 1842 && discussion()?.comments != nil)

            it.server.answers { _ in .failure(.notConnectedToInternet) }
            it.model.tickets.readComments(of: 1842, in: it.space.id)
            try await screen.expect("the failure is said") { discussion()?.problem != nil }
            #expect(it.model.ticketBeside?.issue.iid == 1842 && discussion()?.comments != nil)
            it.server.release()
        }
    }
}
