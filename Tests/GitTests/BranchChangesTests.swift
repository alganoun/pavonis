import Foundation
import Programs
import Testing

@testable import Git

@Suite struct BranchChangesTests {
    /// A repository of its own on `main`, without a commit, in a folder that is removed after the test.
    private struct Made {
        /// Around the repository. Its path has no link: `/var` is one.
        let folder: String
        var name = "web"
        var main: String { folder + "/" + name }
        var environment: [String: String] {
            [
                "PATH": "/usr/bin:/bin", "HOME": folder, "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1",
                "GIT_DEFAULT_REF_FORMAT": "files", "GIT_AUTHOR_NAME": "Test", "GIT_AUTHOR_EMAIL": "test@example.com",
                "GIT_COMMITTER_NAME": "Test", "GIT_COMMITTER_EMAIL": "test@example.com",
            ]
        }

        @discardableResult
        func git(_ arguments: String..., in place: String? = nil, fails: Bool = false) async throws -> String {
            let said = try await said(arguments, in: place, fails: fails)
            return String(decoding: said, as: UTF8.self).trimmingCharacters(in: .newlines)
        }

        func said(_ arguments: [String], in place: String? = nil, fails: Bool = false) async throws -> Data {
            let result = try await bytes(
                of: "/usr/bin/git", arguments, environment, folder: place ?? main, timeout: .seconds(60))
            try #require((result.status != 0) == fails, "git \(arguments): \(result.errors)")
            return result.output
        }

        func write(_ text: String, to file: String, in place: String? = nil) throws {
            try write(Data(text.utf8), to: file, in: place)
        }

        func write(_ data: Data, to file: String, in place: String? = nil) throws {
            let path = "\(place ?? main)/\(file)"
            try FileManager.default.createDirectory(
                atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            // In place, so that a file keeps its mode.
            if FileManager.default.createFile(atPath: path + ".new", contents: data) {
                _ = rename(path + ".new", path)
            }
        }

        func remove(_ file: String) throws { try FileManager.default.removeItem(atPath: "\(main)/\(file)") }

        func move(_ file: String, to other: String) throws {
            try FileManager.default.moveItem(atPath: "\(main)/\(file)", toPath: "\(main)/\(other)")
        }

        func commit(_ subject: String, in place: String? = nil) async throws {
            try await git("add", "-A", in: place)
            try await git("commit", "-q", "--allow-empty", "-m", subject, in: place)
        }

        func changes(in place: String? = nil) async throws -> BranchChanges {
            try #require(try await BranchChanges.read(in: place ?? main, environment: environment))
        }

        /// The index and the names of the objects: what a read must not write.
        func untouchable() throws -> [String] {
            let index = try Data(contentsOf: URL(filePath: main + "/.git/index"))
            let objects = try FileManager.default.subpathsOfDirectory(atPath: main + "/.git/objects")
            return [index.base64EncodedString()] + objects.sorted()
        }
    }

