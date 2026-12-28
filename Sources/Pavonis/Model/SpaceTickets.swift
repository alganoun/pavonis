import Foundation
import GitLab
import HerdrCore
import Observation

/// A page that is open over a list, by the number of what it shows.
enum OpenPage: Hashable {
    case ticket(Int)
    case request(Int)

    var ticket: Int? { if case .ticket(let iid) = self { iid } else { nil } }
    var request: Int? { if case .request(let iid) = self { iid } else { nil } }

    /// As GitLab writes it.
    var name: String {
        switch self {
        case .ticket(let iid): "#\(iid)"
        case .request(let iid): "!\(iid)"
        }
    }
}

/// Where a link of a description or a comment leads.
enum PageLink: Equatable {
    /// A ticket or a merge request of the lists, which opens in Pavonis.
    case page(OpenPage)
    case web(URL)
    case nowhere

    init(_ url: URL, project: URL, isListed: (OpenPage) -> Bool) {
        guard url.isWebPage else {
            self = .nowhere
            return
        }
        self = .web(url)
        let (path, ofProject) = (url.path.lowercased(), project.path.lowercased())
        let address = /\/(?:-\/)?(issues|work_items|merge_requests)\/([0-9]+)\/?/
        if url.host()?.lowercased() == project.host()?.lowercased(), url.port == project.port,
            path.hasPrefix(ofProject),
            let match = path.dropFirst(ofProject.count).wholeMatch(of: address), let iid = Int(match.2)
        {
            let page: OpenPage = match.1 == "merge_requests" ? .request(iid) : .ticket(iid)
            if isListed(page) { self = .page(page) }
        }
    }
}

/// The GitLab project of each space and its tickets, for the main thread. Files, the Keychain and the network are used
/// away from it. What changes GitLab is in `TicketWriting.swift`.
@MainActor
@Observable
final class SpaceTickets {
    enum Reading: Equatable {
        /// Not read since Pavonis opened.
        case notYet
        case running, done
        case failed(GitLabProblem)
    }

    /// The comments of a ticket. Without any nor a problem, they are being read.
    struct Discussion: Equatable {
        /// The last ones read, also when a newer reading failed.
        var comments: Comments?
        var problem: GitLabProblem?
    }

    enum Base: Equatable {
        /// The list or the board, as the view says.
        case tickets
        /// The page of a goal, by its id.
        case goal(String)
        case requests
        case inbox
    }

    struct Entry: Equatable {
        var settings: ProjectSettings { didSet { listTickets() } }
        /// The last ones read, also when a newer reading failed.
        var tickets: Tickets? { didSet { listTickets() } }
        var reading = Reading.notYet
        /// What the user chose to see.
        fileprivate(set) var view: TicketView
        /// What is under the open pages.
        fileprivate(set) var base = Base.tickets
        /// The open page, after those that led to it.
        fileprivate(set) var path: [OpenPage] = []
        /// Of the tickets that were on screen, by their number. Kept until Pavonis quits.
        var discussions: [Int: Discussion] = [:]
        /// The same for the merge requests.
        fileprivate(set) var requests: [Int: RequestReading] = [:]
        /// The entry of the inbox that the user chose, by its id.
        fileprivate(set) var inboxChoice: String?
        /// By the id of an entry of the inbox: whether the user read it. Without a mark, it is read if it is done.
        fileprivate(set) var inboxMarks: [String: Bool]
        /// The one change of a ticket that the user prepares or has just sent.
        var change: PendingChange?
        /// What is typed under each ticket, by its number. Kept as long as the project of the space.
        var commentDrafts: [Int: CommentDraft] = [:]
        /// The one merge that the user prepares.
        var merge: PendingMerge?
        /// Made once for each reading, not each time the window draws.
        private(set) var list: TicketList?
        fileprivate var endedAt: Date?

        init(_ settings: ProjectSettings, view: TicketView = TicketView(), inboxMarks: [String: Bool] = [:]) {
            (self.settings, self.view, self.inboxMarks) = (settings, view, inboxMarks)
        }

        /// The one chosen, else the first, which stays unread until it is chosen.
        var shownInboxEntry: InboxEntry? { list?.inbox?.first { $0.id == inboxChoice } ?? list?.inbox?.first }

        func isRead(_ item: InboxEntry) -> Bool { inboxMarks[item.id] ?? item.isDone }

        var unread: Int { list?.inbox?.count { !isRead($0) } ?? 0 }

        /// Whether a reading has ended since Pavonis opened, with an answer or not.
        var hasEnded: Bool { endedAt != nil }

        var goal: String? { if case .goal(let id) = base { id } else { nil } }

        var openedGoal: GoalProgress? { goal.flatMap { list?.goal($0) } }

        /// The row of the open ticket. Nil when something else is what shows.
        var opened: TicketList.Row? { path.last?.ticket.flatMap { list?.row($0) } }

