import CryptoKit
import Foundation

/// A file that a diff changes.
public struct ChangedFile: Equatable, Sendable, Identifiable {
    public var id: String { path }
    /// From the top of the worktree.
    public let path: String
    /// What it was before, for a renamed file.
    public let oldPath: String?
    /// Modified, added, deleted or renamed. A change of type is modified.
    public let status: FileStatuses.Status
    /// The lines that git counts. Nil for a binary file.
    public let added: Int?
    public let removed: Int?
    /// Git's own bytes for this file, read only when its lines are asked for.
    let patch: Data
    /// Names what the two sides of the patch hold, so it stays the same when this content is committed.
    public let fingerprint: String

    init(path: String, oldPath: String?, status: FileStatuses.Status, added: Int?, removed: Int?, patch: Data) {
        (self.path, self.oldPath, self.status) = (path, oldPath, status)
        (self.added, self.removed, self.patch) = (added, removed, patch)
        fingerprint = Data(SHA256.hash(data: patch)).base64EncodedString()
    }

    /// One that comes from elsewhere than git on this Mac. Its lines are counted in `patch`, which holds what git writes
    /// after the names of the file.
    public init(path: String, oldPath: String?, status: FileStatuses.Status, patch text: String) {
        let patch = Data(text.utf8)
        let read = Patch(parsing: patch, limit: patch.count)
        let lines = read.hunks.flatMap(\.lines)
        self.init(
            path: path, oldPath: oldPath, status: status,
            added: read.isBinary ? nil : lines.count { $0.kind == .added },
            removed: read.isBinary ? nil : lines.count { $0.kind == .removed }, patch: patch)
    }

    /// How long its diff is.
    public var patchSize: Int { patch.count }
    /// The lines of the first `limit` bytes of its diff.
    public func patch(limit: Int) -> Patch { Patch(parsing: patch, limit: limit) }
}

/// What a folder changes since it left its base branch, committed or not, as `git diff` says it.
public struct BranchChanges: Equatable, Sendable {
    public struct Base: Equatable, Sendable {
        /// "origin/main", "main", or "HEAD".
        public let name: String
        /// Where the folder left it, which is what its files are compared with.
        public let commit: String
    }

    public struct Commit: Equatable, Sendable, Identifiable {
        /// The full hash.
        public let id: String
        public let subject: String
        public let author: String
        public let date: Date
    }

    public let statuses: FileStatuses
    public let base: Base
    /// In git's order.
    public let files: [ChangedFile]
    /// Those since the base, newest first.
    public let commits: [Commit]

    /// Nil outside a repository. Neither the index nor the objects of the repository are written.
    public static func read(in folder: String, environment: [String: String]) async throws -> BranchChanges? {
        guard let statuses = try await FileStatuses.read(in: folder, environment: environment) else { return nil }
        let git = Git(environment)
        let top = statuses.top
        let head = try await git.ask(top, ["rev-parse", "--verify", "--quiet", "HEAD^{commit}"])
        guard head.status == 0 else {
            // Without a commit, everything is new.
            let base = Base(name: "HEAD", commit: try await emptyTree(in: top, git))
            let files = try await files(since: base.commit, statuses, git)
            return BranchChanges(statuses: statuses, base: base, files: files, commits: [])
        }
        let name = try await Repository(containing: top, environment: environment).baseBranch()
        var found = try await git.ask(top, ["merge-base", name, "HEAD"]).output
        // Without a common ancestor, as after `switch --orphan`, git says none: then the base branch itself.
        if found.isEmpty { found = try await git.run(top, ["rev-parse", "--verify", "\(name)^{commit}"]) }
        let base = Base(name: name, commit: found.trimmingCharacters(in: .newlines))
        return BranchChanges(
            statuses: statuses, base: base, files: try await files(since: base.commit, statuses, git),
            commits: try await commits(since: base.commit, in: top, git))
    }

    /// What one commit changes, against its first parent.
    public static func files(of commit: String, in top: String, environment: [String: String]) async throws
        -> [ChangedFile]
    {
        let git = Git(environment)
        var parent = try await git.ask(top, ["rev-parse", "--verify", "--quiet", "--end-of-options", "\(commit)^1"])
            .output.trimmingCharacters(in: .newlines)
        if parent.isEmpty { parent = try await emptyTree(in: top, git) }
        // Not `diff-tree`, which takes no notice of settings such as `diff.algorithm`.
        let diff = try await git.data(top, ["-c", "core.quotePath=false", "diff"] + flags + [parent, commit, "--"])
        return try files(in: diff)
    }

