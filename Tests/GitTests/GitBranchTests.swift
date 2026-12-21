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
            var branches = GitBranch.changes(in: inside.path).makeAsyncIterator()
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
            var branches = GitBranch.changes(in: folder.appending(path: "other").path).makeAsyncIterator()
            #expect(await branches.next() == "other")
            try git("switch", "-c", "third", in: folder.appending(path: "other"))
            #expect(await branches.next() == "third")
        }
    }

    @Test(.timeLimit(.minutes(1))) func aFolderCanBecomeAGitFolderAndStopBeingOne() async throws {
        try await withFolder { folder in
            var branches = GitBranch.changes(in: folder.path).makeAsyncIterator()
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
        var branches = GitBranch.changes(in: "/nowhere/at/all").makeAsyncIterator()
        #expect(await branches.next() == .some(nil))
    }

    @Test func readsOnlyWhatItKnows() {
        #expect(GitBranch.name(head: "ref: refs/heads/main\n") == "main")
        #expect(GitBranch.name(head: String(repeating: "a1", count: 20) + "\n") == "a1a1a1a")
        #expect(GitBranch.name(head: "ref: refs/heads/.invalid\n") == nil)
        #expect(GitBranch.name(head: "") == nil)
    }
}
