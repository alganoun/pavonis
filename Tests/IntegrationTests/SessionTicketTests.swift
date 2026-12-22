import FakeGitLab
import Foundation
import GitLab
import HerdrCore
import Testing

@testable import Pavonis

/// The ticket of a session, on a real core and the fake server.
extension AppModelTests {
    /// A space with the made-up project, and folders to work in.
    @MainActor private struct TicketedSpace {
        let model: AppModel
        let core: TestCore
        let space: Space
        let project: GitLabProject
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
        var path: [Int] { model.tickets.entries[space.id]?.path.map(\.iid) ?? [] }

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

    private func withTicketedSpace(_ body: (TicketedSpace) async throws -> Void) async throws {
        let folders = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folders) }
        try await FakeGitLab.with { server in
            let tickets = SpaceTickets(
                tokens: FakeTokens([server.host: try server.token]), session: server.session, now: { FakeGitLab.now })
            try await TestCore.with { core in
                try await withModel(of: core, tickets: tickets) { model in
                    try await eventually("online") { isOnline(model) }
                    let space = Space(name: "Atelier", folder: "/tmp")
                    try await model.editSpaces { $0.add(space) }
                    let project = try server.project
                    let settings = ProjectSettings(project: project, labels: FakeGitLab.rules)
                    try await tickets.save(settings, token: nil, for: space.id)
                    try await eventually("read") { tickets.entries[space.id]?.reading == .done }
                    try await body(
                        TicketedSpace(model: model, core: core, space: space, project: project, folders: folders))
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

            it.model.showTicket(of: other)
            #expect(it.model.page == .tickets && it.path == [1843])
            it.model.showTicket(of: byBranch)
            #expect(it.model.page == .tickets && it.path == [1842], "in place of the one that was open")
        }
    }
}
