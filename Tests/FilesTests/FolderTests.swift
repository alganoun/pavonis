import Foundation
import Testing

@testable import Files

/// A folder of its own, by its real path, that is removed after the test.
private func withFolder(_ body: (String) async throws -> Void) async throws {
    let folder = FolderEvents.realPath(NSTemporaryDirectory()) + "/pavonis-files-\(UUID().uuidString)"
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: folder) }
    try await body(folder)
}

private func make(_ paths: String..., in folder: String) throws {
    for path in paths {
        let full = "\(folder)/\(path)"
        let parent = (full as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: true)
        if path.hasSuffix("/") {
            try FileManager.default.createDirectory(atPath: full, withIntermediateDirectories: true)
        } else {
            try Data().write(to: URL(filePath: full))
        }
    }
}

private func link(_ path: String, to target: String) throws {
    try FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: target)
}

@Suite struct FolderListingTests {
    @Test func foldersComeFirstThenFilesAsTheFinderOrdersThem() async throws {
        try await withFolder { folder in
            try make("file10", "file9", "Beta", "alpha", ".env", "zoo/", "Apps/", ".git/", ".DS_Store", in: folder)
            let entries = try #require(FolderEntry.all(in: folder))
            #expect(entries.map(\.name) == ["Apps", "zoo", ".env", "alpha", "Beta", "file9", "file10"])
            #expect(entries.map(\.isFolder) == [true, true, false, false, false, false, false])
        }
    }

    /// In a linked worktree, `.git` is a file.
    @Test func aGitFileIsLeftOutToo() async throws {
        try await withFolder { folder in
            try make(".git", "code", in: folder)
            #expect(FolderEntry.all(in: folder)?.map(\.name) == ["code"])
        }
    }

    @Test func aLinkIsWhatItLeadsTo() async throws {
        try await withFolder { folder in
            try make("real/inside", "file", in: folder)
            try link(folder + "/to-folder", to: "real")
            try link(folder + "/to-file", to: "file")
            try link(folder + "/to-nothing", to: "gone")
            let entries = try #require(FolderEntry.all(in: folder))
            #expect(entries.filter(\.isFolder).map(\.name) == ["real", "to-folder"])
            #expect(entries.filter { !$0.isFolder }.map(\.name) == ["file", "to-file", "to-nothing"])
        }
    }

    @Test func whatCannotBeReadIsNoEmptyFolder() async throws {
        try await withFolder { folder in
            #expect(FolderEntry.all(in: folder) == [])
            #expect(FolderEntry.all(in: folder + "/gone") == nil)
            try make("file", in: folder)
            #expect(FolderEntry.all(in: folder + "/file") == nil)
        }
    }

    @Test func walkGoesBreadthFirstAndStaysOutOfHiddenFoldersAndLinks() async throws {
        try await withFolder { folder in
            try make("a/b/deep", "a/near", "top", ".hidden", ".cache/inside", ".git/config", in: folder)
            try link(folder + "/again", to: "a")
            try link(folder + "/to-file", to: "top")
            let (files, isWhole) = FolderEntry.walk(folder, limit: 100)
            #expect(isWhole)
            #expect(Set(files.prefix(3)) == [".hidden", "to-file", "top"])
            #expect(Array(files.dropFirst(3)) == ["a/near", "a/b/deep"])
        }
    }

    @Test func walkStopsAtItsLimit() async throws {
        try await withFolder { folder in
            try make("one", "two", "a/three", in: folder)
            let short = FolderEntry.walk(folder, limit: 2)
            #expect(Set(short.files) == ["one", "two"])
            #expect(!short.isWhole)
            let exact = FolderEntry.walk(folder, limit: 3)
            #expect(exact.files.count == 3)
            #expect(exact.isWhole)
        }
    }

    @Test func walkStaysOutOfTheFoldersThatMacOSAsksFor() async throws {
        try await withFolder { folder in
            let home = folder + "/me"
            try make("Documents/private", "Library/private", "code/Documents/mine", "code/main", in: home)
            #expect(
                Set(FolderEntry.walk(home, limit: 100, home: home).files) == ["code/main", "code/Documents/mine"])
            // From above the home folder too.
            #expect(
                Set(FolderEntry.walk(folder, limit: 100, home: home).files)
                    == ["me/code/main", "me/code/Documents/mine"])
            // Asked for by the user, it is read.
            #expect(FolderEntry.walk(home + "/Documents", limit: 100, home: home).files == ["private"])
        }
    }

    @Test func walkStopsWhenItsTaskIsCancelled() async throws {
        try await withFolder { folder in
            try make("file", in: folder)
            let task = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                return FolderEntry.walk(folder, limit: 100)
            }
            let found = await task.value
            #expect(found.files.isEmpty)
            #expect(!found.isWhole)
        }
    }
}

@Suite struct FolderEventsTests {
    /// Reads until the path is told. The time limit of the test ends a wait for what never comes.
    private func wait(for path: String, in events: inout AsyncStream<[String]>.Iterator) async {
        while let paths = await events.next() {
            if paths.contains(path) { return }
        }
        Issue.record("The stream ended before \(path)")
    }

    @Test(.timeLimit(.minutes(1))) func tellsAChangedANewAndARemovedFile() async throws {
        try await withFolder { folder in
            try make("a/changed", "a/removed", in: folder)
            // Else the events of their making could stand for those that are looked for.
            try await Task.sleep(for: .seconds(1))
            var events = FolderEvents.changes(under: [folder]).makeAsyncIterator()
            try Data("new".utf8).write(to: URL(filePath: folder + "/a/changed"))
            await wait(for: folder + "/a/changed", in: &events)
            try make("a/new", in: folder)
            await wait(for: folder + "/a/new", in: &events)
            try FileManager.default.removeItem(atPath: folder + "/a/removed")
            await wait(for: folder + "/a/removed", in: &events)
        }
    }

    @Test(.timeLimit(.minutes(1))) func tellsAFolderThatIsRemovedAndMadeAgain() async throws {
        try await withFolder { folder in
            let watched = folder + "/watched"
            try make("watched/", in: folder)
            var events = FolderEvents.changes(under: [watched]).makeAsyncIterator()
            try FileManager.default.removeItem(atPath: watched)
            await wait(for: watched, in: &events)
            try make("watched/", in: folder)
            await wait(for: watched, in: &events)
            try make("watched/after", in: folder)
            await wait(for: watched + "/after", in: &events)
        }
    }

    @Test func aRealPathHasNoLink() async throws {
        try await withFolder { folder in
            try make("real/file", in: folder)
            try link(folder + "/link", to: "real")
            #expect(FolderEvents.realPath(folder + "/link/file") == folder + "/real/file")
            #expect(folder.hasPrefix("/private/"))
            #expect(FolderEvents.realPath(folder + "/gone") == folder + "/gone")
        }
    }
}