        /// The open merge request, as it was read last.
        var openedRequest: MergeRequest? {
            path.last?.request.flatMap { requests[$0]?.details?.request ?? list?.request($0) }
        }

        fileprivate func has(_ page: OpenPage) -> Bool {
            switch page {
            case .ticket(let iid): list?.row(iid) != nil
            case .request(let iid): list?.request(iid) != nil
            }
        }

        private mutating func listTickets() { list = tickets.map { TicketList($0, rules: settings.labels) } }

        /// Puts a merge request as GitLab just gave it in the list and on its page, which must say the same.
        mutating func take(_ request: MergeRequest) {
            requests[request.iid]?.take(request)
            guard let index = tickets?.mergeRequests?.firstIndex(where: { $0.id == request.id }),
                tickets?.mergeRequests?[index] != request
            else { return }
            tickets?.mergeRequests?[index] = request
        }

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

    /// By the id of the space. A space without a project has none. Only this class writes it.
    var entries: [String: Entry]
    /// Nil to keep nothing.
    let files: GitLabFiles?
    let tokens: any TokenStore
    let session: URLSession
    private let now: @Sendable () -> Date
    @ObservationIgnored private var readings: [String: Task<Void, Never>] = [:]
    /// What is being sent, so that a change of the settings can stop it and wait for it.
    @ObservationIgnored var writings: [Writing: Task<Void, Never>] = [:]
    @ObservationIgnored var creations: [String: Task<Int, any Error>] = [:]
    /// What is read before a merge, so that a cancel or a newer one drops it.
    @ObservationIgnored var mergeReadings: [String: Task<Void, Never>] = [:]
    /// One at most for each ticket and each merge request, so that an older answer never replaces a newer one.
    @ObservationIgnored private var pageReadings: [PageReading: Task<Void, Never>] = [:]

    private struct PageReading: Hashable {
        let space: String
        let page: OpenPage
    }

    init(
        files: GitLabFiles? = nil, tokens: any TokenStore = KeychainTokens(),
        session: URLSession = GitLabReader.session,
        now: @escaping @Sendable () -> Date = { .now }
    ) {
        (self.files, self.tokens, self.session, self.now) = (files, tokens, session, now)
        let (views, marks) = (files?.views() ?? [:], files?.inboxMarks() ?? [:])
        entries = Dictionary(
            uniqueKeysWithValues: (files?.settings() ?? [:]).map { space, settings in
                (space, Entry(settings, view: views[space] ?? TicketView(), inboxMarks: marks[space] ?? [:]))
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
                let tickets = try await reader(of: project).tickets(now: now(), after: entries[space]?.tickets)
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
                dropGoneMarks(space)
                // The open page may have more to say.
                dropGonePages(space)
                readOpenPage(space)
            case .failure(let problem): entries[space]?.reading = .failed(problem)
            }
            entries[space]?.endedAt = now()
        }
    }

    /// Shows what this Mac kept of the spaces that were not read since Pavonis opened. Asks nothing of GitLab.
    func readKept() async {
        guard let files else { return }
        for (space, entry) in entries where entry.tickets == nil {
            let project = entry.settings.project
            guard let kept = await Self.away({ files.tickets(of: space, in: project) }) else { continue }
            // A reading may have ended meanwhile, or the space may have another project.
            guard entries[space]?.tickets == nil, entries[space]?.settings.project == project else { continue }
            entries[space]?.tickets = kept
        }
    }

    // MARK: The open pages

    /// Opens the page of a goal of the list, in place of what is open.
    func open(goal: String, in space: String) {
        guard entries[space]?.list?.goal(goal) != nil else { return }
        closePages(space)
        entries[space]?.base = .goal(goal)
    }

    /// Puts the list of the merge requests on screen, in place of what is open.
    func openRequests(in space: String) {
        closePages(space)
        entries[space]?.base = .requests
    }

    // MARK: The inbox

    /// Puts the inbox on screen, in place of what is open.
    func openInbox(in space: String) {
        closePages(space)
        entries[space]?.base = .inbox
        readIfDue(space)
    }

    /// Shows an entry, which reads it.
    func chooseInboxEntry(_ id: String, in space: String) {
        entries[space]?.inboxChoice = id
        markInbox([id], read: true, in: space)
    }

    /// Chooses an entry and opens what it leads to. What Pavonis does not show is given back, for the browser.
    func openInboxEntry(_ id: String, in space: String) -> URL? {
        guard let item = entries[space]?.list?.inbox?.first(where: { $0.id == id }) else { return nil }
        chooseInboxEntry(id, in: space)
        switch item.place {
        case .ticket(let iid): open(iid, in: space)
        case .request(let iid): open(.request(iid), in: space)
        case .elsewhere: return item.page.flatMap { $0.isWebPage ? $0 : nil }
        }
        return nil
    }

