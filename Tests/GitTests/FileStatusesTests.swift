import Foundation
import Programs
import Testing

@testable import Git

@Suite struct FileStatusesTests {
    /// A repository of its own on `main`, with a commit, in a folder that is removed after the test.
    private struct Made {
        /// Around the repository. Its path has no link: `/var` is one.
        let folder: String
        var main: String { folder + "/web" }
        var environment: [String: String] {
            [
                "PATH": "/usr/bin:/bin", "HOME": folder, "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1",
                "GIT_AUTHOR_NAME": "Test", "GIT_AUTHOR_EMAIL": "test@example.com", "GIT_COMMITTER_NAME": "Test",
                "GIT_COMMITTER_EMAIL": "test@example.com",
            ]
        }

        func git(_ arguments: String..., in place: String? = nil, fails: Bool = false) async throws {
            let result = try await output(
                of: "/usr/bin/git", arguments, environment, folder: place ?? main, timeout: .seconds(30))
            try #require((result.status != 0) == fails, "git \(arguments): \(result.errors)")
        }

        func write(_ text: String, to file: String, in place: String? = nil) throws {
            let path = "\(place ?? main)/\(file)"
            try FileManager.default.createDirectory(
                atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try text.write(toFile: path, atomically: true, encoding: .utf8)
        }

        func commit(_ files: [String]) async throws {
            for file in files { try write("\(file)\nsecond\nthird\n", to: file) }
            try await git("add", "-A")
            try await git("commit", "-m", "Files")
        }

        func statuses(in place: String? = nil) async throws -> FileStatuses? {
            try await FileStatuses.read(in: place ?? main, environment: environment)
        }
    }

    private func withRepository(_ body: (Made) async throws -> Void) async throws {
        let folder = "/private" + NSTemporaryDirectory() + "pavonis-status-\(UUID().uuidString)"
        let made = Made(folder: folder)
        try FileManager.default.createDirectory(atPath: made.main, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        try await made.git("init", "-b", "main")
        try await made.commit(["file"])
        try await body(made)
    }

    @Test(.timeLimit(.minutes(1))) func saysWhatEachFileIs() async throws {
        try await withRepository { it in
            try await it.commit(["changed", "staged", "removed", "dropped", "old name", "sub/kept"])
            try it.write("more\n", to: "changed")
            try it.write("more\n", to: "staged")
            try await it.git("add", "staged")
            try FileManager.default.removeItem(atPath: it.main + "/removed")
            try await it.git("rm", "-q", "dropped")
            try await it.git("mv", "old name", "nouveau nom été")
            try it.write("new\n", to: "added")
            try await it.git("add", "added")
            try it.write("and more\n", to: "added")
            try it.write("new\n", to: "plus tard")
            try await it.git("add", "-N", "plus tard")
            try it.write("new\n", to: "new/deeper/untracked")
            try it.write("new\n", to: "two\nlines")

            let statuses = try #require(try await it.statuses())
            #expect(
                statuses.files == [
                    "changed": .modified, "staged": .modified, "removed": .deleted, "dropped": .deleted,
                    "nouveau nom été": .renamed, "added": .added, "plus tard": .added,
                    "new/deeper/untracked": .untracked, "two\nlines": .untracked,
                ])
            #expect(statuses.ignored.isEmpty)
        }
    }

    @Test(.timeLimit(.minutes(1))) func saysWhatIsInConflict() async throws {
        try await withRepository { it in
            try await it.commit(["both", "theirs gone"])
            try await it.git("switch", "-c", "other")
            try it.write("theirs\n", to: "both")
            try it.write("theirs\n", to: "added twice")
            try await it.git("rm", "-q", "theirs gone")
            try await it.git("add", "-A")
            try await it.git("commit", "-m", "Theirs")
            try await it.git("switch", "main")
            try it.write("ours\n", to: "both")
            try it.write("ours\n", to: "added twice")
            try it.write("ours\n", to: "theirs gone")
            try await it.git("add", "-A")
            try await it.git("commit", "-m", "Ours")
            try await it.git("merge", "other", fails: true)

            let files = try await it.statuses()?.files
            #expect(files == ["both": .conflicted, "added twice": .conflicted, "theirs gone": .conflicted])
        }
    }

