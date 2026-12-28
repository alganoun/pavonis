import Foundation

/// Reads one project. It has no way to write: its only request is a GET, made in `ask`.
public struct GitLabReader: Sendable {
    /// Tickets closed longer ago are not read, so that an old project stays quick to read.
    public static let closedFor = 90

    private let connection: GitLabConnection
    private let pageSize: Int

    /// Keeps nothing on the disk: no answer, no cookie, no password.
    public static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 20
        return URLSession(configuration: configuration)
    }()

    /// 100 is the largest page that GitLab gives.
    public init(
        project: GitLabProject, token: GitLabToken, session: URLSession = GitLabReader.session, pageSize: Int = 100
    ) {
        connection = GitLabConnection(project: project, token: token, session: session)
        self.pageSize = pageSize
    }

    private struct Facts: Decodable {
        struct Namespace: Decodable {
            var kind: String
            var fullPath: String
        }
        var id: Int
        var namespace: Namespace
    }

    /// Fails when the project cannot be read, and gives its labels, for the user to say what they mean.
    public func check() async throws -> [Label] {
        let id = try await facts().id
        // The labels of a public project can be read by a token that may not read its tickets.
        _ = try await page(1, of: "/projects/\(id)/issues", [:], as: Issue.self)
        return try await labels(id)
    }

    /// Every open ticket, the ones closed lately and all those of an open goal, with what goes with them. A list of the
    /// inbox that the server fails to give stays as it is in `last`.
    public func tickets(now: Date = .now, after last: Tickets? = nil) async throws -> Tickets {
        let facts = try await facts()
        let limit = Self.closedLimit(now)
        let recent = ["updated_after": limit]
        async let open = all("/projects/\(facts.id)/issues", ["state": "opened"], as: Issue.self)
        async let closed = all("/projects/\(facts.id)/issues", recent + ["state": "closed"], as: Issue.self)
        async let labels = labels(facts.id)
        async let members = ifAny { try await all("/projects/\(facts.id)/members/all", as: Person.self) }
        async let epics = epics(of: facts.namespace)
        async let openRequests = ifAny {
            try await all("/projects/\(facts.id)/merge_requests", ["state": "opened"], as: MergeRequest.self)
        }
        async let merged = ifAny {
            try await all("/projects/\(facts.id)/merge_requests", recent + ["state": "merged"], as: MergeRequest.self)
        }
        async let me = ifAny { try await user() }
        async let expected = inboxLists(of: facts.id, now: now)
        // One that is closed while it is read is in both lists: the closed one is newer.
        let issues = try await Self.latest(open + closed)
        let requests: [MergeRequest]? =
            if let open = try await openRequests, let merged = try await merged { Self.latest(open + merged) } else {
                nil
            }
        var tickets = try await Tickets(
            project: connection.project, readAt: now, issues: issues, labels: labels, members: members, epics: epics,
            mergeRequests: requests, me: me)
        if var lists = try await expected {
            if let username = tickets.me?.username {
                lists.pipelines = try await passedPipelines(of: facts.id, by: username, now: now)
            }
            // The token can be the one of somebody else since.
            let known = tickets.me.flatMap { $0.id == last?.me?.id ? last?.inbox : nil }
            (tickets.inbox, tickets.inboxProblem) = lists.inbox(after: known)
        }
        // Old tickets can be in an epic that no newer one names, which then shows too.
        var asked: Set<String> = []
        while true {
            let goals = tickets.goals.filter { !asked.contains($0.id) }
            if goals.isEmpty { return tickets }
            asked.formUnion(goals.map(\.id))
            tickets.issues = Self.latest(
                tickets.issues + (try await oldTickets(of: goals, before: limit, in: facts.id)))
        }
    }

    /// Closed tickets that were updated before this are not read.
    static func closedLimit(_ now: Date) -> String {
        now.addingTimeInterval(-Double(closedFor) * 86400).ISO8601Format()
    }

    /// The tickets of these goals that were closed too long ago for the others. Without them, a goal would seem to go
    /// backward as its first tickets get old.
    private func oldTickets(of goals: [Goal], before limit: String, in id: Int) async throws -> [Issue] {
        try await withThrowingTaskGroup(of: [Issue].self) { group in
            for goal in goals {
                let filter =
                    switch goal.kind {
                    case .epic: ["epic_id": "\(goal.number)"]
                    case .milestone: ["milestone": goal.title]
                    }
                group.addTask {
                    // GitLab can add the tickets of a child epic, or of another milestone with the same title.
                    try await all(
                        "/projects/\(id)/issues", filter + ["state": "closed", "updated_before": limit], as: Issue.self
                    ).filter { $0.goals.contains { $0.id == goal.id } }
                }
            }
            return try await group.reduce(into: []) { $0 += $1 }
        }
    }

    /// One ticket, as it is now.
    public func issue(_ iid: Int) async throws -> Issue {
        try await decode(answer("\(connection.projectPath)/issues/\(iid)").data)
    }

    /// The comments of a ticket, the oldest first.
    public func comments(of issue: Issue) async throws -> Comments {
        let entries = try await all(
            "\(connection.projectPath)/issues/\(issue.iid)/notes", ["sort": "asc", "order_by": "created_at"],
            as: Entry<Comment>.self)
        let items = entries.compactMap(\.item)
        return Comments(items: items, unreadable: entries.count - items.count)
    }

    /// One entry that cannot be read must not lose the others.
    struct Entry<Item: Decodable>: Decodable, Identifiable {
        private struct Number: Decodable { var id: Int }

        /// Of its own when it has no number, so that two of them are two.
        let id: String
        let item: Item?

        init(from decoder: any Decoder) {
            item = try? Item(from: decoder)
            id = (try? Number(from: decoder)).map { "\($0.id)" } ?? UUID().uuidString
        }
    }

    /// One merge request, as it is now. Its files are those of `last` while its commits are the same.
    public func details(of iid: Int, after last: MergeRequestDetails? = nil) async throws -> MergeRequestDetails {
        let path = "\(connection.projectPath)/merge_requests/\(iid)"
        let (sight, versions) = try await one(iid)
        async let jobs = jobs(of: sight.pipeline)
        async let approvals: Approvals? = ifAny { try await decode(answer(path + "/approvals").data) }
        let known = versions != nil && versions == last?.versions ? last?.files : nil
        async let files = known == nil ? ifAny { try await all(path + "/diffs", as: RequestFile.self) } : known
        return try await MergeRequestDetails(
            request: sight.request, pipeline: sight.pipeline, jobs: jobs, approvals: approvals, files: files,
            versions: versions, canMerge: sight.canMerge)
    }

    /// One merge request as a person sees it before merging it, with one request.
    public func sight(of iid: Int) async throws -> MergeSight { try await one(iid).sight }

    /// What the project says of how its merge requests are merged.
    public func mergeRules() async throws -> MergeRules { try await decode(answer(connection.projectPath).data) }

    private func one(_ iid: Int) async throws -> (sight: MergeSight, versions: MergeRequestDetails.Versions?) {
        struct More: Decodable {
            struct User: Decodable { let canMerge: Bool? }
            let headPipeline: Pipeline?
            let diffRefs: MergeRequestDetails.Versions?
            let user: User?
        }
        let data = try await answer("\(connection.projectPath)/merge_requests/\(iid)").data
        let (request, more): (MergeRequest, More) = try (decode(data), decode(data))
        let sight = MergeSight(request: request, pipeline: more.headPipeline, canMerge: more.user?.canMerge)
        return (sight, more.diffRefs)
    }

    /// Those that start another pipeline are in a list of their own. A job that was tried again counts once.
    private func jobs(of pipeline: Pipeline?) async throws -> [Job]? {
        guard let pipeline else { return nil }
        let path = "/projects/\(pipeline.projectId)/pipelines/\(pipeline.id)"
        async let jobs = ifAny { try await all(path + "/jobs", as: Job.self) }
        async let bridges = ifAny { try await all(path + "/bridges", as: Job.self) }
        guard let jobs = try await jobs else { return nil }
        return try await (jobs + (bridges ?? [])).sorted { $0.id < $1.id }
    }

    /// A file that a description or a comment of the project holds.
    public func upload(_ upload: Markdown.Upload) async throws -> Data {
        let (secret, name) = (GitLabConnection.escape(upload.secret), GitLabConnection.escape(upload.name))
        let request = try connection.request("\(connection.projectPath)/uploads/\(secret)/\(name)")
        let (data, response) = try await ask(request)
        // A GitLab that keeps its files on another server sends there, with an address that opens the file by itself.
        // It is asked anew, without the token.
        if (300..<400).contains(response.statusCode),
            let place = response.value(forHTTPHeaderField: "Location").flatMap({
                URL(string: $0, relativeTo: request.url)
            }),
            place.scheme == "https" || place.scheme == connection.project.api.scheme
        {
            return try await connection.checked(ask(URLRequest(url: place.absoluteURL))).data
        }
        return try connection.checked((data, response)).data
    }

    var projectPath: String { connection.projectPath }

    private func facts() async throws -> Facts { try await decode(answer(connection.projectPath).data) }

    private func labels(_ id: Int) async throws -> [Label] { try await all("/projects/\(id)/labels", as: Label.self) }

    /// Epics belong to a group, and need a paid plan.
    private func epics(of namespace: Facts.Namespace) async throws -> [Epic]? {
        guard namespace.kind == "group" else { return nil }
        return try await ifAny {
            try await all(
                "/groups/\(GitLabConnection.escape(namespace.fullPath))/epics",
                ["include_ancestor_groups": "true", "state": "opened"],
                as: Epic.self)
        }
    }

    /// Nil for what a project does not have, or does not show: GitLab answers both with 403 or 404.
    func ifAny<V>(_ read: () async throws -> V) async throws -> V? {
        do { return try await read() } catch GitLabProblem.notAllowed, GitLabProblem.projectNotFound { return nil }
    }

    /// The same for a list that the others can do without when the server fails on it. Any other problem, such as a lost
    /// network, is one of the whole reading.
    func ifServed<V>(_ read: () async throws -> V) async throws -> Result<V?, GitLabProblem> {
        do { return .success(try await ifAny(read)) } catch GitLabProblem.serverFailed(let status) {
            return .failure(.serverFailed(status: status))
        }
    }

    static func latest<V: Identifiable>(_ items: [V]) -> [V] {
        var places: [V.ID: Int] = [:]
        return items.reduce(into: []) { kept, item in
            if let place = places[item.id] {
                kept[place] = item
            } else {
                places[item.id] = kept.count
                kept.append(item)
            }
        }
    }

    // MARK: Requests

    /// A list that changes while it is read can give the same item on two pages.
    func all<V: Decodable & Identifiable>(
        _ path: String, _ query: [String: String] = [:], as type: V.Type
    ) async throws -> [V] {
        var items: [V] = []
        var next: Int? = 1
        while let number = next {
            let page = try await page(number, of: path, query, as: type)
            items += page.items
            // A server that sends back to a page already read would never end.
            next = page.next.flatMap { $0 > number ? $0 : nil }
        }
        return Self.latest(items)
    }

    func page<V: Decodable>(
        _ number: Int, of path: String, _ query: [String: String], as type: V.Type
    ) async throws -> (items: [V], next: Int?) {
        let (data, response) = try await answer(path, query + ["page": "\(number)", "per_page": "\(pageSize)"])
        return (try decode(data), response.value(forHTTPHeaderField: "X-Next-Page").flatMap(Int.init))
    }

    func decode<V: Decodable>(_ data: Data) throws -> V { try connection.decode(data) }

    func answer(_ path: String, _ query: [String: String] = [:]) async throws -> GitLabConnection.Answer {
        try await connection.checked(ask(connection.request(path, query)))
    }

    /// The only way out: whatever is asked, it is a GET.
    private func ask(_ request: URLRequest) async throws -> GitLabConnection.Answer {
        var request = request
        (request.httpMethod, request.httpBody) = ("GET", nil)
        return try await connection.send(request)
    }
}

private func + (one: [String: String], other: [String: String]) -> [String: String] {
    one.merging(other) { $1 }
}