    func markInbox(_ ids: [String], read: Bool, in space: String) {
        changeMarks(space) { marks in for id in ids { marks[id] = read } }
    }

    func markAllInboxRead(in space: String) {
        markInbox(entries[space]?.list?.inbox?.map(\.id) ?? [], read: true, in: space)
    }

    /// An entry that is gone needs no mark. Nothing says which are gone while GitLab does not show the whole inbox.
    private func dropGoneMarks(_ space: String) {
        guard let entry = entries[space], entry.tickets?.inboxProblem == nil, let inbox = entry.list?.inbox else {
            return
        }
        let ids = Set(inbox.map(\.id))
        changeMarks(space) { marks in marks = marks.filter { ids.contains($0.key) } }
    }

    private func changeMarks(_ space: String, _ edit: (inout [String: Bool]) -> Void) {
        guard var marks = entries[space]?.inboxMarks else { return }
        edit(&marks)
        guard marks != entries[space]?.inboxMarks else { return }
        entries[space]?.inboxMarks = marks
        // A failure only costs the marks after a restart.
        try? files?.save(inboxMarks: marks.isEmpty ? nil : marks, of: space)
    }

    /// Opens the page of a ticket of the list, over the one that is open, and reads its comments.
    func open(_ iid: Int, in space: String) { open(.ticket(iid), in: space) }

    func open(_ page: OpenPage, in space: String) {
        guard let entry = entries[space], entry.has(page), entry.path.last != page else { return }
        entries[space]?.path.append(page)
        readOpenPage(space)
    }

    private func readOpenPage(_ space: String) {
        switch entries[space]?.path.last {
        case .ticket(let iid): readComments(of: iid, in: space)
        case .request(let iid): readRequest(iid, in: space)
        case nil: break
        }
    }

    /// Where a link of a ticket of the space leads.
    func destination(of url: URL, in space: String) -> PageLink {
        guard let project = entries[space]?.list?.projectPage else {
            return url.isWebPage ? .web(url) : .nowhere
        }
        return PageLink(url, project: project, isListed: { entries[space]?.has($0) == true })
    }

    /// Follows a link of the open page. One to a page of Pavonis opens here; the address of any other page of the
    /// web is given back, for the browser.
    func follow(_ url: URL, in space: String) -> URL? {
        switch destination(of: url, in: space) {
        case .page(let page): open(page, in: space)
        case .web(let url): return url
        case .nowhere: break
        }
        return nil
    }

    /// Back to the page under the open one, or to the tickets.
    func goBack(_ space: String) {
        if entries[space]?.path.popLast() == nil { entries[space]?.base = .tickets }
    }

    /// Back to the tickets, whatever was followed.
    func closePages(_ space: String) {
        entries[space]?.path = []
        entries[space]?.base = .tickets
    }

    /// What left the lists has no page any more.
    private func dropGonePages(_ space: String) {
        guard let entry = entries[space] else { return }
        if entry.goal != nil, entry.openedGoal == nil { entries[space]?.base = .tickets }
        var path: [OpenPage] = []
        // Without the one between them, two pages of the same ticket are one.
        for page in entry.path where entry.has(page) && path.last != page { path.append(page) }
        if path != entry.path { entries[space]?.path = path }
    }

    /// Reads the comments of a ticket of the list, and keeps those known until the answer.
    func readComments(of iid: Int, in space: String) {
        guard let entry = entries[space], let issue = entry.list?.row(iid)?.issue else { return }
        entries[space]?.discussions[iid, default: Discussion()].problem = nil
        let (project, key) = (entry.settings.project, PageReading(space: space, page: .ticket(iid)))
        pageReadings[key]?.cancel()
        pageReadings[key] = Task {
            let result: Result<Comments, GitLabProblem>
            do { result = .success(try await reader(of: project).comments(of: issue)) } catch {
                result = .failure(error as? GitLabProblem ?? .unreachable)
            }
            // An answer about another project says nothing of this one.
            guard !Task.isCancelled, entries[space]?.settings.project == project else { return }
            switch result {
            case .success(let comments): entries[space]?.discussions[iid] = Discussion(comments: comments)
            case .failure(let problem): entries[space]?.discussions[iid, default: Discussion()].problem = problem
            }
        }
    }

