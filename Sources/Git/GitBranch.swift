import Foundation

/// The branch that a folder is on, read from git's own files: no program runs, and git does not have to be installed.
public enum GitBranch {
    /// The branch, then each new one until the stream is dropped. Nil outside a git folder.
    public static func changes(in folder: String) -> AsyncStream<String?> {
        // Only the last one counts for a reader that is late.
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let follower = Follower(folder) { continuation.yield($0) }
            continuation.onTermination = { _ in follower.stop() }
            follower.start()
        }
    }

    /// Where git keeps the HEAD of the folder: `.git` in it or above it, or where that file points, in a worktree or a
    /// submodule.
    static func directory(of folder: String) -> String? {
        var folder = URL(filePath: folder, directoryHint: .isDirectory).standardizedFileURL
        while true {
            let git = folder.appending(path: ".git", directoryHint: .notDirectory)
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: git.path, isDirectory: &isDirectory) {
                if isDirectory.boolValue { return git.path }
                guard let link = try? String(contentsOf: git, encoding: .utf8), link.hasPrefix("gitdir: ") else {
                    return nil
                }
                let path = link.dropFirst("gitdir: ".count).trimmingCharacters(in: .newlines)
                return URL(filePath: path, relativeTo: folder).standardizedFileURL.path
            }
            guard folder.path != "/" else { return nil }
            folder.deleteLastPathComponent()
        }
    }

    /// Without a branch, the start of the commit, as git shows it.
    static func name(head: String) -> String? {
        let head = head.trimmingCharacters(in: .newlines)
        let branches = "ref: refs/heads/"
        if head.hasPrefix(branches) {
            let name = String(head.dropFirst(branches.count))
            // What git writes when it keeps its references in another format, "reftable".
            return name == ".invalid" ? nil : name
        }
        return head.count >= 40 && head.allSatisfy(\.isHexDigit) ? String(head.prefix(7)) : nil
    }
}

/// Watches one directory: git's own, where each change of HEAD is a rename, or the folder while it has no git.
/// Everything happens on `queue`.
private final class Follower: @unchecked Sendable {
    private let folder: String
    private let report: @Sendable (String?) -> Void
    private let queue = DispatchQueue(label: "pavonis.git.branch", qos: .utility)
    private var watched: (path: String, source: any DispatchSourceFileSystemObject)?
    /// Nil until the first report.
    private var last: String??

    init(_ folder: String, report: @escaping @Sendable (String?) -> Void) {
        (self.folder, self.report) = (folder, report)
    }

    func start() { queue.async { self.refresh() } }
    func stop() { queue.async { self.unwatch() } }

    private func refresh() {
        var git: String?
        // Again after each new watch: what changed just before it started is not told.
        repeat { git = GitBranch.directory(of: folder) } while watch(git ?? folder)
        let head = git.flatMap { try? String(contentsOfFile: $0 + "/HEAD", encoding: .utf8) }
        let branch = head.flatMap(GitBranch.name)
        guard last != .some(branch) else { return }
        last = .some(branch)
        report(branch)
    }

    /// Whether a new watch started.
    private func watch(_ path: String) -> Bool {
        guard watched?.path != path else { return false }
        unwatch()
        let file = open(path, O_EVTONLY | O_CLOEXEC)
        guard file >= 0 else { return false }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: file, eventMask: [.write, .delete, .rename, .revoke], queue: queue)
        source.setCancelHandler { close(file) }
        source.setEventHandler { [weak self, unowned source] in
            // Another directory may take the same path.
            if !source.data.isDisjoint(with: [.delete, .rename, .revoke]) { self?.unwatch() }
            self?.refresh()
        }
        watched = (path, source)
        source.activate()
        return true
    }

    private func unwatch() {
        watched?.source.cancel()
        watched = nil
    }
}
