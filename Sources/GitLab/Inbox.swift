import Foundation

// What other people expect from the user: first as GitLab gives it, then as one list.

public struct Todo: Codable, Equatable, Sendable, Identifiable {
    /// What a to-do is about. Its shape changes with its type: a commit has a text id and no number.
    public struct Target: Codable, Equatable, Sendable {
        var iid: Int?
        var title: String?
        var description: String?

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            iid = try? container.decode(Int.self, forKey: .iid)
            title = try? container.decode(String.self, forKey: .title)
            description = try? container.decode(String.self, forKey: .description)
        }
    }

    public let id: Int
    var actionName: String
    var targetType: String?
    var target: Target?
    var targetUrl: URL?
    var body: String?
    var state: String
    var createdAt: Date
    var author: Person?
}

/// The event that GitLab keeps of a comment.
public struct CommentEvent: Codable, Equatable, Sendable, Identifiable {
    public struct Note: Codable, Equatable, Sendable {
        var id: Int
        var body: String
        var system: Bool
        var noteableType: String
        /// Nil for a comment on a commit or a snippet.
        var noteableIid: Int?
    }

    public let id: Int
    var createdAt: Date
    var author: Person?
    var note: Note
}

public struct PassedPipeline: Codable, Equatable, Sendable, Identifiable {
    public let id: Int
    var ref: String
    var webUrl: URL?
    var updatedAt: Date
}

public struct Inbox: Codable, Equatable, Sendable {
    /// What is done, and comments and pipelines, older than this are not shown.
    static let days = 14

    public var todos: [Todo]
    public var comments: [CommentEvent]
    public var pipelines: [PassedPipeline]
}

/// The lists that make the inbox, each as the server answered. Nil for one that GitLab does not show.
struct InboxLists: Sendable {
    let todos: Result<[Todo]?, GitLabProblem>
    let comments: Result<[CommentEvent]?, GitLabProblem>
    var pipelines: Result<[PassedPipeline]?, GitLabProblem> = .success(nil)

    /// A list that failed is the one of `last`, and the problem says so.
    func inbox(after last: Inbox?) -> (Inbox, GitLabProblem?) {
        var problem: GitLabProblem?
        func items<Item>(_ list: Result<[Item]?, GitLabProblem>, or known: [Item]?) -> [Item] {
            switch list {
            case .success(let items): return items ?? []
            case .failure(let failure):
                problem = problem ?? failure
                return known ?? []
            }
        }
        let inbox = Inbox(
            todos: items(todos, or: last?.todos), comments: items(comments, or: last?.comments),
            pipelines: items(pipelines, or: last?.pipelines))
        return (inbox, problem)
    }
}

/// One line of the inbox.
public struct InboxEntry: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case comment, mentioned, reviewRequested
        case assigned(isRequest: Bool)
        case buildFailed, pipelinePassed, approvalRequired, unmergeable
        case reviewSubmitted, reviewApproved, changesRequested, marked
        /// An action that Pavonis does not know.
        case other

        init(action: String, targetType: String?) {
            self =
                switch action {
                case "mentioned", "directly_addressed": .mentioned
                case "review_requested": .reviewRequested
                case "assigned": .assigned(isRequest: targetType == "MergeRequest")
                case "build_failed": .buildFailed
                case "approval_required": .approvalRequired
                case "unmergeable": .unmergeable
                case "review_submitted": .reviewSubmitted
                case "review_approved": .reviewApproved
                case "review_changes_requested": .changesRequested
                case "marked": .marked
                default: .other
                }
        }
    }

    /// What it leads to.
    public enum Place: Hashable, Sendable {
        case ticket(Int)
        case request(Int)
        /// Only GitLab shows it.
        case elsewhere
    }

    /// `todo 102`, `note 902` or `pipeline 5001`.
    public let id: String
    public let kind: Kind
    /// Who it comes from. Nil for the CI.
    public let person: Person?
    public let date: Date
    /// What the person wrote. Nil when there is no text of anyone.
    public let body: String?
    /// Read, unless the user says otherwise: nobody waits any more.
    public let isDone: Bool
    public let place: Place
    /// `#1842` or `!328`, when GitLab names one.
    public let reference: String?
    /// Of what it leads to.
    public let title: String
    public let page: URL?
}