    private func withRepository(named name: String = "web", _ body: (Made) async throws -> Void) async throws {
        let folder = "/private" + NSTemporaryDirectory() + "pavonis-changes-\(UUID().uuidString)"
        let made = Made(folder: folder, name: name)
        try FileManager.default.createDirectory(atPath: made.main, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        try await made.git("init", "-q", "-b", "main")
        try await body(made)
    }

    /// Lines that no other file has, so that git pairs a renamed file with its own.
    private func lines(_ name: String, _ count: Int = 12) -> String {
        (1...count).map { "\(name) \($0)\n" }.joined()
    }

    private func statuses(_ changes: BranchChanges) -> [String: FileStatuses.Status] {
        Dictionary(uniqueKeysWithValues: changes.files.map { ($0.path, $0.status) })
    }

    private func fingerprints(_ it: Made) async throws -> [String: String] {
        Dictionary(uniqueKeysWithValues: try await it.changes().files.map { ($0.path, $0.fingerprint) })
    }

    /// The hunks of a patch, written as git writes them.
    private func written(_ patch: Patch) -> [String] {
        patch.hunks.flatMap { hunk in
            [hunk.heading]
                + hunk.lines.map { line in
                    switch line.kind {
                    case .context: " " + line.text
                    case .added: "+" + line.text
                    case .removed: "-" + line.text
                    case .noNewline: "\\ " + line.text
                    }
                }
        }
    }

    /// The lines of the hunks that a plain `git diff` shows: all that follows the first "@@" of each section.
    private func hunkLines(_ diff: Data) -> [String] {
        var lines: [String] = []
        var isInHunks = false
        for bytes in diff.dropLast().split(separator: 10, omittingEmptySubsequences: false) {
            let line =
                String(validating: bytes, as: UTF8.self) ?? String(bytes: bytes, encoding: .windowsCP1252) ?? "?"
            if line.hasPrefix("diff --git ") { isInHunks = false }
            if line.hasPrefix("@@ ") { isInHunks = true }
            if isInHunks { lines.append(line) }
        }
        return lines
    }

    @Test(.timeLimit(.minutes(5))) func theDiffIsTheOneOfGitDiff() async throws {
        try await withRepository { it in
            let link = "to link"
            let crlf = lines("crlf").replacingOccurrences(of: "\n", with: "\r\n")
            let latin = try #require(lines("latin é").data(using: .isoLatin1))
            for name in [
                "modified", "removed", "removed by git", "moved by git", "moved on disk", "moved and edited", "mode",
                link, "with space", "été", "a \"quote\"", "two\nlines", "becomes folder", "folder/inside",
            ] {
                try it.write(lines(name), to: name)
            }
            try it.write("first\n-- a/x\nlast\n", to: "looks like a header")
            try it.write("no end\nof file", to: "no final newline")
            try it.write(crlf, to: "crlf")
            try it.write(latin, to: "latin")
            try it.write(Data([0, 1, 2, 3]), to: "binary")
            try it.write((1...200_000).map { "old \($0)\n" }.joined(), to: "big")
            try await it.commit("Files")
            try await it.git("switch", "-q", "-c", "feature")

            // Committed.
            try it.write(lines("modified").replacingOccurrences(of: "modified 6\n", with: "six\n"), to: "modified")
            try await it.git("rm", "-q", "removed by git")
            try await it.git("mv", "moved by git", "moved here")
            try await it.commit("Some changes")
            // Staged.
            try it.write("first\n++ b/x\nlast\n", to: "looks like a header")
            try it.write(lines("staged"), to: "added and staged")
            try await it.git("add", "-A")
            // Neither.
            try it.remove("removed")
            try it.move("moved on disk", to: "found on disk")
            try it.remove("moved and edited")
            try it.write(lines("moved and edited") + "one more\n", to: "edited after its move")
            try it.write(lines("untracked"), to: "deeper/added")
            try it.write("", to: "empty")
            try it.write(Data([0, 9, 9]), to: "binary")
            try it.write(Data([7, 0, 7]), to: "new binary")
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: it.main + "/mode")
            try it.remove(link)
            try FileManager.default.createSymbolicLink(
                atPath: "\(it.main)/\(link)", withDestinationPath: "modified")
            for name in ["with space", "été", "a \"quote\"", "two\nlines"] {
                try it.write(lines(name) + "more\n", to: name)
            }
            try it.write(lines("new"), to: "new with space é \"q\"\nand a second line")
            try it.write("no end\nof this file", to: "no final newline")
            try it.write(crlf.replacingOccurrences(of: "crlf 5\r\n", with: "five\r\n"), to: "crlf")
            try it.write(latin + [0xE0, 10], to: "latin")
            try it.write((1...200_000).map { "new \($0)\n" }.joined(), to: "big")
            try it.remove("becomes folder")
            try it.write("x\n", to: "becomes folder/new")
            try it.remove("folder")
            try it.write("y\n", to: "folder")

            let changes = try await it.changes()
            #expect(changes.base.name == "main")

            let copy = it.folder + "/copy"
            try FileManager.default.copyItem(atPath: it.main, toPath: copy)
            try await it.git("add", "-A", "-N", in: copy)
            let base = changes.base.commit
            func fields(_ option: String) async throws -> [String] {
                let said = try await it.said(["diff", option, "-z", base], in: copy)
                return said.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
            }
            var names: [String] = []
            for file in changes.files {
                switch file.status {
                case .added: names.append("A")
                case .deleted: names.append("D")
                case .renamed: names.append("R")
                default: names.append(file.path == link ? "T" : "M")
                }
                names += [file.oldPath, file.path].compactMap(\.self)
            }
            // Without the score that follows the letter of a rename.
            let expected = try await fields("--name-status").map { $0.wholeMatch(of: /R\d+/) == nil ? $0 : "R" }
            #expect(names == expected)

            var counts: [String] = []
            for file in changes.files {
                let numbers = "\(file.added.map(String.init) ?? "-")\t\(file.removed.map(String.init) ?? "-")\t"
                counts += file.oldPath.map { [numbers, $0, file.path] } ?? [numbers + file.path]
            }
            let numbers = try await fields("--numstat")
            #expect(counts == numbers)

            // The hunks of all the files, one after the other, against those of one plain diff. No line of these files
            // has a "\r" but those that end with "\r\n", where it is not part of the text.
            let plain = hunkLines(try await it.said(["diff", base], in: copy)).map {
                $0.hasSuffix("\r") ? String($0.dropLast()) : $0
            }
            var mine: [String] = []
            for file in changes.files {
                let patch = file.patch(limit: .max)
                #expect(patch.isWhole)
                #expect(patch.isBinary == (file.added == nil), "\(file.path)")
                mine += written(patch)
            }
            // Not the arrays in `#expect`: it takes for ever to say how two long ones differ.
            let different = zip(mine, plain).enumerated().first { $0.element.0 != $0.element.1 }
            #expect(different == nil)
            #expect(mine.count == plain.count)
            #expect(plain.count > 400_000)

            // What the test is about is there.
            let found = statuses(changes)
            #expect(found["found on disk"] == .renamed)
            #expect(found["edited after its move"] == .renamed)
            #expect(found["moved here"] == .renamed)
            #expect(found["empty"] == .added)
            #expect(found["new with space é \"q\"\nand a second line"] == .added)
            let files = Dictionary(uniqueKeysWithValues: changes.files.map { ($0.path, $0) })
            #expect(files["big"]?.added == 200_000)
            #expect(files["big"]?.removed == 200_000)
            #expect(files["binary"]?.added == nil)
            #expect(files["mode"]?.patch(limit: .max).modes == Patch.Modes(old: "100644", new: "100755"))
            #expect(files[link]?.patch(limit: .max).modes == Patch.Modes(old: "100644", new: "120000"))
            #expect(files["modified"]?.patch(limit: .max).modes == nil)
            #expect(files["latin"]?.patch(limit: .max).hunks.last?.lines.last?.text == "à")
        }
    }

