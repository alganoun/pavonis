import Foundation

/// The branch that a folder is on and where its repository comes from, read from git's own files: no program runs, and
/// git does not have to be installed.
public struct GitBranch: Equatable, Sendable {
    public let name: String
    /// The address of the remote `origin`. Nil without one.
    public let origin: String?

    /// The branch, then each new one until the stream is dropped. Nil outside a git folder.
    public static func changes(in folder: String) -> AsyncStream<GitBranch?> {
        // Only the last one counts for a reader that is late.
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let follower = Follower(folder) { continuation.yield($0) }
            continuation.onTermination = { _ in follower.stop() }
            follower.start()
        }
    }

    /// The top of the worktree that holds the folder, and where git keeps its HEAD and its index: `.git` in it or above
    /// it, or where that file points, in a worktree or a submodule. No program runs. Nil outside git.
    public static func worktree(holding folder: String) -> (top: String, gitDirectory: String)? {
        var folder = URL(filePath: folder, directoryHint: .isDirectory).standardizedFileURL
        while true {
            let git = folder.appending(path: ".git", directoryHint: .notDirectory)
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: git.path, isDirectory: &isDirectory) {
                // Without the "/" that a folder path ends with.
                let top = (folder.path as NSString).standardizingPath
                if isDirectory.boolValue { return (top, git.path) }
                guard let link = try? String(contentsOf: git, encoding: .utf8), link.hasPrefix("gitdir: ") else {
                    return nil
                }
                let path = link.dropFirst("gitdir: ".count).trimmingCharacters(in: .newlines)
                return (top, URL(filePath: path, relativeTo: folder).standardizedFileURL.path)
            }
            guard folder.path != "/" else { return nil }
            folder.deleteLastPathComponent()
        }
    }

    /// Where git keeps the HEAD of the folder.
    static func directory(of folder: String) -> String? { worktree(holding: folder)?.gitDirectory }

    /// Where git keeps what the worktrees of a repository share, such as its config. A worktree says where.
    static func commonDirectory(of git: String) -> String {
        guard let link = try? String(contentsOfFile: git + "/commondir", encoding: .utf8) else { return git }
        let path = link.trimmingCharacters(in: .newlines)
        return URL(filePath: path, relativeTo: URL(filePath: git, directoryHint: .isDirectory)).standardizedFileURL.path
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

    /// The `url` of `[remote "origin"]` in a config file. The first one wins, as git fetches from it.
    static func origin(config: String) -> String? {
        var isOrigin = false
        for line in config.split(whereSeparator: \.isNewline) {
            var rest = line.drop(while: \.isWhitespace)
            // A header may have a key after it, on its line. The name between quotes keeps its case.
            if let header = rest.prefixMatch(of: /\[\s*([^\]\s"]+)(?:\s+"((?:\\.|[^"\\])*)")?\s*\]/) {
                isOrigin = header.1.lowercased() == "remote" && header.2 == "origin"
                rest = rest[header.range.upperBound...].drop(while: \.isWhitespace)
            }
            if isOrigin, let key = rest.prefixMatch(of: /url\s*=/.ignoresCase()) {
                return value(rest[key.range.upperBound...])
            }
        }
        return nil
    }

    /// As written in a config file: quotes keep the marks of a comment, a backslash the next character. Nil for one
    /// that goes on on the next line, so that half an address is never taken for one.
    private static func value(_ text: Substring) -> String? {
        var value = ""
        var (isQuoted, isEscaped) = (false, false)
        for character in text {
            if isEscaped {
                value.append(character)
                isEscaped = false
            } else if character == "\\" {
                isEscaped = true
            } else if character == "\"" {
                isQuoted.toggle()
            } else if !isQuoted, character == "#" || character == ";" {
                break
            } else {
                value.append(character)
            }
        }
        return isEscaped ? nil : value.trimmingCharacters(in: .whitespaces)
    }
}

/// Watches git's own directory, where each change of HEAD is a rename, and in a worktree the common one, where the
/// config is. The folder itself while it has no git. Everything happens on `queue`.
private final class Follower: @unchecked Sendable {
    private let folder: String
    private let report: @Sendable (GitBranch?) -> Void
    private let queue = DispatchQueue(label: "pavonis.git.branch", qos: .utility)
    private var watched: [String: any DispatchSourceFileSystemObject] = [:]
    /// Nil until the first report.
    private var last: GitBranch??

    init(_ folder: String, report: @escaping @Sendable (GitBranch?) -> Void) {
        (self.folder, self.report) = (folder, report)
    }

    func start() { queue.async { self.refresh() } }
    func stop() { queue.async { self.watch([]) } }

    private func refresh() {
        var git: String?
        var common: String?
        // Again after each new watch: what changed just before it started is not told.
        repeat {
            git = GitBranch.directory(of: folder)
            common = git.map(GitBranch.commonDirectory)
        } while watch(Set([git ?? folder, common].compactMap(\.self)))
        let head = git.flatMap { try? String(contentsOfFile: $0 + "/HEAD", encoding: .utf8) }
        let branch = head.flatMap(GitBranch.name).map { name in
            let config = common.flatMap { try? String(contentsOfFile: $0 + "/config", encoding: .utf8) }
            return GitBranch(name: name, origin: config.flatMap(GitBranch.origin))
        }
        guard last != .some(branch) else { return }
        last = .some(branch)
        report(branch)
    }

    /// Watches these directories and no other. Whether a new watch started.
    @discardableResult
    private func watch(_ paths: Set<String>) -> Bool {
        for path in watched.keys where !paths.contains(path) { unwatch(path) }
        var isNew = false
        for path in paths where watched[path] == nil {
            let file = open(path, O_EVTONLY | O_CLOEXEC)
            guard file >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: file, eventMask: [.write, .delete, .rename, .revoke], queue: queue)
            source.setCancelHandler { close(file) }
            source.setEventHandler { [weak self, unowned source] in
                // Another directory may take the same path.
                if !source.data.isDisjoint(with: [.delete, .rename, .revoke]) { self?.unwatch(path) }
                self?.refresh()
            }
            watched[path] = source
            source.activate()
            isNew = true
        }
        return isNew
    }

    private func unwatch(_ path: String) { watched.removeValue(forKey: path)?.cancel() }
}
