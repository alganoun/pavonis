import Foundation

/// What git says of the files of a folder.
public struct FileStatuses: Equatable, Sendable {
    public enum Status: Sendable { case modified, added, untracked, deleted, renamed, conflicted }

    /// The top of the worktree and where its git keeps HEAD and the index, as real paths.
    public let top: String
    public let gitDirectory: String
    /// By their path from `top`.
    public let files: [String: Status]
    /// Files and whole folders, without a `/` at the end.
    public let ignored: Set<String>

    public init(top: String, gitDirectory: String, files: [String: Status], ignored: Set<String> = []) {
        (self.top, self.gitDirectory, self.files, self.ignored) = (top, gitDirectory, files, ignored)
    }

    /// Whether git ignores this path or a folder that holds it.
    public func isIgnored(_ path: String) -> Bool {
        var path = path[...]
        while !ignored.contains(String(path)) {
            guard let slash = path.lastIndex(of: "/") else { return false }
            path = path[..<slash]
        }
        return true
    }

    /// Nil outside a git repository, also when it is bare, or without git.
    public static func read(in folder: String, environment: [String: String]) async throws -> FileStatuses? {
        let git = Git(environment)
        let places: Git.Answer
        do {
            places = try await git.ask(folder, ["rev-parse", "--show-toplevel", "--absolute-git-dir"])
        } catch GitProblem.noGit {
            return nil
        }
        let lines = places.output.split(separator: "\n").map(String.init)
        guard places.status == 0, lines.count == 2 else { return nil }
        // Without the optional locks: a status that writes the index would wake the reader that follows it.
        let status = try await git.run(
            lines[0],
            [
                "--no-optional-locks", "status", "--porcelain=v1", "-z", "--untracked-files=all",
                "--ignored=matching", "--ignore-submodules=dirty",
            ])
        let (files, ignored) = parse(status)
        return FileStatuses(top: lines[0], gitDirectory: lines[1], files: files, ignored: ignored)
    }

    /// Every file that git knows or could add, by its path from `top`, without those that it ignores.
    public static func list(in top: String, environment: [String: String]) async throws -> [String] {
        let list = try await Git(environment).run(
            top, ["ls-files", "-z", "--cached", "--others", "--exclude-standard", "--deduplicate"])
        // A repository inside, that is not a submodule, comes as a folder.
        return list.utf8.split(separator: 0).map { String(Substring($0)) }.filter { !$0.hasSuffix("/") }
    }

    /// What `status --porcelain=v1 -z` says: `XY path`, and after a rename or a copy the path it had.
    private static func parse(_ status: String) -> (files: [String: Status], ignored: Set<String>) {
        var files: [String: Status] = [:]
        var ignored: Set<String> = []
        var fields = status.utf8.split(separator: 0).makeIterator()
        while let field = fields.next() {
            let codes = String(Substring(field.prefix(2)))
            var path = String(Substring(field.dropFirst(3)))
            if codes.contains("R") || codes.contains("C") { _ = fields.next() }
            if path.hasSuffix("/") { path.removeLast() }
            if codes == "!!" {
                ignored.insert(path)
            } else {
                files[path] = self.status(codes)
            }
        }
        return (files, ignored)
    }

    private static func status(_ codes: String) -> Status {
        if codes == "??" { return .untracked }
        if codes.contains("U") || codes == "DD" || codes == "AA" { return .conflicted }
        if codes.contains("D") { return .deleted }
        if codes.contains("R") { return .renamed }
        return codes.contains("A") || codes.contains("C") ? .added : .modified
    }
}