    /// What was read is not to be read again because its content was staged or committed.
    @Test(.timeLimit(.minutes(1))) func theFingerprintOfAFileStaysThroughItsCommit() async throws {
        try await withRepository { it in
            try it.write("one\n", to: "modified")
            try it.write(Data([0, 1]), to: "binary")
            try await it.commit("Files")
            try await it.git("switch", "-q", "-c", "feature")
            try it.write("two\n", to: "modified")
            try it.write(Data([0, 2]), to: "binary")
            try it.write("new\n", to: "new")
            try it.write("", to: "empty")
            let before = try await fingerprints(it)
            #expect(before.count == 4 && Set(before.values).count == 4)
            try await it.git("add", "-A")
            #expect(try await fingerprints(it) == before)
            try await it.git("commit", "-q", "-m", "All")
            #expect(try await fingerprints(it) == before)
        }
    }

    @Test(.timeLimit(.minutes(1))) func theFingerprintChangesOnlyWithTheContentOfItsFile() async throws {
        try await withRepository { it in
            try it.write("one\n", to: "text")
            try it.write(Data([0, 1]), to: "binary")
            try await it.commit("Files")
            try await it.git("switch", "-q", "-c", "feature")
            try it.write("two\n", to: "text")
            try it.write(Data([0, 2]), to: "binary")
            let first = try await fingerprints(it)

            try it.write("three\n", to: "text")
            let edited = try await fingerprints(it)
            #expect(edited["text"] != first["text"] && edited["binary"] == first["binary"])
            // Git says the same words and the same counts for it.
            try it.write(Data([0, 3]), to: "binary")
            let other = try await fingerprints(it)
            #expect(other["binary"] != edited["binary"] && other["text"] == edited["text"])

            try await it.git("commit", "-q", "-m", "Text", "text")
            #expect(try await fingerprints(it) == other)
        }
    }

