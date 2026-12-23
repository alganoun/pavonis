import Foundation
import Programs

/// Why git did not do what was asked. All but `stayed` leave the repository and the folders as they were.
public enum GitProblem: Error, Equatable {
    /// The PATH leads to none.
    case noGit
    case notARepository(String)
    /// Not a full path, or the main worktree, which is never removed.
    case badFolder(String)
    case badBranch(String)
    case branchExists(String)
    case folderExists(String, hasWork: Bool)
    case unknownStart(String)
    /// Removing it would lose what it holds.
    case holdsWork(String)
    /// Made, then not removed.
    case stayed(folder: String, branch: String, reason: String)
    /// Git's own words.
    case refused(String)
}

/// A folder with a branch of its own.
public struct Worktree: Equatable, Sendable {
    public let folder: String
    public let branch: String
    /// What the branch started from.
    public let commit: String
}

/// A git repository, asked through the `git` of the user's PATH. Nothing here forces its hand.
public struct Repository: Sendable {
    /// What removing a worktree would lose.
    public enum State: Equatable, Sendable { case gone, clean, hasWork }

    /// Its main worktree.
    public let folder: String
    /// The folder it was found from.
    private let found: String
    private let git: Git

    public init(containing folder: String, environment: [String: String]) async throws {
        let git = Git(environment)
        let list = try await git.ask(folder, ["worktree", "list", "--porcelain", "-z"])
        guard list.status == 0, let main = Self.worktrees(list.output).first else {
            // A repository that git will not read is not said to be none.
            throw GitBranch.directory(of: folder) == nil
                ? GitProblem.notARepository(folder) : GitProblem.refused(Git.words(list))
        }
        var path = main.folder
        // For a submodule, git lists its own folder, not the one with the files. Asked from there, it says which
        // one. A repository kept apart from its files does not, so the folder we came from says it.
        if !main.isBare, !Self.exists(path + "/.git") {
            for place in [main.folder, folder] {
                let top = try await git.ask(place, ["rev-parse", "--show-toplevel"])
                guard top.status == 0 else { continue }
                path = top.output.trimmingCharacters(in: .newlines)
                break
            }
        }
        (self.folder, found, self.git) = (path, folder, git)
    }

    /// What a new branch starts from: the main branch of `origin`, else the branch of the main worktree. Nothing is
    /// fetched.
    public func startingPoint() async throws -> String {
        for reference in ["refs/remotes/origin/HEAD", "HEAD"] {
            let answer = try await git.ask(folder, ["symbolic-ref", "--quiet", reference])
            let target = answer.output.trimmingCharacters(in: .newlines)
            guard answer.status == 0, try await commit(target) != nil else { continue }
            for prefix in ["refs/remotes/", "refs/heads/"] where target.hasPrefix(prefix) {
                return String(target.dropFirst(prefix.count))
            }
        }
        return "HEAD"
    }

    /// What the changes of the folder it was found from are counted from: `startingPoint()`, but not the branch that
    /// the folder is on, as it cannot have left itself. "HEAD" when there is no other.
    public func baseBranch() async throws -> String {
        let head = try await git.ask(found, ["symbolic-ref", "--quiet", "HEAD"])
        let own = head.output.trimmingCharacters(in: .newlines)
        let start = try await startingPoint()
        if start != "HEAD", "refs/heads/" + start != own { return start }
        for name in ["origin/main", "origin/master", "main", "master"] {
            let reference = (name.hasPrefix("origin/") ? "refs/remotes/" : "refs/heads/") + name
            if reference != own, try await commit(reference) != nil { return name }
        }
        return "HEAD"
    }

    /// Whether the folder that the repository was found from holds what is not committed.
    public func hasChanges() async throws -> Bool {
        // A bare repository has no files.
        let inside = try await git.ask(found, ["rev-parse", "--is-inside-work-tree"])
        guard inside.output.hasPrefix("true") else { return false }
        return try await git.hasChanges(found)
    }

    /// The branch and the folder as given, or the first with `-2`, `-3`... on both, that are not taken.
    public func free(branch: String, folder: String) async throws -> (branch: String, folder: String) {
        let taken = try await branches()
        var number = 1
        while true {
            let suffix = number == 1 ? "" : "-\(number)"
            let (name, path) = (branch + suffix, folder + suffix)
            if !taken.contains(name.lowercased()), !Self.exists(path) { return (name, path) }
            number += 1
        }
    }