    /// Reads all there is to know of a merge request, and keeps what is known until the answer.
    @discardableResult
    func readRequest(_ iid: Int, in space: String) -> Task<Void, Never>? {
        guard let entry = entries[space], entry.has(.request(iid)) else { return nil }
        let old = entry.requests[iid] ?? RequestReading()
        entries[space]?.requests[iid] = old
        entries[space]?.requests[iid]?.problem = nil
        let (project, key) = (entry.settings.project, PageReading(space: space, page: .request(iid)))
        pageReadings[key]?.cancel()
        let task = Task {
            let result: Result<RequestReading, GitLabProblem>
            do {
                let details = try await reader(of: project).details(of: iid, after: old.details)
                result = .success(await RequestReading(details, after: old))
            } catch {
                result = .failure(error as? GitLabProblem ?? .unreachable)
            }
            // An answer about another project says nothing of this one.
            guard !Task.isCancelled, entries[space]?.settings.project == project else { return }
            switch result {
            case .success(let new):
                entries[space]?.requests[iid] = new
                if let sight = new.details?.sight {
                    entries[space]?.take(sight.request)
                    followMerge(sight, in: space)
                }
            case .failure(let problem): entries[space]?.requests[iid]?.problem = problem
            }
        }
        pageReadings[key] = task
        return task
    }

    /// Reads a merge request again and again while GitLab is at work on it, until it is done, a reading fails or the
    /// caller is cancelled.
    func followRequest(_ iid: Int, in space: String, every pace: Duration = .seconds(15)) async {
        while entries[space]?.requests[iid]?.isMoving == true {
            guard (try? await Task.sleep(for: pace)) != nil else { return }
            await readRequest(iid, in: space)?.value
        }
    }

    /// A file of the project of a space. It is not kept on the disk.
    func image(_ upload: Markdown.Upload, in space: String) async throws -> Data {
        guard let project = entries[space]?.settings.project else { throw GitLabProblem.projectNotFound }
        return try await reader(of: project).upload(upload)
    }

    func reader(of project: GitLabProject, token typed: GitLabToken? = nil) async throws -> GitLabReader {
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
        // Before anything is waited for: from this click on, nothing more is sent.
        if !settings.allowsWriting {
            entries[space]?.settings.allowsWriting = false
            entries[space]?.change = nil
        }
        let sendings = stopWritings(space)
        entries[space]?.merge = nil
        try await Self.away {
            if let token { try tokens.save(token, for: settings.project.host) }
            try files?.save(settings, of: space)
            // What was chosen in one project says nothing of another.
            if !isSameProject {
                try files?.save(view: nil, of: space)
                try files?.save(inboxMarks: nil, of: space)
            }
        }
        // A reading that runs may use the token that was just replaced.
        await stop(space)?.value
        for sending in sendings { await sending.value }
        var entry = Entry(settings)
        if let known = entries[space], known.settings.project == settings.project {
            (entry.tickets, entry.view, entry.path) = (known.tickets, known.view, known.path)
            (entry.base, entry.discussions, entry.requests) = (known.base, known.discussions, known.requests)
            (entry.change, entry.commentDrafts) = (known.change, known.commentDrafts)
            (entry.inboxChoice, entry.inboxMarks) = (known.inboxChoice, known.inboxMarks)
        }
        entries[space] = entry
        read(space)
        if token != nil { readAfterNewToken(for: settings.project.host, besides: space) }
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
        let sendings = stopWritings(space)
        try await Self.away {
            try files?.save(nil, of: space)
            try files?.save(view: nil, of: space)
            try files?.save(inboxMarks: nil, of: space)
        }
        let reading = stop(space)
        entries[space] = nil
        await reading?.value
        // They keep in the cache what GitLab answered, which must not come back after this.
        for sending in sendings { await sending.value }
        await Self.away { files?.removeTickets(of: space) }
    }

    /// For spaces that are gone.
    func forget(_ spaces: some Sequence<String>) {
        for space in spaces where entries[space] != nil { Task { try? await remove(space) } }
    }

    @discardableResult
    func stop(_ space: String) -> Task<Void, Never>? {
        let reading = readings.removeValue(forKey: space)
        reading?.cancel()
        return reading
    }

    func hasToken(for host: String) async -> Bool {
        let tokens = tokens
        return await Self.away { tokens.hasToken(for: host) }
    }

    /// Reads again the projects of a host that could not be read, or are being read, once its token has changed.
    func readAfterNewToken(for host: String, besides known: String? = nil) {
        for (space, entry) in entries where entry.settings.project.host == host && space != known {
            switch entry.reading {
            case .failed, .running: readAgain(space)
            case .notYet, .done: break
            }
        }
    }

    func removeToken(for host: String) async throws {
        let tokens = tokens
        try await Self.away { try tokens.remove(for: host) }
    }

    /// The Keychain can wait for an answer of the user, so this takes no thread of Swift's own.
    nonisolated static func away<V: Sendable>(_ work: @escaping @Sendable () throws -> V) async throws -> V {
        try await withCheckedThrowingContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(with: Result(catching: work)) }
        }
    }

    nonisolated static func away<V: Sendable>(_ work: @escaping @Sendable () -> V) async -> V {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: work()) }
        }
    }
}
