import Foundation
import Testing

@testable import Git

@Suite struct GitBranchTests {
    /// A folder of its own, removed after the test. Its path has no link: `/var` is one.
    private func withFolder(_ body: (URL) async throws -> Void) async throws {
        let folder = URL(filePath: "/private" + NSTemporaryDirectory()).appending(
            path: "pavonis-git-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try await body(folder)
    }

    private func names(in folder: String) -> AsyncMapSequence<AsyncStream<GitBranch?>, String?>.AsyncIterator {
        GitBranch.changes(in: folder).map { $0?.name }.makeAsyncIterator()
    }

    private func origins(in folder: URL) -> AsyncMapSequence<AsyncStream<GitBranch?>, String?>.AsyncIterator {
        GitBranch.changes(in: folder.path).map { $0?.origin }.makeAsyncIterator()
    }

    /// The user's own settings must not change what a test makes.
    private func git(_ arguments: String..., in folder: URL) throws {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/git")
        process.arguments =
            ["-c", "user.name=Test", "-c", "user.email=test@example.com", "-C", folder.path] + arguments
        process.environment = [
            "PATH": "/usr/bin:/bin", "HOME": folder.path, "GIT_CONFIG_GLOBAL": "/dev/null",
            "GIT_CONFIG_NOSYSTEM": "1", "GIT_DEFAULT_REF_FORMAT": "files",
        ]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0, "git \(arguments)")
    }

    private func makeRepository(_ folder: URL) throws {
        try git("init", "-b", "main", in: folder)
        try git("commit", "--allow-empty", "-m", "First", in: folder)
    }

    @Test(.timeLimit(.minutes(1))) func followsTheBranchFromAFolderInside() async throws {
        try await withFolder { folder in
            try makeRepository(folder)
            let inside = folder.appending(path: "a/b")
            try FileManager.default.createDirectory(at: inside, withIntermediateDirectories: true)
            var branches = names(in: inside.path)
            #expect(await branches.next() == "main")
            try git("switch", "-c", "feat/1842-refund", in: folder)
            #expect(await branches.next() == "feat/1842-refund")
            try git("switch", "main", in: folder)
            #expect(await branches.next() == "main")
            try git("switch", "--detach", in: folder)
            let commit = try #require(await branches.next() ?? nil)
            #expect(commit.count == 7 && commit.allSatisfy(\.isHexDigit))
        }
    }

    @Test(.timeLimit(.minutes(1))) func aWorktreeHasItsOwnBranch() async throws {
        try await withFolder { folder in
            let main = folder.appending(path: "main")
            try FileManager.default.createDirectory(at: main, withIntermediateDirectories: true)
            try makeRepository(main)
            try git("worktree", "add", "-b", "other", "../other", in: main)
            var branches = names(in: folder.appending(path: "other").path)
            #expect(await branches.next() == "other")
            try git("switch", "-c", "third", in: folder.appending(path: "other"))
            #expect(await branches.next() == "third")
        }
    }

    @Test(.timeLimit(.minutes(1))) func aFolderCanBecomeAGitFolderAndStopBeingOne() async throws {
        try await withFolder { folder in
            var branches = names(in: folder.path)
            #expect(await branches.next() == .some(nil))
            try git("init", "-b", "main", in: folder)
            #expect(await branches.next() == "main")
            try FileManager.default.removeItem(at: folder.appending(path: ".git"))
            #expect(await branches.next() == .some(nil))
            try git("init", "-b", "again", in: folder)
            #expect(await branches.next() == "again")
        }
    }

    @Test func aMissingFolderHasNoBranch() async {
        var branches = names(in: "/nowhere/at/all")
        #expect(await branches.next() == .some(nil))
    }

    @Test(.timeLimit(.minutes(1))) func aCloneAndItsWorktreeSayWhereTheyComeFrom() async throws {
        try await withFolder { folder in
            let (main, clone) = (folder.appending(path: "main"), folder.appending(path: "clone"))
            try FileManager.default.createDirectory(at: main, withIntermediateDirectories: true)
            try makeRepository(main)
            try git("clone", main.path, clone.path, in: folder)
            var cloned = origins(in: clone)
            #expect(await cloned.next() == main.path)

            try git("worktree", "add", "-b", "other", "../worktree", in: clone)
            var worktree = origins(in: folder.appending(path: "worktree"))
            #expect(await worktree.next() == main.path)
            // The config is not in the git folder of a worktree.
            try git("remote", "set-url", "origin", "https://gitlab.example/atelier/web.git", in: clone)
            #expect(await worktree.next() == "https://gitlab.example/atelier/web.git")
        }
    }

    @Test(.timeLimit(.minutes(1))) func anOriginCanBeAddedLater() async throws {
        try await withFolder { folder in
            try makeRepository(folder)
            var origins = origins(in: folder)
            #expect(await origins.next() == .some(nil))
            try git("remote", "add", "other", "https://gitlab.example/atelier/other.git", in: folder)
            try git("remote", "add", "origin", "git@gitlab.example:atelier/web.git", in: folder)
            #expect(await origins.next() == "git@gitlab.example:atelier/web.git")
        }
    }

    @Test(
        arguments: [
            ("[remote \"origin\"]\n\turl = a\n", "a"),
            ("[Remote \"origin\"]\n  URL=a\n", "a"),
            ("[remote \"origin\"] url = a\n", "a"),
            ("[remote \"origin\"]\nurl = a # mine\n", "a"),
            ("[remote \"origin\"]\nurl = a;mine\n", "a"),
            ("[remote \"origin\"]\nurl = \"a#b\"\n", "a#b"),
            ("[remote \"origin\"]\n# url = no\n; url = no\nfetch = +x\nurl = a\nurl = b\n", "a"),
            ("[remote \"origin\"]\r\nurl = a\r\n", "a"),
            ("[remote \"up\"]\nurl = b\n[remote \"origin\"]\nurl = a\n[core]\nurl = c\n", "a"),
            ("[remote \"Origin\"]\nurl = a\n", nil),
            ("[remote \"origin\"]\npushurl = a\n[branch \"main\"]\nurl = b\n", nil),
            ("[remote \"origin\"]\nurl = half\\\nrest\n", nil),
            ("", nil),
        ] as [(String, String?)])
    func readsTheOriginAsGitDoes(config: String, origin: String?) {
        #expect(GitBranch.origin(config: config) == origin)
    }

    @Test func readsOnlyWhatItKnows() {
        #expect(GitBranch.name(head: "ref: refs/heads/main\n") == "main")
        #expect(GitBranch.name(head: String(repeating: "a1", count: 20) + "\n") == "a1a1a1a")
        #expect(GitBranch.name(head: "ref: refs/heads/.invalid\n") == nil)
        #expect(GitBranch.name(head: "") == nil)
    }
}
