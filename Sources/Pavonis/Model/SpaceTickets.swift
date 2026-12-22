import Foundation
import GitLab
import HerdrCore
import Observation

/// The GitLab project of each space and its tickets, for the main thread. Files, the Keychain and the network are used
/// away from it.
@MainActor
@Observable
final class SpaceTickets {
    enum Reading: Equatable {
        /// Not read since Pavonis opened.
        case notYet
        case running, done
        case failed(GitLabProblem)
    }

    struct Entry: Equatable {
        var settings: ProjectSettings { didSet { listTickets() } }
        /// The last ones read, also when a newer reading failed.
        var tickets: Tickets? { didSet { listTickets() } }
        var reading = Reading.notYet
        /// What the user chose to see.
        fileprivate(set) var view: TicketView
        /// Made once for each reading, not each time the window draws.
        private(set) var list: TicketList?
        fileprivate var endedAt: Date?

        fileprivate init(_ settings: ProjectSettings, view: TicketView = TicketView()) {
            (self.settings, self.view) = (settings, view)
        }

        private mutating func listTickets() { list = tickets.map { TicketList($0, rules: settings.labels) } }

        /// Whether to read again without being asked. A failure is tried again sooner, but never before the server allows.
        func isDue(at now: Date) -> Bool {
            switch reading {
            case .notYet: return true
            case .running: return false
            case .failed(.tooManyRequests(let until?)) where now < until: return false
            case .failed: return now.timeIntervalSince(endedAt ?? .distantPast) >= 30
            case .done: return now.timeIntervalSince(endedAt ?? .distantPast) >= 300
            }
        }
    }

    /// By the id of the space. A space without a project has none.
    private(set) var entries: [String: Entry]
    /// Nil to keep nothing.
    private let files: GitLabFiles?
    private let tokens: any TokenStore
    private let session: URLSession
    private let now: @Sendable () -> Date
    @ObservationIgnored private var readings: [String: Task<Void, Never>] = [:]

    init(
        files: GitLabFiles? = nil, tokens: any TokenStore = KeychainTokens(),
        session: URLSession = GitLabReader.session,
        now: @escaping @Sendable () -> Date = { .now }
    ) {
        (self.files, self.tokens, self.session, self.now) = (files, tokens, session, now)
        let views = files?.views() ?? [:]
        entries = Dictionary(
            uniqueKeysWithValues: (files?.settings() ?? [:]).map { space, settings in
                (space, Entry(settings, view: views[space] ?? TicketView()))
            })
    }

    /// One folder for each core, as spaces belong to a core. It follows `HOME`, as `LastShown` does.
    static func folder(
        for endpoint: Endpoint, _ environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        URL(filePath: Endpoint.home(environment))
            .appending(path: "Library/Application Support/Pavonis/GitLab/\(endpoint.session)")
    }

    // MARK: Reading

    /// Reads the tickets of a space that is on screen, unless they have just been.
    func readIfDue(_ space: String) {
        if entries[space]?.isDue(at: now()) == true { read(space) }
    }

    /// Shows what this Mac kept, then what GitLab says. Does nothing while a reading runs.
    func read(_ space: String) {
        guard let entry = entries[space], entry.reading != .running else { return }
        entries[space]?.reading = .running
        let (project, files) = (entry.settings.project, files)
        readings[space] = Task {
            if entry.tickets == nil, let kept = await Self.away({ files?.tickets(of: space, in: project) }),
                !Task.isCancelled
            {
                entries[space]?.tickets = kept
            }
            let result: Result<Tickets, GitLabProblem>
            do {
                let tickets = try await reader(of: project).tickets(now: now())
                // A cache that cannot be written only costs what is shown before the next reading.
                if !Task.isCancelled { await Self.away { try? files?.save(tickets, of: space) } }
                result = .success(tickets)
            } catch {
                result = .failure(error as? GitLabProblem ?? .unreachable)
            }
            // Cancelled when the project of the space changed: this answer is about another one.
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let tickets):
                entries[space]?.tickets = tickets
                entries[space]?.reading = .done
            case .failure(let problem): entries[space]?.reading = .failed(problem)
            }
            entries[space]?.endedAt = now()
        }
    }

    private func reader(of project: GitLabProject, token typed: GitLabToken? = nil) async throws -> GitLabReader {
        let tokens = tokens
        let kept = typed == nil ? try await Self.away { try tokens.token(for: project.host) } : nil
        guard let token = typed ?? kept else { throw GitLabProblem.noToken }
        return GitLabReader(project: project, token: token, session: session)
    }

    // MARK: Settings

    /// Tries a project before it is saved, and gives its labels. Without a token, it uses the one kept for the host.
    func check(_ project: GitLabProject, token: GitLabToken?) async throws -> [Label] {
        try await reader(of: project, token: token).check()
    }

    /// Saves the project of a space, then reads it. Without a token, the one kept for the host stays.
    func save(_ settings: ProjectSettings, token: GitLabToken?, for space: String) async throws {
        let (files, tokens) = (files, tokens)
        let isSameProject = entries[space]?.settings.project == settings.project
        try await Self.away {
            if let token { try tokens.save(token, for: settings.project.host) }
            try files?.save(settings, of: space)
            // What was chosen in one project says nothing of another.
            if !isSameProject { try files?.save(view: nil, of: space) }
        }
        // A reading that runs may use the token that was just replaced.
        await stop(space)?.value
        var entry = Entry(settings)
        if let known = entries[space], known.settings.project == settings.project {
            (entry.tickets, entry.view) = (known.tickets, known.view)
        }
        entries[space] = entry
        read(space)
    }

    /// Changes what is shown of a space and keeps it at once. The file is small, as that of `LastShown`.
    func change(_ space: String, _ edit: (inout TicketView) -> Void) {
        guard var view = entries[space]?.view else { return }
        edit(&view)
        guard view != entries[space]?.view else { return }
        entries[space]?.view = view
        // A failure only costs the choice after a restart.
        try? files?.save(view: view, of: space)
    }

    /// Takes the project away from a space, with its tickets. Its token stays: other spaces may use it.
    func remove(_ space: String) async throws {
        let files = files
        try await Self.away {
            try files?.save(nil, of: space)
            try files?.save(view: nil, of: space)
        }
        let reading = stop(space)
        entries[space] = nil
        await reading?.value
        await Self.away { files?.removeTickets(of: space) }
    }

    /// For spaces that are gone.
    func forget(_ spaces: some Sequence<String>) {
        for space in spaces where entries[space] != nil { Task { try? await remove(space) } }
    }

    @discardableResult
    private func stop(_ space: String) -> Task<Void, Never>? {
        let reading = readings.removeValue(forKey: space)
        reading?.cancel()
        return reading
    }

    func hasToken(for host: String) async -> Bool {
        let tokens = tokens
        return await Self.away { tokens.hasToken(for: host) }
    }

    func removeToken(for host: String) async throws {
        let tokens = tokens
        try await Self.away { try tokens.remove(for: host) }
    }

    /// The Keychain can wait for an answer of the user, so this takes no thread of Swift's own.
    private nonisolated static func away<V: Sendable>(_ work: @escaping @Sendable () throws -> V) async throws -> V {
        try await withCheckedThrowingContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(with: Result(catching: work)) }
        }
    }

    private nonisolated static func away<V: Sendable>(_ work: @escaping @Sendable () -> V) async -> V {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: work()) }
        }
    }
}