    /// What holds nothing, to compare the first commit with. Its name depends on the kind of hashes.
    private static func emptyTree(in top: String, _ git: Git) async throws -> String {
        try await git.run(top, ["hash-object", "-t", "tree", "/dev/null"]).trimmingCharacters(in: .newlines)
    }

    /// One answer of git gives the files, their counts and their patches, so that they agree. The settings of the user
    /// that would change its shape are overruled.
    private static let flags = [
        "--raw", "--numstat", "--patch", "-z", "--no-abbrev", "--full-index", "--no-color", "--no-ext-diff",
        "--no-textconv", "--src-prefix=a/", "--dst-prefix=b/", "--find-renames", "--unified=3",
        "--inter-hunk-context=0", "--submodule=short", "--ignore-submodules=dirty", "-O/dev/null",
    ]

    /// `git diff` from a commit to the files of the worktree, on a copy of the index. It has to be a copy: `git diff`
    /// writes the index when a file was only touched, whatever `--no-optional-locks` says.
    private static func files(since commit: String, _ statuses: FileStatuses, _ git: Git) async throws -> [ChangedFile]
    {
        let manager = FileManager.default
        let scratch = manager.temporaryDirectory.appending(path: "pavonis-diff-\(UUID().uuidString)").path
        let objects = scratch + "/objects"
        try manager.createDirectory(atPath: objects, withIntermediateDirectories: true)
        defer { try? manager.removeItem(atPath: scratch) }
        let index = URL(filePath: statuses.gitDirectory + "/index").resolvingSymlinksInPath().path
        if manager.fileExists(atPath: index) { try copy(index, to: scratch + "/index") }
        let variables = ["GIT_INDEX_FILE": scratch + "/index"]

        // `git diff` leaves out what is untracked, and stops at what is in conflict.
        let untracked = statuses.files.filter { $0.value == .untracked }.map(\.key)
        let conflicted = statuses.files.filter { $0.value == .conflicted }.map(\.key)
        if !untracked.isEmpty || !conflicted.isEmpty {
            // Not even an empty blob goes to the repository.
            let shared = GitBranch.commonDirectory(of: statuses.gitDirectory) + "/objects"
            let quoted = shared.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"")
            var writing = variables
            writing["GIT_OBJECT_DIRECTORY"] = objects
            // Between quotes, as a ":" in the path would cut it in two.
            writing["GIT_ALTERNATE_OBJECT_DIRECTORIES"] = "\"\(quoted)\""
            /// Runs a command on these paths, taken as they are written.
            func write(_ command: [String], on paths: [String]) async throws {
                guard !paths.isEmpty else { return }
                let list = scratch + "/paths"
                try Data(paths.joined(separator: "\0").utf8).write(to: URL(filePath: list))
                _ = try await git.run(
                    statuses.top,
                    ["--literal-pathspecs", "-c", "core.splitIndex=false"] + command
                        + ["--sparse", "--pathspec-from-file=\(list)", "--pathspec-file-nul"],
                    adding: writing)
            }
            try await write(["rm", "--cached", "-f", "-q", "--ignore-unmatch"], on: conflicted)
            let added =
                untracked.filter { isAddable(statuses.top + "/" + $0, isConflicted: false) }
                + conflicted.filter { isAddable(statuses.top + "/" + $0, isConflicted: true) }
            // Forced for a file that was in conflict although git ignores its name.
            try await write(["add", "-f", "--intent-to-add"], on: added)
        }