    @Test(.timeLimit(.minutes(1))) func saysWhatIsIgnoredAndListsTheRest() async throws {
        try await withRepository { it in
            try await it.commit([".gitignore-later", "gone later"])
            try it.write("build/\n*.log\n", to: ".gitignore")
            try it.write("x\n", to: "build/deep/out")
            try it.write("x\n", to: "logs/a.log")
            try it.write("x\n", to: "logs/kept")
            try it.write("x\n", to: "été à côté")
            try await it.git("init", "-q", it.main + "/inner")
            try it.write("x\n", to: "inner/own")
            try FileManager.default.removeItem(atPath: it.main + "/gone later")

            let statuses = try #require(try await it.statuses())
            #expect(statuses.ignored == ["build", "logs/a.log"])
            #expect(statuses.isIgnored("build"))
            #expect(statuses.isIgnored("build/deep/out"))
            #expect(statuses.isIgnored("logs/a.log"))
            #expect(!statuses.isIgnored("logs/kept"))
            #expect(!statuses.isIgnored("buil"))

            let list = try await FileStatuses.list(in: statuses.top, environment: it.environment)
            #expect(
                list.sorted()
                    == [
                        ".gitignore", ".gitignore-later", "file", "gone later", "logs/kept", "été à côté",
                    ].sorted())
        }
    }

    @Test(.timeLimit(.minutes(1))) func aConflictIsListedOnce() async throws {
        try await withRepository { it in
            try await it.git("switch", "-c", "other")
            try it.write("theirs\n", to: "file")
            try await it.git("commit", "-am", "Theirs")
            try await it.git("switch", "main")
            try it.write("ours\n", to: "file")
            try await it.git("commit", "-am", "Ours")
            try await it.git("merge", "other", fails: true)
            #expect(try await FileStatuses.list(in: it.main, environment: it.environment) == ["file"])
        }
    }

    /// Asked from inside a folder, and through a link.
    @Test(.timeLimit(.minutes(1))) func saysWhereTheWorktreeAndItsGitAre() async throws {
        try await withRepository { it in
            try it.write("x\n", to: "a/b/new")
            try FileManager.default.createSymbolicLink(atPath: it.folder + "/link", withDestinationPath: it.main)
            let statuses = try #require(try await it.statuses(in: it.folder + "/link/a/b"))
            #expect(statuses.top == it.main)
            #expect(statuses.gitDirectory == it.main + "/.git")
            #expect(statuses.files == ["a/b/new": .untracked])
        }
    }

    @Test(.timeLimit(.minutes(1))) func readsALinkedWorktree() async throws {
        try await withRepository { it in
            let other = it.folder + "/other"
            try await it.git("worktree", "add", "-b", "other", other)
            try it.write("changed\n", to: "file", in: other)
            let statuses = try #require(try await it.statuses(in: other))
            #expect(statuses.top == other)
            #expect(statuses.gitDirectory == it.main + "/.git/worktrees/other")
            #expect(statuses.files == ["file": .modified])
        }
    }

    @Test(.timeLimit(.minutes(1))) func saysNothingWhereThereIsNoWorktree() async throws {
        try await withRepository { it in
            #expect(try await it.statuses(in: it.folder) == nil)
            #expect(try await it.statuses(in: it.folder + "/nowhere") == nil)
            #expect(try await it.statuses(in: it.main + "/.git") == nil)
            try await it.git("clone", "-q", "--bare", it.main, it.folder + "/bare")
            #expect(try await it.statuses(in: it.folder + "/bare") == nil)
            #expect(try await FileStatuses.read(in: it.main, environment: ["PATH": "/nowhere"]) == nil)
        }
    }

    /// A file that was written again, as it was, makes a plain `git status` write the index.
    @Test(.timeLimit(.minutes(1))) func readingLeavesTheIndexAsItWas() async throws {
        try await withRepository { it in
            let index = it.main + "/.git/index"
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSinceNow: -100)], ofItemAtPath: it.main + "/file")
            func state() throws -> [String] {
                let attributes = try FileManager.default.attributesOfItem(atPath: index)
                return [
                    "\(attributes[.systemFileNumber] ?? 0)", "\(attributes[.modificationDate] ?? Date())",
                    try Data(contentsOf: URL(filePath: index)).base64EncodedString(),
                ]
            }
            let before = try state()
            #expect(try await it.statuses()?.files == [:])
            #expect(try state() == before)
            // The test proves nothing unless a plain status would have written it.
            try await it.git("status")
            #expect(try state() != before)
        }
    }
}
