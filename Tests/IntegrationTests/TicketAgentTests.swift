import FakeGitLab
import Foundation
import Git
import GitLab
import HerdrCore
import Programs
import Testing

@testable import Pavonis

/// An agent started on a ticket in a folder of its own: in a repository made for the test, with a script that plays
/// the agent.
extension AppModelTests {
    /// A home folder of its own, so that nothing of the user's git, shell or PATH is used.
    private struct Workplace {
        /// Its path has no link, as the program sees it.
        let home = "/private" + NSTemporaryDirectory() + "pavonis-agent-\(UUID().uuidString.prefix(8))"
        var repository: String { home + "/web" }
        var shell: LoginShell { LoginShell(path: "/bin/sh", from: ["HOME": home]) }

        private static let settings =
            "export PATH=\"$HOME/bin:/usr/bin:/bin\" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 "
            + "GIT_DEFAULT_REF_FORMAT=files\n"

        /// It says where it is, on which branch and the first line of what it was asked, then repeats what it reads.
        private static let agent = """
            #!/bin/sh
            for last; do :; done
            printf 'folder=%s\\nbranch=%s\\n' "$(pwd -P)" "$(git branch --show-current)"
            printf 'asked=%s\\n' "$(printf '%s' "$last" | head -n 1)"
            while read -r line; do printf '[%s]\\n' "$line"; done
            """

        func make() async throws {
            let files = FileManager.default
            try files.createDirectory(atPath: home + "/bin", withIntermediateDirectories: true)
            try files.createDirectory(atPath: repository, withIntermediateDirectories: true)
            try Self.settings.write(toFile: home + "/.profile", atomically: true, encoding: .utf8)
            try Self.agent.write(toFile: home + "/bin/fake-agent", atomically: true, encoding: .utf8)
            try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: home + "/bin/fake-agent")
            try await git("init", "-b", "main")
            try await git("commit", "--allow-empty", "-m", "First")
        }

        @discardableResult
        func git(_ arguments: String...) async throws -> String {
            let environment = [
                "PATH": "/usr/bin:/bin", "HOME": home, "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1",
                "GIT_DEFAULT_REF_FORMAT": "files", "GIT_AUTHOR_NAME": "Test", "GIT_AUTHOR_EMAIL": "test@example.com",
                "GIT_COMMITTER_NAME": "Test", "GIT_COMMITTER_EMAIL": "test@example.com",
            ]
            let result = try await output(
                of: "/usr/bin/git", arguments, environment, folder: repository, timeout: .seconds(30))
            try #require(result.status == 0, "git \(arguments): \(result.errors)")
            return result.output.trimmingCharacters(in: .newlines)
        }

        /// The references, the worktrees and what is beside the repository.
        func snapshot() async throws -> [String] {
            [
                try await git("for-each-ref"), try await git("worktree", "list", "--porcelain"),
                try FileManager.default.contentsOfDirectory(atPath: home).sorted().joined(separator: "\n"),
            ]
        }