    /// Makes a folder on a new branch. Everything is checked before anything is changed.
    public func addWorktree(at path: String, branch: String, from start: String) async throws -> Worktree {
        guard path.hasPrefix("/") else { throw GitProblem.badFolder(path) }
        let checked = try await git.ask(folder, ["check-ref-format", "--branch", branch])
        // It answers with another name for what only points at a branch, such as `@{-1}`.
        guard checked.status == 0, checked.output.trimmingCharacters(in: .newlines) == branch else {
            throw GitProblem.badBranch(branch)
        }
        guard try await !branches().contains(branch.lowercased()) else { throw GitProblem.branchExists(branch) }
        if Self.exists(path) {
            let state = try? await Self.state(of: path, environment: git.environment)
            throw GitProblem.folderExists(path, hasWork: state == .hasWork)
        }
        guard let commit = try await commit(start) else { throw GitProblem.unknownStart(start) }

        let made = Worktree(folder: path, branch: branch, commit: commit)
        let added = try await git.ask(
            folder, ["worktree", "add", "--quiet", "--no-track", "-b", branch, "--", path, commit])
        guard added.status != 0 else { return made }
        // It may have made the branch, and even the folder, before it failed, as with a `post-checkout` hook. A folder
        // that is not on this branch is someone else's.
        let list = try await git.run(folder, ["worktree", "list", "--porcelain", "-z"])
        let isMade = Self.worktrees(list).contains { Self.isSame($0.folder, path) && $0.branch == branch }
        if isMade || !Self.exists(path) { try await undo(made) } else { try await delete(made) }
        throw GitProblem.refused(Git.words(added))
    }

    /// Takes back a worktree that nothing has worked in.
    public func undo(_ worktree: Worktree) async throws {
        if Self.exists(worktree.folder) {
            let removed = try await remove(worktree.folder)
            guard removed.status == 0 else {
                throw GitProblem.stayed(folder: worktree.folder, branch: worktree.branch, reason: Git.words(removed))
            }
        }
        try await delete(worktree)
    }

    public static func state(of folder: String, environment: [String: String]) async throws -> State {
        guard exists(folder) else { return .gone }
        // Else git would answer for a repository around it.
        guard exists(folder + "/.git") else { throw GitProblem.notARepository(folder) }
        let git = Git(environment)
        if try await git.hasChanges(folder) { return .hasWork }
        // Without a branch, a commit that no reference keeps is lost with the folder.
        guard try await git.ask(folder, ["symbolic-ref", "--quiet", "HEAD"]).status != 0 else { return .clean }
        let keeping = try await git.run(folder, ["for-each-ref", "--count=1", "--contains", "HEAD"])
        return keeping.isEmpty ? .hasWork : .clean
    }

    /// Removes a folder that holds no work. Its branch stays, so its commits are safe.
    public func removeWorktree(_ path: String) async throws {
        switch try await Self.state(of: path, environment: git.environment) {
        case .gone: return
        case .hasWork: throw GitProblem.holdsWork(path)
        case .clean: break
        }
        // Only the main worktree has the directory that all of them share as its own.
        let directories = try await git.run(path, ["rev-parse", "--git-dir", "--git-common-dir"])
        guard Set(directories.split(whereSeparator: \.isNewline)).count == 2 else { throw GitProblem.badFolder(path) }
        let removed = try await remove(path)
        guard removed.status == 0 else { throw GitProblem.refused(Git.words(removed)) }
    }

    /// Never forced: git refuses a folder with work. Untracked files count, whatever the config says.
    private func remove(_ path: String) async throws -> Git.Answer {
        try await git.ask(folder, ["-c", "status.showUntrackedFiles=all", "worktree", "remove", "--", path])
    }

    /// Only where it was made: a branch that has moved holds commits.
    private func delete(_ worktree: Worktree) async throws {
        _ = try await git.ask(folder, ["update-ref", "-d", "refs/heads/\(worktree.branch)", worktree.commit])
    }

    /// Nil for what names no commit.
    private func commit(_ name: String) async throws -> String? {
        let answer = try await git.ask(
            folder, ["rev-parse", "--verify", "--quiet", "--end-of-options", "\(name)^{commit}"])
        return answer.status == 0 ? answer.output.trimmingCharacters(in: .newlines) : nil
    }

