import Foundation
import Programs
import Testing

@testable import Git

@Suite struct RepositoryTests {
    /// A repository of its own, with one commit on `main`, in a folder that is removed after the test.
    private struct Made {
        /// Around the repository, for what a test puts beside it. Its path has no link: `/var` is one.
        let folder: String
        var main: String { folder + "/web" }
        /// The user's own settings must not change what a test makes.
        var environment: [String: String] {
            [
                "PATH": "/usr/bin:/bin", "HOME": folder, "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1",
                "GIT_DEFAULT_REF_FORMAT": "files", "GIT_AUTHOR_NAME": "Test",
                "GIT_AUTHOR_EMAIL": "test@example.com", "GIT_COMMITTER_NAME": "Test",
                "GIT_COMMITTER_EMAIL": "test@example.com",
            ]
        }

        @discardableResult
        func git(_ arguments: String..., in place: String? = nil) async throws -> String {
            let result = try await output(
                of: "/usr/bin/git", arguments, environment, folder: place ?? main, timeout: .seconds(30))
            try #require(result.status == 0, "git \(arguments): \(result.errors)")
            return result.output.trimmingCharacters(in: .newlines)
        }

        func write(_ text: String, to file: String, in place: String) throws {
            try text.write(toFile: "\(place)/\(file)", atomically: true, encoding: .utf8)
        }

        func hook(_ script: String) throws {
            let file = main + "/.git/hooks/post-checkout"
            try "#!/bin/sh\n\(script)\n".write(toFile: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file)
        }

        func repository(from place: String? = nil) async throws -> Repository {
            try await Repository(containing: place ?? main, environment: environment)
        }

        func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }

        /// All that a refusal must leave as it was: the references, the worktrees and what is beside them.
        func snapshot() async throws -> [String] {
            [
                try await git("for-each-ref"),
                try await git("worktree", "list", "--porcelain"),
                try FileManager.default.contentsOfDirectory(atPath: folder).sorted().joined(separator: "\n"),
            ]
        }
    }

    private func withRepository(_ body: (Made) async throws -> Void) async throws {
        let folder = "/private" + NSTemporaryDirectory() + "pavonis-git-\(UUID().uuidString)"
        let made = Made(folder: folder)
        try FileManager.default.createDirectory(atPath: made.main, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        try await made.git("init", "-b", "main")
        try made.write("one\n", to: "file", in: made.main)
        try await made.git("add", "file")
        try await made.git("commit", "-m", "First")
        try await body(made)
    }

    @Test(.timeLimit(.minutes(1))) func isFoundFromAnyFolderOfIt() async throws {
        try await withRepository { it in
            try FileManager.default.createDirectory(atPath: it.main + "/a/b", withIntermediateDirectories: true)
            #expect(try await it.repository(from: it.main + "/a/b").folder == it.main)
            try await it.git("worktree", "add", "-b", "other", "../other")
            #expect(try await it.repository(from: it.folder + "/other").folder == it.main)

            await #expect(throws: GitProblem.notARepository(it.folder)) { try await it.repository(from: it.folder) }
            await #expect(throws: GitProblem.noGit) {
                try await Repository(containing: it.main, environment: ["PATH": "/nowhere"])
            }
        }
    }

    @Test(.timeLimit(.minutes(1))) func startsFromTheMainBranchOfTheRemoteElseFromItsOwn() async throws {
        try await withRepository { it in
            #expect(try await it.repository().startingPoint() == "main")
            let clone = it.folder + "/clone"
            try await it.git("clone", it.main, clone, in: it.folder)
            try await it.git("switch", "-c", "work", in: clone)
            #expect(try await it.repository(from: clone).startingPoint() == "origin/main")
            // A remote HEAD that leads nowhere says nothing.
            try await it.git("symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/gone", in: clone)
            #expect(try await it.repository(from: clone).startingPoint() == "work")
            try await it.git("switch", "--detach", in: clone)
            #expect(try await it.repository(from: clone).startingPoint() == "HEAD")
        }
    }

    @Test(.timeLimit(.minutes(1))) func saysWhetherTheFolderHoldsWhatIsNotCommitted() async throws {
        try await withRepository { it in
            #expect(try await it.repository().hasChanges() == false)
            try await it.git("config", "status.showUntrackedFiles", "no")
            try it.write("new\n", to: "new", in: it.main)
            #expect(try await it.repository().hasChanges())
        }
    }

    @Test(.timeLimit(.minutes(1))) func proposesTheNextNameThatIsFree() async throws {
        try await withRepository { it in
            let repository = try await it.repository()
            let path = it.folder + "/web-1842"
            func free() async throws -> [String] {
                let pair = try await repository.free(branch: "1842-refund", folder: path)
                return [pair.branch, pair.folder]
            }
            #expect(try await free() == ["1842-refund", path])
            try await it.git("branch", "1842-Refund")
            #expect(try await free() == ["1842-refund-2", path + "-2"])
            try FileManager.default.createDirectory(atPath: path + "-2", withIntermediateDirectories: false)
            #expect(try await free() == ["1842-refund-3", path + "-3"])
            try await it.git("remote", "add", "origin", it.folder + "/nowhere")
            try await it.git("update-ref", "refs/remotes/origin/1842-refund-3", "HEAD")
            #expect(try await free() == ["1842-refund-4", path + "-4"])
        }
    }

    @Test(.timeLimit(.minutes(1))) func refusesBeforeChangingAnything() async throws {
        try await withRepository { it in
            try await it.git("remote", "add", "origin", it.folder + "/nowhere")
            try await it.git("update-ref", "refs/remotes/origin/theirs", "HEAD")
            try await it.git("branch", "mine")
            try await it.git("branch", "feat/inside")
            try FileManager.default.createDirectory(atPath: it.folder + "/plain", withIntermediateDirectories: false)
            try await it.git("worktree", "add", "-b", "busy", "../busy")
            try it.write("work\n", to: "work", in: it.folder + "/busy")
            let repository = try await it.repository()
            let path = it.folder + "/new"
            let refused: [(path: String, branch: String, start: String, problem: GitProblem)] = [
                ("new", "new", "main", .badFolder("new")),
                (path, "a b", "main", .badBranch("a b")),
                (path, "-x", "main", .badBranch("-x")),
                (path, "@{-1}", "main", .badBranch("@{-1}")),
                (path, "", "main", .badBranch("")),
                (path, "mine", "main", .branchExists("mine")),
                (path, "Mine", "main", .branchExists("Mine")),
                (path, "theirs", "main", .branchExists("theirs")),
                (it.folder + "/plain", "new", "main", .folderExists(it.folder + "/plain", hasWork: false)),
                (it.folder + "/busy", "new", "main", .folderExists(it.folder + "/busy", hasWork: true)),
                (path, "new", "nowhere", .unknownStart("nowhere")),
                (path, "new", "--all", .unknownStart("--all")),
            ]
            let before = try await it.snapshot()
            for each in refused {
                await #expect(throws: each.problem, "\(each.branch) from \(each.start)") {
                    try await repository.addWorktree(at: each.path, branch: each.branch, from: each.start)
                }
                #expect(try await it.snapshot() == before, "\(each.problem)")
            }
            // `feat` is no branch, although one starts with it. Git itself says that it cannot be.
            await #expect {
                try await repository.addWorktree(at: path, branch: "feat", from: "main")
            } throws: {
                if case GitProblem.refused = $0 { true } else { false }
            }
            #expect(try await it.snapshot() == before)
        }
    }

    /// Also a folder that was removed by hand, and that git still has as a worktree.
    @Test(.timeLimit(.minutes(1))) func whatGitItselfRefusesLeavesNoBranch() async throws {
        try await withRepository { it in
            try await it.git("worktree", "add", "-b", "old", "../old")
            try FileManager.default.removeItem(atPath: it.folder + "/old")
            let locked = it.folder + "/locked"
            try FileManager.default.createDirectory(
                atPath: locked, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o555])
            let repository = try await it.repository()
            let before = try await it.snapshot()
            for path in [it.folder + "/old", locked + "/new"] {
                await #expect {
                    try await repository.addWorktree(at: path, branch: "new", from: "main")
                } throws: {
                    if case GitProblem.refused(let words) = $0 { words.contains("fatal:") } else { false }
                }
                #expect(try await it.snapshot() == before, "\(path)")
            }
        }
    }

    @Test(.timeLimit(.minutes(1)), arguments: ["exit 1", "echo not today >&2; exit 127"])
    func aHookThatFailsLeavesNothing(script: String) async throws {
        try await withRepository { it in
            try it.hook(script)
            let repository = try await it.repository()
            let before = try await it.snapshot()
            await #expect {
                try await repository.addWorktree(at: it.folder + "/new", branch: "new", from: "main")
            } throws: {
                if case GitProblem.refused = $0 { true } else { false }
            }
            #expect(try await it.snapshot() == before)
        }
    }

    @Test(.timeLimit(.minutes(1))) func aHookThatLeavesAFileKeepsTheFolderAndSaysSo() async throws {
        try await withRepository { it in
            try it.hook("touch left; exit 1")
            let repository = try await it.repository()
            let path = it.folder + "/new"
            await #expect {
                try await repository.addWorktree(at: path, branch: "new", from: "main")
            } throws: {
                if case GitProblem.stayed(path, "new", _) = $0 { true } else { false }
            }
            #expect(it.exists(path + "/left"))
            #expect(try await it.git("branch", "--list", "new") != "")
        }
    }

    @Test(.timeLimit(.minutes(1))) func undoLeavesABranchThatHasMoved() async throws {
        try await withRepository { it in
            let repository = try await it.repository()
            let unused = try await repository.addWorktree(at: it.folder + "/unused", branch: "unused", from: "main")
            try await repository.undo(unused)
            #expect(!it.exists(unused.folder))
            #expect(try await it.git("branch", "--list", "unused") == "")

            let moved = try await repository.addWorktree(at: it.folder + "/moved", branch: "moved", from: "main")
            try await it.git("commit", "--allow-empty", "-m", "Second", in: moved.folder)
            try await repository.undo(moved)
            #expect(!it.exists(moved.folder))
            #expect(try await it.git("log", "-1", "--format=%s", "moved") == "Second")
        }
    }

    enum Work: CaseIterable { case untracked, modified, staged, hidden, detached }

    @Test(.timeLimit(.minutes(1)), arguments: Work.allCases)
    func keepsAFolderThatHoldsWork(_ work: Work) async throws {
        try await withRepository { it in
            let repository = try await it.repository()
            let path = it.folder + "/new"
            let made = try await repository.addWorktree(at: path, branch: "new", from: "main")
            switch work {
            case .untracked: try it.write("new\n", to: "new", in: path)
            case .modified: try it.write("two\n", to: "file", in: path)
            case .staged:
                try it.write("two\n", to: "file", in: path)
                try await it.git("add", "file", in: path)
            case .hidden:
                try await it.git("config", "status.showUntrackedFiles", "no")
                try it.write("new\n", to: "new", in: path)
            case .detached:
                try await it.git("switch", "--detach", in: path)
                try await it.git("commit", "--allow-empty", "-m", "Alone", in: path)
            }
            #expect(try await Repository.state(of: path, environment: it.environment) == .hasWork)
            await #expect(throws: GitProblem.holdsWork(path)) { try await repository.removeWorktree(path) }
            #expect(it.exists(path + "/file"))
            // Nor does taking it back force git's hand.
            if work != .detached {
                await #expect { try await repository.undo(made) } throws: {
                    if case GitProblem.stayed = $0 { true } else { false }
                }
                #expect(it.exists(path + "/file"))
            }
        }
    }

    @Test(.timeLimit(.minutes(1))) func removesACleanFolderAndKeepsItsBranch() async throws {
        try await withRepository { it in
            let repository = try await it.repository()
            let path = it.folder + "/à côté 1842"
            _ = try await repository.addWorktree(at: path, branch: "1842-été", from: "main")
            try await it.git("commit", "--allow-empty", "-m", "Second", in: path)
            // Without a branch, on a commit that a branch keeps.
            try await it.git("switch", "--detach", in: path)
            #expect(try await Repository.state(of: path, environment: it.environment) == .clean)
            try await repository.removeWorktree(path)
            #expect(!it.exists(path))
            #expect(try await Repository.state(of: path, environment: it.environment) == .gone)
            #expect(try await it.git("log", "-1", "--format=%s", "1842-été") == "Second")

            await #expect(throws: GitProblem.badFolder(it.main)) { try await repository.removeWorktree(it.main) }
            #expect(it.exists(it.main + "/file"))
        }
    }

    /// Git lists its own folder as the main worktree of a submodule.
    @Test(.timeLimit(.minutes(1))) func worksInASubmodule() async throws {
        try await withRepository { it in
            let around = it.folder + "/around"
            try await it.git("init", "-b", "main", around, in: it.folder)
            try await it.git(
                "-c", "protocol.file.allow=always", "submodule", "add", "-q", it.main, "inside", in: around)
            let inside = around + "/inside"
            #expect(try await it.repository(from: inside).folder == inside)
            let path = it.folder + "/beside"
            _ = try await it.repository(from: inside).addWorktree(at: path, branch: "new", from: "main")

            // As on closing a session: the repository is found from the folder to remove.
            let repository = try await it.repository(from: path)
            #expect(repository.folder == inside)
            await #expect(throws: GitProblem.badFolder(inside)) { try await repository.removeWorktree(inside) }
            try await repository.removeWorktree(path)
            #expect(!it.exists(path))
        }
    }

    @Test(.timeLimit(.minutes(1))) func theNewBranchFollowsNoOther() async throws {
        try await withRepository { it in
            let clone = it.folder + "/clone"
            try await it.git("clone", it.main, clone, in: it.folder)
            let repository = try await it.repository(from: clone)
            let made = try await repository.addWorktree(at: it.folder + "/new", branch: "new", from: "origin/main")
            #expect(try await it.git("rev-parse", "HEAD", in: made.folder) == made.commit)
            #expect(try await it.git("for-each-ref", "--format=%(upstream)", "refs/heads/new", in: clone) == "")
        }
    }
}