        func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }
    }

    private func withWorkplace(_ body: (TicketedSpace, Workplace) async throws -> Void) async throws {
        let work = Workplace()
        defer { try? FileManager.default.removeItem(atPath: work.home) }
        try await work.make()
        // Empty when the shell fails, and the user's own settings would then be used.
        try #require(await work.shell.variables()["GIT_CONFIG_GLOBAL"] == "/dev/null")
        try await withTicketedSpace(shell: work.shell, folder: work.repository) { try await body($0, work) }
    }

    /// The draft of the ticket, with the script in place of an agent.
    private func draft(of iid: Int, in it: TicketedSpace) async throws -> AgentDraft {
        let row = try #require(it.model.tickets.entries[it.space.id]?.list?.row(iid))
        var draft = try await it.model.prepareAgent(on: row, in: it.space)
        draft.agent.command = "fake-agent"
        return draft
    }

    /// Starts an agent on a ticket, and returns its session once it is on screen to type in.
    private func startAgent(on iid: Int, in it: TicketedSpace) async throws -> (address: String, agent: TicketAgent) {
        let agent = try await draft(of: iid, in: it).agent
        let before = it.model.selection
        try await it.model.start(agent, on: iid, in: it.space)
        try await eventually("the agent of #\(iid) on screen") {
            it.model.selection != before && it.model.host.phase == .live && it.model.host.access == .typing
                && screen(of: it.model).contains("asked=")
        }
        return (try #require(it.model.selection), agent)
    }

    @Test func eachTicketGetsAnAgentInAFolderOfItsOwn() async throws {
        try await withWorkplace { it, work in
            var agents: [Int: String] = [:]
            for iid in [1842, 1843] {
                let proposed = try await draft(of: iid, in: it)
                #expect(proposed.leftOut == nil && proposed.taken == nil)
                #expect(proposed.agent.folder == "\(work.repository)-\(iid)" && proposed.agent.start == "main")

                let (address, agent) = try await startAgent(on: iid, in: it)
                // A long line takes several rows.
                let shown = screen(of: it.model).replacingOccurrences(of: "\n", with: "")
                #expect(shown.contains("folder=\(agent.folder)"))
                #expect(shown.contains("branch=\(agent.branch)"))
                #expect(shown.contains("asked=Travaille sur le ticket #\(iid) : "))
                let item = try #require(it.model.items[address])
                #expect(item.isAgent && item.worktree == agent.folder)
                #expect(it.model.space(of: address) == it.space && it.ticket(address) == iid)
                #expect(it.model.ticketBeside?.issue.iid == iid && it.model.page == .agents)
                try type("go on\r", in: view(of: it.model))
                try await eventually("what is typed") { screen(of: it.model).contains("[go on]") }
                agents[iid] = address
            }
            for (iid, address) in agents {
                #expect(it.model.agents(on: iid).map(\.address) == [address])
                #expect(work.exists("\(work.repository)-\(iid)/.git"))
            }
            #expect(try await work.git("branch", "--list", "184*").split(separator: "\n").count == 2)

            // The same ticket again gets another name, and what is not committed is said to stay behind.
            try "new\n".write(toFile: work.repository + "/new", atomically: true, encoding: .utf8)
            let again = try await draft(of: 1842, in: it)
            #expect(again.agent.folder == work.repository + "-1842-2")
            #expect(again.agent.branch == "\(again.taken ?? "")-2" && again.leftOut == work.repository)
        }
    }

    @Test func whatCannotStartLeavesNothing() async throws {
        try await withWorkplace { it, work in
            try await work.git("branch", "mine")
            try FileManager.default.createDirectory(atPath: work.home + "/there", withIntermediateDirectories: false)
            let usual = try await draft(of: 1842, in: it).agent
            let before = try await work.snapshot()
            @MainActor func refused(_ agent: TicketAgent) async -> (any Error)? {
                do {
                    try await it.model.start(agent, on: 1842, in: it.space)
                    return nil
                } catch {
                    return error
                }
            }

            var (branch, folder, empty, missing) = (usual, usual, usual, usual)
            (branch.branch, folder.folder) = ("mine", work.home + "/there")
            (empty.command, missing.command) = (" ", "no-such-agent --go")
            #expect(await refused(branch) as? GitProblem == .branchExists("mine"))
            #expect(await refused(folder) as? GitProblem == .folderExists(folder.folder, hasWork: false))
            #expect(await refused(empty) as? TicketAgentProblem == .noCommand)
            let unknown = await refused(missing)
            guard case .remote("spawn_failed", _) = unknown as? CoreError else {
                Issue.record("\(String(describing: unknown))")
                return
            }
            #expect(try await work.snapshot() == before)

            let outside = Space(name: "Ailleurs", folder: work.home + "/there")
            let row = try #require(it.model.tickets.entries[it.space.id]?.list?.row(1842))
            await #expect(throws: GitProblem.notARepository(outside.folder)) {
                try await it.model.prepareAgent(on: row, in: outside)
            }
            // Without the core, not even the folder is made.
            let offline = AppModel(
                endpoint: it.core.endpoint, shell: work.shell, tickets: it.model.tickets, metal: false)
            await #expect(throws: CoreError.disconnected) {
                try await offline.start(usual, on: 1842, in: it.space)
            }
            #expect(try await work.snapshot() == before)

            let (connection, _) = try await CoreConnection.connect(to: it.core.endpoint)
            defer { connection.disconnect() }
            #expect(try await connection.listTerminals().isEmpty)
        }
    }

    @Test func closingKeepsWorkAndRemovesACleanFolder() async throws {
        try await withWorkplace { it, work in
            let (address, agent) = try await startAgent(on: 1842, in: it)
            let file = agent.folder + "/work"
            try "work\n".write(toFile: file, atomically: true, encoding: .utf8)
            #expect(await it.model.folderToClose(of: address) == .kept(agent.folder, .hasWork))
            // Also when removing it was asked, as when the work came after the question.
            await #expect(throws: TicketAgentProblem.folderKept(agent.folder, .hasWork)) {
                try await it.model.close(address, removingWorktree: true)
            }
            try await eventually("ended, and still listed") { it.model.items[address]?.isLive == false }
            #expect(work.exists(file))

            try await it.model.startAgain(address)
            try await eventually("started again") {
                it.model.items[address] == nil && it.model.selection.flatMap { it.model.items[$0] } != nil
            }
            let again = try #require(it.model.selection)
            #expect(it.model.items[again]?.worktree == agent.folder)

            try FileManager.default.removeItem(atPath: file)
            let dialogs = Dialogs()
            dialogs.close(try #require(it.model.items[again]), model: it.model)
            try await eventually("asked") { dialogs.closing != nil }
            #expect(dialogs.closing?.folder == .removable(agent.folder) && dialogs.isAsking)
            #expect(it.model.items[again]?.isLive == true)

            try await it.model.close(again, removingWorktree: true)
            try await eventually("gone") { it.model.items[again] == nil }
            #expect(!work.exists(agent.folder))
            #expect(try await work.git("branch", "--list", agent.branch) != "")

            // Kept when nothing else is asked.
            let (other, second) = try await startAgent(on: 1843, in: it)
            try await it.model.close(other)
            try await eventually("gone") { it.model.items[other] == nil }
            #expect(work.exists(second.folder + "/.git"))
        }
    }

    @Test func anotherSessionInTheFolderKeepsIt() async throws {
        try await withWorkplace { it, work in
            let (address, agent) = try await startAgent(on: 1842, in: it)
            #expect(await it.model.folderToClose(of: address) == .removable(agent.folder))
            try FileManager.default.createDirectory(
                atPath: agent.folder + "/inside", withIntermediateDirectories: false)
            let other = try await it.core.run("cd '\(agent.folder)/inside'; read line")
            try await eventually("the other one there") {
                await it.model.folderToClose(of: address) == .kept(agent.folder, .shared)
            }
            await #expect(throws: TicketAgentProblem.folderKept(agent.folder, .shared)) {
                try await it.model.close(address, removingWorktree: true)
            }
            #expect(work.exists(agent.folder + "/.git"))

            // One that has ended holds nothing.
            try await it.core.hc("send", other, "go")
            try await eventually("ended") { it.model.items[other]?.isLive == false }
            #expect(await it.model.folderToClose(of: address) == .removable(agent.folder))
            // A folder removed by hand is nothing to ask about.
            try FileManager.default.removeItem(atPath: agent.folder)
            #expect(await it.model.folderToClose(of: address) == nil)
        }
    }
}