    /// The names of the branches, here and on the remotes, in small letters: the disk of a Mac takes no notice of case.
    private func branches() async throws -> Set<String> {
        let remotes = try await git.run(folder, ["remote"]).split(whereSeparator: \.isNewline)
        let prefixes = ["refs/heads/"] + remotes.map { "refs/remotes/\($0)/" }
        let references = try await git.run(
            folder, ["for-each-ref", "--format=%(refname)", "refs/heads", "refs/remotes"])
        return Set(
            references.split(whereSeparator: \.isNewline).flatMap { reference in
                prefixes.filter { reference.hasPrefix($0) }.map { reference.dropFirst($0.count).lowercased() }
            })
    }

    /// What `worktree list --porcelain -z` says, the main worktree first.
    private static func worktrees(_ list: String) -> [(folder: String, branch: String?, isBare: Bool)] {
        var found: [(folder: String, branch: String?, isBare: Bool)] = []
        for field in list.split(separator: "\0") {
            if field.hasPrefix("worktree ") {
                found.append((String(field.dropFirst("worktree ".count)), nil, false))
            } else if field.hasPrefix("branch refs/heads/"), !found.isEmpty {
                found[found.count - 1].branch = String(field.dropFirst("branch refs/heads/".count))
            } else if field == "bare", !found.isEmpty {
                found[found.count - 1].isBare = true
            }
        }
        return found
    }

    /// Also for a link that leads nowhere.
    private static func exists(_ path: String) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: path)) != nil
    }

    private static func isSame(_ one: String, _ other: String) -> Bool {
        URL(filePath: one).resolvingSymlinksInPath().path == URL(filePath: other).resolvingSymlinksInPath().path
    }
}

/// The `git` command, as the user's terminal would run it.
struct Git: Sendable {
    typealias Answer = (status: Int32, output: String, errors: String)

    let environment: [String: String]

    init(_ variables: [String: String]) {
        // Empty when the user's shell did not answer.
        var environment = variables.isEmpty ? ProcessInfo.processInfo.environment : variables
        // They would make git work on another repository than the folder's.
        for name in ["GIT_DIR", "GIT_WORK_TREE", "GIT_COMMON_DIR", "GIT_INDEX_FILE"] { environment[name] = nil }
        // Nobody could answer it.
        environment["GIT_TERMINAL_PROMPT"] = "0"
        self.environment = environment
    }

    /// Throws only when git cannot run: what it answers is the caller's to judge.
    func ask(_ folder: String, _ arguments: [String], adding variables: [String: String] = [:]) async throws -> Answer {
        let answer = try await answer(folder, arguments, variables)
        return (answer.status, String(decoding: answer.output, as: UTF8.self), answer.errors)
    }

    /// The answer of a command that must succeed.
    func run(_ folder: String, _ arguments: [String], adding variables: [String: String] = [:]) async throws -> String {
        String(decoding: try await data(folder, arguments, adding: variables), as: UTF8.self)
    }

    /// The same as bytes, for an answer that is long or that is not all UTF-8.
    func data(_ folder: String, _ arguments: [String], adding variables: [String: String] = [:]) async throws -> Data {
        let answer = try await answer(folder, arguments, variables)
        guard answer.status == 0 else {
            let output = String(decoding: answer.output.suffix(600), as: UTF8.self)
            throw GitProblem.refused(Self.words((answer.status, output, answer.errors)))
        }
        return answer.output
    }

    private func answer(
        _ folder: String, _ arguments: [String], _ variables: [String: String]
    ) async throws -> (status: Int32, output: Data, errors: String) {
        let answer = try await bytes(
            of: "/usr/bin/env", ["git", "-C", folder] + arguments,
            environment.merging(variables) { _, added in added }, folder: "/", timeout: .seconds(300))
        // Not the status alone: a hook that lacks a command ends the same way.
        guard answer.status != 127 || !answer.errors.hasPrefix("env: git:") else { throw GitProblem.noGit }
        return answer
    }

    /// Changes, staged or not, and untracked files. Without the lock that another git of the user may want.
    func hasChanges(_ folder: String) async throws -> Bool {
        let status = try await run(
            folder,
            [
                "--no-optional-locks", "-c", "status.showUntrackedFiles=all", "status", "--porcelain",
                "--ignore-submodules=none",
            ])
        return !status.isEmpty
    }

    static func words(_ answer: Answer) -> String {
        let said = (answer.errors.isEmpty ? answer.output : answer.errors)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return said.isEmpty ? "git : code \(answer.status)" : String(said.suffix(600))
    }
}