extension TicketList {
    /// The newest first.
    func entries(of inbox: Inbox, in snapshot: Tickets) -> [InboxEntry] {
        let pages = Self.pages(of: snapshot)

        /// The ticket that a merge request closes, else itself.
        func place(ofRequest iid: Int, saying description: String?) -> InboxEntry.Place {
            if let request = request(iid) {
                return tickets(of: request).first.map { .ticket($0.issue.iid) } ?? .request(iid)
            }
            let closed = Self.closedTickets(description ?? "", project: snapshot.project.path, pages: pages)
            return closed.lazy.compactMap(row).first.map { .ticket($0.issue.iid) } ?? .elsewhere
        }

        func entry(
            _ id: String, _ kind: InboxEntry.Kind, from person: Person?, at date: Date, saying body: String?,
            isDone: Bool, leadingTo place: InboxEntry.Place, page: URL?, unlisted: (String?, String) = (nil, "")
        ) -> InboxEntry {
            let (reference, title): (String?, String) =
                switch place {
                case .ticket(let iid): ("#\(iid)", row(iid)?.issue.title ?? unlisted.1)
                case .request(let iid): ("!\(iid)", request(iid)?.title ?? unlisted.1)
                case .elsewhere: unlisted
                }
            return InboxEntry(
                id: id, kind: kind, person: person, date: date, body: body, isDone: isDone, place: place,
                reference: reference, title: title, page: page)
        }

        let todos = inbox.todos.map { todo in
            let (iid, title) = (todo.target?.iid, todo.target?.title ?? "")
            var (leading, sign): (InboxEntry.Place, String?) = (.elsewhere, nil)
            switch (todo.targetType, iid) {
            case ("Issue", let iid?), ("WorkItem", let iid?):
                (leading, sign) = (row(iid) == nil ? .elsewhere : .ticket(iid), "#")
            case ("MergeRequest", let iid?):
                (leading, sign) = (place(ofRequest: iid, saying: todo.target?.description), "!")
            default: break
            }
            let kind = InboxEntry.Kind(action: todo.actionName, targetType: todo.targetType)
            let text = todo.body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let isOnlyTitle = text == title.trimmingCharacters(in: .whitespacesAndNewlines)
            return entry(
                "todo \(todo.id)", kind, from: kind == .buildFailed ? nil : todo.author, at: todo.createdAt,
                saying: text.isEmpty || isOnlyTitle ? nil : todo.body, isDone: todo.state == "done",
                leadingTo: leading, page: todo.targetUrl,
                unlisted: (sign.flatMap { sign in iid.map { "\(sign)\($0)" } }, title))
        }

        // Without knowing who the user is, nothing says which comments and pipelines are for them.
        guard let me = snapshot.me?.id else { return Self.newestFirst(todos) }

        var answered: [InboxEntry.Place: Date] = [:]
        for event in inbox.comments where event.author?.id == me && !event.note.system {
            guard let thing = event.note.thing else { continue }
            answered[thing] = max(answered[thing] ?? event.createdAt, event.createdAt)
        }
        let named = Set(inbox.todos.compactMap { $0.targetUrl?.fragment() })
        let comments = inbox.comments.compactMap { event -> InboxEntry? in
            let note = event.note
            guard let author = event.author, author.id != me, !note.system, !named.contains("note_\(note.id)"),
                let thing = note.thing
            else { return nil }
            let leading: InboxEntry.Place
            let address: URL
            switch thing {
            case .ticket(let iid):
                guard let issue = row(iid)?.issue,
                    issue.author?.id == me || issue.assignees.contains(where: { $0.id == me })
                else { return nil }
                (leading, address) = (thing, issue.webUrl)
            case .request(let iid):
                guard let request = request(iid),
                    request.author?.id == me || request.assignees?.contains(where: { $0.id == me }) == true
                else { return nil }
                (leading, address) = (place(ofRequest: iid, saying: request.description), request.webUrl)
            case .elsewhere: return nil
            }
            return entry(
                "note \(note.id)", .comment, from: author, at: event.createdAt, saying: note.body,
                isDone: answered[thing].map { $0 > event.createdAt } ?? false, leadingTo: leading,
                page: URL(string: "\(address.absoluteString)#note_\(note.id)"))
        }

        let mine = requests?.filter { $0.author?.id == me } ?? []
        var piped: Set<Int> = []
        let pipelines = inbox.pipelines.sorted { ($0.updatedAt, $0.id) > ($1.updatedAt, $1.id) }
            .compactMap { pipeline -> InboxEntry? in
                let ofRequest = pipeline.ref.wholeMatch(of: /refs\/merge-requests\/([0-9]+)\/(?:head|merge|train)/)
                    .flatMap { Int($0.1) }
                let found = mine.first { request in
                    guard let ofRequest else {
                        // A fork can have a branch of the same name.
                        return request.sourceBranch == pipeline.ref
                            && request.sourceProjectId == request.targetProjectId
                    }
                    return request.iid == ofRequest
                }
                // Only the newest one of each merge request.
                guard let found, piped.insert(found.iid).inserted else { return nil }
                return entry(
                    "pipeline \(pipeline.id)", .pipelinePassed, from: nil, at: pipeline.updatedAt, saying: nil,
                    isDone: true, leadingTo: place(ofRequest: found.iid, saying: found.description),
                    page: pipeline.webUrl)
            }
        return Self.newestFirst(todos + comments + pipelines)
    }

