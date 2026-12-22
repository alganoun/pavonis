import Foundation
import GitLab
import HerdrCore
import Observation

/// Where a link of a description or a comment leads.
enum PageLink: Equatable {
    /// A ticket of the list, which opens in Pavonis.
    case ticket(Int)
    case web(URL)
    case nowhere

    init(_ url: URL, project: URL, isListed: (Int) -> Bool) {
        guard url.isWebPage else {
            self = .nowhere
            return
        }
        self = .web(url)
        let (path, ofProject) = (url.path.lowercased(), project.path.lowercased())
        let ticket = /\/(?:-\/(?:issues|work_items)|issues)\/([0-9]+)\/?/
        if url.host()?.lowercased() == project.host()?.lowercased(), url.port == project.port,
            path.hasPrefix(ofProject),
            let match = path.dropFirst(ofProject.count).wholeMatch(of: ticket), let iid = Int(match.1), isListed(iid)
        {
            self = .ticket(iid)
        }
    }
}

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

    /// A ticket whose page is open. Without comments nor problem, they are being read.
    struct OpenTicket: Equatable {
        let iid: Int
        /// The last ones read, also when a newer reading failed.
        var comments: Comments?
        var problem: GitLabProblem?
    }

    struct Entry: Equatable {
        var settings: ProjectSettings { didSet { listTickets() } }
        /// The last ones read, also when a newer reading failed.
        var tickets: Tickets? { didSet { listTickets() } }
        var reading = Reading.notYet
        /// What the user chose to see.
        fileprivate(set) var view: TicketView
        /// The id of the goal whose page is open, under the open tickets.
        fileprivate(set) var goal: String?
        /// The open ticket, after those that its links were followed from.
        fileprivate(set) var path: [OpenTicket] = []
        /// Made once for each reading, not each time the window draws.
        private(set) var list: TicketList?
        fileprivate var endedAt: Date?

        init(_ settings: ProjectSettings, view: TicketView = TicketView()) {
            (self.settings, self.view) = (settings, view)
        }

        var openedGoal: GoalProgress? { goal.flatMap { list?.goal($0) } }

        /// The row of the open ticket. Nil when the list or a goal is what shows.
        var opened: TicketList.Row? { path.last.flatMap { list?.row($0.iid) } }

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
    /// One at most for each ticket, so that an older answer never replaces a newer one.
    @ObservationIgnored private var commentReadings: [CommentReading: Task<Void, Never>] = [:]

    private struct CommentReading: Hashable {
        let space: String
        let iid: Int
    }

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
                // The open ticket may have new comments.
                dropGonePages(space)
                readComments(space)
            case .failure(let problem): entries[space]?.reading = .failed(problem)
            }
            entries[space]?.endedAt = now()
        }
    }

    // MARK: The open pages

    /// Opens the page of a goal of the list, in place of what is open.
    func open(goal: String, in space: String) {
        guard entries[space]?.list?.goal(goal) != nil else { return }
        closePages(space)
        entries[space]?.goal = goal
    }

    /// Opens the page of a ticket of the list, over the one that is open, and reads its comments.
    func open(_ iid: Int, in space: String) {
        guard let entry = entries[space], entry.list?.row(iid) != nil, entry.path.last?.iid != iid else { return }
        entries[space]?.path.append(OpenTicket(iid: iid))
        readComments(space)
    }

    /// Follows a link of the open page. One to a ticket of the list opens here; the address of any other page of the
    /// web is given back, for the browser.
    func follow(_ url: URL, in space: String) -> URL? {
        guard let entry = entries[space], let project = entry.list?.rows.first?.issue.projectPage else {
            return url.isWebPage ? url : nil
        }
        switch PageLink(url, project: project, isListed: { entry.list?.row($0) != nil }) {
        case .ticket(let iid): open(iid, in: space)
        case .web(let url): return url
        case .nowhere: break
        }
        return nil
    }

    /// Back to the ticket or the goal under the open page, or to the tickets.
    func goBack(_ space: String) {
        if entries[space]?.path.popLast() == nil { entries[space]?.goal = nil }
    }

    /// Back to the tickets, whatever was followed.
    func closePages(_ space: String) {
        entries[space]?.path = []
        entries[space]?.goal = nil
    }

    /// A ticket or a goal that left the list has no page any more.
    private func dropGonePages(_ space: String) {
        guard let entry = entries[space] else { return }
        if entry.openedGoal == nil { entries[space]?.goal = nil }
        var path: [OpenTicket] = []
        // Without the one between them, two pages of the same ticket are one.
        for ticket in entry.path where entry.list?.row(ticket.iid) != nil && path.last?.iid != ticket.iid {
            path.append(ticket)
        }
        if path != entry.path { entries[space]?.path = path }
    }

    /// Reads the comments of the open ticket, and keeps those known until the answer.
    func readComments(_ space: String) {
        guard let entry = entries[space], let issue = entry.opened?.issue else { return }
        change(issue.iid, in: space) { $0.problem = nil }
        let (project, key) = (entry.settings.project, CommentReading(space: space, iid: issue.iid))
        commentReadings[key]?.cancel()
        commentReadings[key] = Task {
            let result: Result<Comments, GitLabProblem>
            do { result = .success(try await reader(of: project).comments(of: issue)) } catch {
                result = .failure(error as? GitLabProblem ?? .unreachable)
            }
            // An answer about another project says nothing of this one.
            guard !Task.isCancelled, entries[space]?.settings.project == project else { return }
            change(issue.iid, in: space) { ticket in
                switch result {
                case .success(let comments): (ticket.comments, ticket.problem) = (comments, nil)
                case .failure(let problem): ticket.problem = problem
                }
            }
        }
    }

    /// Each place of the path that shows this ticket, as links can lead back to one.
    private func change(_ iid: Int, in space: String, _ edit: (inout OpenTicket) -> Void) {
        guard var path = entries[space]?.path else { return }
        for index in path.indices where path[index].iid == iid { edit(&path[index]) }
        if path != entries[space]?.path { entries[space]?.path = path }
    }

    /// A file of the project of a space. It is not kept on the disk.
    func image(_ upload: Markdown.Upload, in space: String) async throws -> Data {
        guard let project = entries[space]?.settings.project else { throw GitLabProblem.projectNotFound }
        return try await reader(of: project).upload(upload)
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
            (entry.tickets, entry.view, entry.path) = (known.tickets, known.view, known.path)
            entry.goal = known.goal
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

    /// Puts a view of the tickets on screen, in place of the open pages.
    func choose(_ space: String, _ edit: (inout TicketView) -> Void) {
        change(space, edit)
        closePages(space)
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