    /// Hostile settings for a program that reads a diff.
    @Test(.timeLimit(.minutes(1))) func theSettingsOfTheUserChangeNothing() async throws {
        try await withRepository { it in
            try it.write("a\n\nb\nc\nd\ne\nf\ng\nh\n\ni\n", to: "été")
            try it.write(lines("moved"), to: "moved")
            try it.write("same\n", to: "only touched")
            try await it.commit("Files")
            try await it.git("switch", "-q", "-c", "feature")
            try it.write("a\n\nB\nc\nd\ne\nf\ng\nH\n\ni\n", to: "été")
            try await it.commit("Change")
            try it.move("moved", to: "there")
            func said() async throws -> [String] {
                let changes = try await it.changes()
                let commit = try #require(changes.commits.first)
                let ofCommit = try await BranchChanges.files(
                    of: commit.id, in: it.main, environment: it.environment)
                return ["\(changes.base)", "\(changes.commits)"]
                    + (changes.files + ofCommit).map {
                        "\($0.path) \($0.oldPath ?? "") \($0.status) \($0.added ?? -1) \($0.removed ?? -1) "
                            + "\($0.patch(limit: .max))"
                    }
            }
            let before = try await said()
            // It would put the last file first.
            let order = it.folder + "/order"
            try it.write("été\n", to: "order", in: it.folder)
            for (name, value) in [
                ("diff.noprefix", "true"), ("diff.mnemonicPrefix", "true"), ("color.ui", "always"),
                ("diff.external", "/usr/bin/false"), ("diff.renames", "false"), ("diff.context", "0"),
                ("diff.interHunkContext", "20"), ("diff.suppressBlankEmpty", "true"), ("core.quotePath", "true"),
                ("log.showSignature", "true"), ("diff.autoRefreshIndex", "false"), ("diff.relative", "true"),
                ("diff.submodule", "log"), ("diff.orderFile", order),
            ] {
                try await it.git("config", name, value)
            }
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSinceNow: -100)], ofItemAtPath: it.main + "/only touched")
            #expect(try await said() == before)
        }
    }

    /// The name with a ":" and a quote is for the list of object folders that git is given.
    @Test(.timeLimit(.minutes(1))) func theIndexAndTheObjectsAreNotWritten() async throws {
        try await withRepository(named: "we:b \"1\"") { it in
            try it.write("one\n", to: "file")
            try it.write("one\n", to: "touched")
            try await it.commit("Files")
            func touch() throws {
                try FileManager.default.setAttributes(
                    [.modificationDate: Date(timeIntervalSinceNow: -100)], ofItemAtPath: it.main + "/touched")
            }
            // Nothing new: only a file that git has to read again.
            try touch()
            var before = try it.untouchable()
            #expect(try await it.changes().files.isEmpty)
            #expect(try it.untouchable() == before)
            // The test proves nothing unless a plain diff would have written the index.
            try await it.git("diff", "HEAD")
            #expect(try it.untouchable() != before)

            try it.write("", to: "empty")
            try it.write("new\n", to: "new")
            try await it.git("switch", "-q", "-c", "other")
            try it.write("theirs\n", to: "file")
            try await it.git("commit", "-q", "-m", "Theirs", "file")
            try await it.git("switch", "-q", "main")
            try it.write("ours\n", to: "file")
            try await it.git("commit", "-q", "-m", "Ours", "file")
            try await it.git("merge", "other", fails: true)
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSinceNow: -200)], ofItemAtPath: it.main + "/touched")
            before = try it.untouchable()
            let changes = try await it.changes()
            #expect(statuses(changes) == ["file": .modified, "empty": .added, "new": .added])
            let commit = try #require(try await it.git("log", "-1", "--format=%H").split(separator: "\n").first)
            _ = try await BranchChanges.files(of: String(commit), in: it.main, environment: it.environment)
            #expect(try it.untouchable() == before)
        }
    }

    /// Git reads a file again when the index is not newer than it. A copy of the index with a later date would hide
    /// this change, made at the same second and without a change of size.
    @Test(.timeLimit(.minutes(1))) func seesAChangeAsOldAsTheIndex() async throws {
        try await withRepository { it in
            try await it.git("config", "core.trustctime", "false")
            try await it.git("config", "core.checkStat", "minimal")
            let date = Date(timeIntervalSince1970: 1_600_000_000)
            func write(_ text: String) throws {
                try text.write(toFile: it.main + "/file", atomically: false, encoding: .utf8)
                try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: it.main + "/file")
            }
            try write("one\n")
            try await it.commit("First")
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: it.main + "/.git/index")
            try write("two\n")
            #expect(statuses(try await it.changes()) == ["file": .modified])
        }
    }

    /// A repository inside and a file that cannot be read are not files that git can show.
    @Test(.timeLimit(.minutes(1))) func whatGitCannotAddIsLeftOut() async throws {
        try await withRepository { it in
            try await it.commit("Start")
            try await it.git("init", "-q", it.main + "/inner")
            try it.write("x\n", to: "inner/own")
            try it.write("x\n", to: "secret")
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: it.main + "/secret")
            try it.write("x\n", to: "kept")
            #expect(statuses(try await it.changes()) == ["kept": .added])
        }
    }

    @Test(.timeLimit(.minutes(1))) func theBaseIsTheMainBranchOfOrigin() async throws {
        try await withRepository { it in
            try it.write("one\n", to: "file")
            try await it.commit("First")
            let clone = it.folder + "/clone"
            try await it.git("clone", "-q", it.main, clone)
            let start = try await it.git("rev-parse", "HEAD")
            // On main, what is not pushed.
            try it.write("x\n", to: "local", in: clone)
            try await it.commit("Local", in: clone)
            var changes = try await it.changes(in: clone)
            #expect(changes.base.name == "origin/main")
            #expect(changes.base.commit == start)
            #expect(statuses(changes) == ["local": .added])
            // On a branch of its own, after origin moved on.
            try await it.git("switch", "-q", "-c", "feature", in: clone)
            try it.write("later\n", to: "later")
            try await it.commit("Later")
            try await it.git("fetch", "-q", in: clone)
            changes = try await it.changes(in: clone)
            #expect(changes.base.name == "origin/main")
            #expect(changes.base.commit == start)
            #expect(changes.commits.map(\.subject) == ["Local"])
            #expect(statuses(changes) == ["local": .added])
        }
    }

    @Test(.timeLimit(.minutes(1))) func withoutOriginTheBaseIsTheBranchItLeft() async throws {
        try await withRepository { it in
            try it.write("one\n", to: "file")
            try await it.commit("First")
            let start = try await it.git("rev-parse", "HEAD")
            // On main itself, only what is not committed.
            try it.write("two\n", to: "file")
            var changes = try await it.changes()
            #expect(changes.base == BranchChanges.Base(name: "HEAD", commit: start))
            #expect(changes.commits.isEmpty)
            #expect(statuses(changes) == ["file": .modified])
            try await it.git("checkout", "-q", "file")

            // In a linked worktree.
            let other = it.folder + "/other"
            try await it.git("worktree", "add", "-q", "-b", "other", other)
            try it.write("x\n", to: "theirs", in: other)
            try await it.commit("Other", in: other)
            changes = try await it.changes(in: other)
            #expect(changes.base == BranchChanges.Base(name: "main", commit: start))
            #expect(statuses(changes) == ["theirs": .added])

            // On a branch in the main worktree, after main moved on in another one.
            try await it.git("switch", "-q", "-c", "feature")
            try it.write("x\n", to: "sub/mine")
            try await it.commit("Mine")
            try await it.git("worktree", "add", "-q", it.folder + "/ahead", "main")
            try it.write("x\n", to: "moved on", in: it.folder + "/ahead")
            try await it.commit("Moved on", in: it.folder + "/ahead")
            changes = try await it.changes()
            #expect(changes.base == BranchChanges.Base(name: "main", commit: start))
            #expect(changes.commits.map(\.subject) == ["Mine"])
            #expect(statuses(changes) == ["sub/mine": .added])
            // Asked from a folder of the repository.
            #expect(try await it.changes(in: it.main + "/sub") == changes)

            // Without a branch.
            try await it.git("switch", "-q", "--detach")
            changes = try await it.changes()
            #expect(changes.base == BranchChanges.Base(name: "main", commit: start))
            #expect(statuses(changes) == ["sub/mine": .added])
        }
    }

    @Test(.timeLimit(.minutes(1))) func beforeTheFirstCommitAllIsNew() async throws {
        try await withRepository { it in
            var changes = try await it.changes()
            #expect(changes.base.name == "HEAD")
            #expect(changes.files.isEmpty)
            try it.write("x\n", to: "staged")
            try await it.git("add", "staged")
            try it.write("x\ny\n", to: "untracked")
            changes = try await it.changes()
            #expect(changes.commits.isEmpty)
            #expect(statuses(changes) == ["staged": .added, "untracked": .added])
            #expect(changes.files.map(\.added) == [1, 2])
        }
    }

    @Test(.timeLimit(.minutes(1))) func withoutACommonAncestorTheBaseIsTheBranch() async throws {
        try await withRepository { it in
            try it.write("one\n", to: "file")
            try await it.commit("First")
            let start = try await it.git("rev-parse", "HEAD")
            try await it.git("switch", "-q", "--orphan", "alone")
            try it.write("x\n", to: "own")
            try await it.commit("Alone")
            let changes = try await it.changes()
            #expect(changes.base == BranchChanges.Base(name: "main", commit: start))
            #expect(changes.commits.map(\.subject) == ["Alone"])
            #expect(statuses(changes) == ["file": .deleted, "own": .added])
        }
    }

    @Test(.timeLimit(.minutes(1))) func saysNothingOutsideGit() async throws {
        try await withRepository { it in
            let changes = try await BranchChanges.read(in: it.folder, environment: it.environment)
            #expect(changes == nil)
        }
    }

    @Test(.timeLimit(.minutes(1))) func showsWhatIsInConflict() async throws {
        try await withRepository { it in
            // "both" is ignored although git follows it.
            try it.write("both\n", to: ".gitignore")
            for name in ["both", "gone here", "gone there"] { try it.write(lines(name), to: name) }
            try await it.git("add", "-f", "both")
            try await it.commit("Files")
            try await it.git("switch", "-q", "-c", "other")
            try it.write(lines("both") + "theirs\n", to: "both")
            try it.write(lines("gone here") + "theirs\n", to: "gone here")
            try it.remove("gone there")
            try await it.commit("Theirs")
            try await it.git("switch", "-q", "-c", "feature", "main")
            try it.write(lines("both") + "ours\n", to: "both")
            try it.remove("gone here")
            try it.write(lines("gone there") + "ours\n", to: "gone there")
            try await it.commit("Ours")
            try await it.git("merge", "other", fails: true)

            let changes = try await it.changes()
            #expect(statuses(changes) == ["both": .modified, "gone here": .modified, "gone there": .modified])
            let both = try #require(changes.files.first { $0.path == "both" })
            let added = both.patch(limit: .max).hunks.flatMap(\.lines).filter { $0.kind == .added }.map(\.text)
            #expect(added == ["<<<<<<< HEAD", "ours", "=======", "theirs", ">>>>>>> other"])
        }
    }

    @Test(.timeLimit(.minutes(1))) func aSubmoduleInConflictShowsItsCommit() async throws {
        try await withRepository { it in
            let inner = it.main + "/inner"
            try await it.git("init", "-q", "-b", "main", inner)
            try await it.commit("One", in: inner)
            try await it.git("add", "inner")
            try await it.git("commit", "-q", "-m", "Inner")
            for branch in ["other", "feature"] {
                try await it.git("switch", "-q", "-c", branch, "main", in: inner)
                try await it.commit(branch, in: inner)
                try await it.git("switch", "-q", "-c", branch, "main")
                try await it.git("commit", "-q", "-a", "-m", branch)
            }
            try await it.git("merge", "other", fails: true)
            #expect(try await it.changes().statuses.files["inner"] == .conflicted)
            #expect(statuses(try await it.changes()) == ["inner": .modified])
        }
    }

    /// A change that two ways to compare show differently.
    @Test(.timeLimit(.minutes(1))) func aCommitIsComparedAsTheUserAskedGit() async throws {
        try await withRepository { it in
            try it.write("a\nb\nc\na\nb\nb\na\n", to: "file")
            try await it.commit("First")
            try it.write("c\nb\na\nb\na\nc\n", to: "file")
            try await it.commit("Second")
            let second = try await it.git("rev-parse", "HEAD")
            func plain() async throws -> [String] { hunkLines(try await it.said(["diff", "HEAD~", "HEAD"])) }
            let usual = try await plain()
            try await it.git("config", "diff.algorithm", "histogram")
            let asked = try await plain()
            #expect(asked != usual)
            let files = try await BranchChanges.files(of: second, in: it.main, environment: it.environment)
            #expect(files.flatMap { written($0.patch(limit: .max)) } == asked)
        }
    }

    @Test(.timeLimit(.minutes(1))) func saysEachCommitAndWhatItChanges() async throws {
        try await withRepository { it in
            try it.write("one\n", to: "file")
            try await it.commit("First")
            let first = try await it.git("rev-parse", "HEAD")
            try await it.git("switch", "-q", "-c", "feature")
            try it.write("one\ntwo\n", to: "file")
            try await it.git(
                "commit", "-q", "-a", "-m", "Second: été \"here\"", "--author=Ada L <ada@example.com>",
                "--date=@1000000000 +0000")
            try await it.git("switch", "-q", "main")
            try it.write("x\n", to: "from main")
            try await it.commit("On main")
            try await it.git("switch", "-q", "feature")
            try await it.git("merge", "-q", "--no-ff", "-m", "Merge main", "main")

            let changes = try await it.changes()
            #expect(changes.commits.map(\.subject) == ["Merge main", "Second: été \"here\""])
            let merge = try #require(changes.commits.first)
            let second = try #require(changes.commits.last)
            let head = try await it.git("rev-parse", "HEAD")
            #expect(merge.id == head)
            #expect(merge.author == "Test")
            #expect(second.author == "Ada L")
            #expect(second.date == Date(timeIntervalSince1970: 1_000_000_000))
            func files(of commit: String) async throws -> [ChangedFile] {
                try await BranchChanges.files(of: commit, in: it.main, environment: it.environment)
            }
            // Against its first parent: what main brought.
            #expect(try await files(of: merge.id).map(\.path) == ["from main"])
            let changed = try await files(of: second.id)
            #expect(changed.map(\.path) == ["file"])
            #expect(changed.first.map { written($0.patch(limit: .max)) } == ["@@ -1 +1,2 @@", " one", "+two"])
            // The first of all has no parent.
            #expect(try await files(of: first).map(\.status) == [.added])
        }
    }
}