        let diff = try await git.data(
            statuses.top,
            [
                "--no-optional-locks", "-c", "core.quotePath=false", "-c", "core.splitIndex=false",
                // Without it, a file that was only touched is listed as changed.
                "-c", "diff.autoRefreshIndex=true", "diff",
            ] + flags + [commit, "--"],
            adding: variables)
        return try files(in: diff)
    }

    /// The bytes of a file, with the exact date of its last change, by which git knows which files it has to read
    /// again. Not `copyItem`, which clones: macOS then says that the file changed, and whoever watches it would read
    /// the changes again, without end.
    private static func copy(_ path: String, to copy: String) throws {
        var info = stat()
        // Before the bytes: an index that is written meanwhile must not get a later date than its own.
        let found = stat(path, &info) == 0
        try Data(contentsOf: URL(filePath: path)).write(to: URL(filePath: copy))
        let times = [info.st_atimespec, info.st_mtimespec]
        if found { _ = utimensat(AT_FDCWD, copy, times, 0) }
    }

    /// Whether this is a file or a link that git can add. A folder that git calls untracked holds another repository;
    /// one that was in conflict is a submodule, which comes back with the commit it has.
    private static func isAddable(_ path: String, isConflicted: Bool) -> Bool {
        var info = stat()
        guard lstat(path, &info) == 0 else { return false }
        switch info.st_mode & S_IFMT {
        case S_IFLNK: return true
        case S_IFREG: return access(path, R_OK) == 0
        case S_IFDIR: return isConflicted && FileManager.default.fileExists(atPath: path + "/.git")
        default: return false
        }
    }

    /// What the diff commands say with `flags`: the raw entries, their counts in the same order, an empty field, then
    /// their patches. No path is taken from a patch, where it may be between quotes.
    private static func files(in diff: Data) throws -> [ChangedFile] {
        var rest = diff
        func field() -> String? {
            guard let end = rest.firstIndex(of: 0) else { return nil }
            defer { rest = rest.suffix(from: end + 1) }
            return String(decoding: rest.prefix(upTo: end), as: UTF8.self)
        }

        var entries: [(code: Character, path: String, oldPath: String?)] = []
        var next = field()
        // `:100644 100644 <hash> <hash> R087`, the path, and the new path after a rename.
        while let meta = next, meta.hasPrefix(":"), let path = field() {
            let code = meta.split(separator: " ").last?.first ?? "M"
            if code == "R", let new = field() {
                entries.append((code, new, path))
            } else {
                entries.append((code, path, nil))
            }
            next = field()
        }
        var counts: [(added: Int?, removed: Int?)] = []
        // `added`, `removed` and the path, with tabs between. After a rename the path is empty and the two follow.
        while let numbers = next, !numbers.isEmpty {
            let parts = numbers.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            guard parts.count == 3 else { break }
            if parts[2].isEmpty { _ = (field(), field()) }
            counts.append((Int(parts[0]), Int(parts[1])))
            next = field()
        }

        let starts = sections(of: rest)
        // git writes a change of type as a deletion, then a creation.
        let expected = entries.reduce(0) { $0 + ($1.code == "T" ? 2 : 1) }
        guard counts.count == entries.count, starts.count == expected else {
            throw GitProblem.refused(
                "Le diff de git ne se lit pas : \(starts.count) parties et \(counts.count) comptes pour "
                    + "\(entries.count) fichiers.")
        }
        var used = 0
        return zip(entries, counts).map { entry, count in
            let start = starts[used]
            used += entry.code == "T" ? 2 : 1
            let end = used < starts.count ? starts[used] : rest.endIndex
            let status: FileStatuses.Status =
                switch entry.code {
                case "A": .added
                case "D": .deleted
                case "R": .renamed
                default: .modified
                }
            return ChangedFile(
                path: entry.path, oldPath: entry.oldPath, status: status, added: count.added,
                removed: count.removed, patch: rest[start..<end])
        }
    }

    /// Where each `diff --git` section starts. A line of content starts with a space, "+", "-" or "\", so none is
    /// taken for one.
    private static func sections(of patch: Data) -> [Data.Index] {
        guard !patch.isEmpty else { return [] }
        let mark = Array("\ndiff --git ".utf8)
        var starts = [patch.startIndex]
        patch.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            var offset = 0
            while let found = memmem(base + offset, bytes.count - offset, mark, mark.count) {
                offset = base.distance(to: UnsafeRawPointer(found)) + 1
                starts.append(patch.startIndex + offset)
            }
        }
        return starts
    }

    private static func commits(since base: String, in top: String, _ git: Git) async throws -> [Commit] {
        let log = try await git.run(
            top,
            [
                "log", "-z", "--no-show-signature", "--no-decorate", "--encoding=UTF-8", "--date-order",
                "--format=%H%x00%an%x00%at%x00%s", "\(base)..HEAD", "--",
            ])
        // Four fields a commit: none of them can hold a NUL.
        let fields = log.utf8.split(separator: 0, omittingEmptySubsequences: false).map { String(Substring($0)) }
        return stride(from: 0, to: fields.count - 3, by: 4).map {
            Commit(
                id: fields[$0], subject: fields[$0 + 3], author: fields[$0 + 1],
                date: Date(timeIntervalSince1970: Double(fields[$0 + 2]) ?? 0))
        }
    }
}