    private static func newestFirst(_ entries: [InboxEntry]) -> [InboxEntry] {
        entries.sorted { ($0.date, $0.id) > ($1.date, $1.id) }
    }
}

extension CommentEvent.Note {
    /// The ticket or the merge request that it is on.
    fileprivate var thing: InboxEntry.Place? {
        guard let noteableIid else { return nil }
        return switch noteableType {
        case "Issue", "WorkItem": .ticket(noteableIid)
        case "MergeRequest": .request(noteableIid)
        default: nil
        }
    }
}

extension GitLabReader {
    /// The to-dos and the comments of a project. Nil when GitLab does not show the to-dos. The pipelines are asked
    /// apart, as they need the user.
    func inboxLists(of project: Int, now: Date) async throws -> InboxLists? {
        let since = Self.inboxLimit(now)
        async let todos = ifServed { try await todos(of: project, since: since) }
        async let comments = ifServed {
            let day = since.formatted(.iso8601.year().month().day())
            return try await readable(
                "/projects/\(project)/events", ["action": "commented", "target_type": "note", "after": day],
                as: CommentEvent.self)
        }
        let shown = try await todos
        if case .success(nil) = shown { return nil }
        return InboxLists(todos: shown, comments: try await comments)
    }

    func passedPipelines(
        of project: Int, by username: String, now: Date
    ) async throws -> Result<[PassedPipeline]?, GitLabProblem> {
        let query = [
            "status": "success", "username": username, "updated_after": Self.inboxLimit(now).ISO8601Format(),
        ]
        return try await ifServed {
            try await readable("/projects/\(project)/pipelines", query, as: PassedPipeline.self)
        }
    }

    private static func inboxLimit(_ now: Date) -> Date {
        now.addingTimeInterval(-Double(Inbox.days) * 86400)
    }

    /// Every pending one, and of those that are done only the first page, which has the latest.
    private func todos(of project: Int, since: Date) async throws -> [Todo] {
        let query = ["project_id": "\(project)"]
        async let pending = readable("/todos", query.merging(["state": "pending"]) { $1 }, as: Todo.self)
        async let done = page(1, of: "/todos", query.merging(["state": "done"]) { $1 }, as: Entry<Todo>.self)
        let recent = try await done.items.compactMap(\.item).filter { $0.createdAt >= since }
        return try await Self.latest(pending + recent)
    }

    /// Every page, without what cannot be read.
    private func readable<Item: Decodable>(
        _ path: String, _ query: [String: String], as type: Item.Type
    ) async throws -> [Item] {
        try await all(path, query, as: Entry<Item>.self).compactMap(\.item)
    }
}
