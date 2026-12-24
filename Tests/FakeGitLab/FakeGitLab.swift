import FakeServer
import Foundation
import GitLab
import Synchronization
import Testing

/// A GitLab on a `FakeServer`, with the made-up project of the boards. It only takes requests that read, unless a test
/// says that it writes.
public final class FakeGitLab: Sendable {
    public typealias Request = FakeServer.Request

    public enum Answer: Sendable {
        /// What the made-up project says.
        case project
        case status(Int, headers: [String: String] = [:], body: String = "{}")
        case failure(URLError.Code)
        /// Waits for `release`, then answers as the project.
        case held
        /// The project takes what is sent, and its answer is lost.
        case lost
    }

    public static let secret = "made-up-token"
    /// What !328 needs to be merged: it is a draft in the made-up project.
    public static let ready: [String: any Sendable] = ["draft": false, "detailed_merge_status": "mergeable"]
    /// During the days that the made-up project shows.
    public static let now = Date(timeIntervalSince1970: 1_797_000_000)

    public var host: String { server.host }
    public var session: URLSession { server.session }
    private let server: FakeServer
    private let answering: Answering

    /// Apart, as the server needs it before the rest is there.
    private final class Answering: Sendable {
        struct State {
            var store: FakeStore
            var rule: @Sendable (Request) -> Answer = { _ in .project }
            var held: [@Sendable () -> Void] = []
        }

        let state: Mutex<State>

        init(tickets: Int?, agents: Bool) {
            state = Mutex(State(store: FakeStore(tickets: tickets, agents: agents)))
        }
    }

    /// Fails the test if anything but a read was asked, whatever the test is about, unless `writes` is true.
    /// With `tickets`, the project is a big one: the made-up issues come again until there are that many.
    /// With `agents`, cloud agents work on some of its issues.
    public static func with(
        tickets: Int? = nil, writes: Bool = false, agents: Bool = false, isolation: isolated (any Actor)? = #isolation,
        _ body: (FakeGitLab) async throws -> Void
    ) async throws {
        let server = FakeGitLab(tickets: tickets, agents: agents)
        try await body(server)
        for request in server.requests {
            let isRead = request.method == "GET" && request.body.isEmpty
            #expect(isRead || writes && request.method != "GET", "\(request.method) \(request.path)")
        }
    }

    private init(tickets: Int?, agents: Bool) {
        let answering = Answering(tickets: tickets, agents: agents)
        self.answering = answering
        server = FakeServer { request in
            answering.state.withLock { state in
                switch state.rule(request) {
                case .project: return Self.byProject(request, &state.store)
                case .status(let status, let headers, let body):
                    return .reply(status: status, headers: headers, body: Data(body.utf8))
                case .failure(let code): return .failure(URLError(code))
                case .lost:
                    _ = Self.byProject(request, &state.store)
                    return .failure(URLError(.networkConnectionLost))
                case .held:
                    let (answers, held) = AsyncStream<FakeServer.Answer>.makeStream()
                    state.held.append {
                        held.yield(answering.state.withLock { Self.byProject(request, &$0.store) })
                    }
                    return .later(answers)
                }
            }
        }
    }

    /// What the labels of the made-up project mean.
    public static let rules = LabelRules([
        "statut::en cours": .status(.inProgress), "statut::en revue": .status(.inReview),
        "priorité::urgente": .priority(.urgent), "priorité::haute": .priority(.high),
        "priorité::moyenne": .priority(.medium), "priorité::basse": .priority(.low), "type::bug": .type(.bug),
        "type::tâche": .type(.task), "projet::Paiements": .project, "projet::Réservations": .project,
        "projet::Plateforme": .project, "projet::Sécurité": .project, "projet::Facturation": .project,
    ])

    public var project: GitLabProject { get throws { try GitLabProject(host: host, path: "atelier/web") } }
    public var token: GitLabToken { get throws { try #require(GitLabToken(Self.secret)) } }
    public var requests: [Request] { server.requests }
    /// Those that are not a GET.
    public var writes: [Request] { requests.filter { $0.method != "GET" } }

    /// Changes a ticket as another person would, between two requests. The fields are those of GitLab.
    public func change(_ iid: Int, to fields: [String: any Sendable]) {
        let changed = answering.state.withLock { state in
            state.store.change(iid) { issue in for (key, value) in fields { issue[key] = value } } != nil
        }
        #expect(changed, "no ticket #\(iid)")
    }

    /// What the bot of the cloud agents does on an issue: it says something, then puts its status label, in place of the
    /// others of its scope.
    public func bot(on iid: Int, puts label: String, saying body: String? = nil) {
        let bot: [String: any Sendable] = ["id": 99, "username": "atelier-bot", "name": "Bot GitLab"]
        let changed = answering.state.withLock { state in
            if let body { _ = state.store.comment(body, on: iid, by: bot) }
            return state.store.relabel(iid, by: bot) { issue in
                issue["labels"] = (issue["labels"] as? [String] ?? []) + [label]
            } != nil
        }
        #expect(changed, "no ticket #\(iid)")
    }

    /// Changes a merge request as another person would, between two requests. The fields are those of GitLab.
    public func change(request iid: Int, to fields: [String: any Sendable]) {
        let changed = answering.state.withLock { state in
            state.store.change(request: iid) { one in for (key, value) in fields { one[key] = value } }
        }
        #expect(changed, "no merge request !\(iid)")
    }

    /// Adds a comment of another person of the project, and gives its number.
    @discardableResult public func comment(_ body: String, on iid: Int) throws -> Int {
        let id = answering.state.withLock { state in
            state.store.comment(body, on: iid, by: state.store.member(12) ?? [:])?["id"] as? Int
        }
        return try #require(id)
    }

    /// Changes what the next requests get.
    public func answers(_ rule: @escaping @Sendable (Request) -> Answer) { answering.state.withLock { $0.rule = rule } }

    /// What the pipeline of !328 becomes: "running", "failed" or "success", as it is at first.
    public func pipeline(_ status: String) { answering.state.withLock { $0.store.pipeline = status } }

    /// Lets the requests that wait have their answer, and every later one too.
    public func release() {
        let held = answering.state.withLock { state in
            defer { state.held = [] }
            state.rule = { _ in .project }
            return state.held
        }
        for answer in held { answer() }
    }

    /// As GitLab answers, with the filters and the pages that the reader uses.
    private static func byProject(_ request: Request, _ store: inout FakeStore) -> FakeServer.Answer {
        guard request.headers["PRIVATE-TOKEN"] == secret else {
            return .reply(status: 401, body: #"{"message":"401 Unauthorized"}"#)
        }
        guard request.method == "GET" else { return store.write(request) }
        let files = [
            "/api/v4/projects/42/issues": "issues", "/api/v4/projects/42/labels": "labels",
            "/api/v4/projects/42/members/all": "members", "/api/v4/projects/42/merge_requests": "merge_requests",
            "/api/v4/groups/atelier/epics": "epics", "/api/v4/todos": "todos",
            "/api/v4/projects/42/events": "events", "/api/v4/projects/42/pipelines": "pipelines",
        ]
        let alone = ["/api/v4/projects/atelier%2Fweb": "project", "/api/v4/user": "user"]
        if let file = alone[request.path], let data = FakeStore.data(of: file) {
            return .reply(body: data)
        }
        let ofProject = "/api/v4/projects/atelier%2Fweb/"
        let uploads = ofProject + "uploads/0123456789abcdef0123456789abcdef/"
        if request.path == uploads + "remboursement.png",
            let image = FakeStore.data(of: "remboursement", "png")
        {
            return .reply(headers: ["Content-Type": "image/png"], body: image)
        }
        let one = request.path.wholeMatch(of: /.*\/atelier%2Fweb\/issues\/([0-9]+)/).flatMap { Int($0.1) }
        if let one {
            let found = store.list("issues")?.first { $0["iid"] as? Int == one }
            return found.map { FakeStore.reply(200, $0) } ?? FakeStore.notFound
        }
        if let answer = store.mergeRequest(request) { return answer }
        if store.agents, let answer = agentAnswer(request, store) { return answer }
        /// The ticket whose comments are asked.
        let noted = request.path.wholeMatch(of: /.*\/atelier%2Fweb\/issues\/([0-9]+)\/notes/).flatMap { Int($0.1) }
        let listed = store.agents && request.path == ofProject + "issues" ? "issues" : files[request.path]
        guard let file = noted == nil ? listed : "comments", var all = store.list(file) else {
            return FakeStore.notFound
        }
        if let noted {
            let issues = store.list("issues") ?? []
            guard issues.contains(where: { $0["iid"] as? Int == noted }) else { return FakeStore.notFound }
            all = all.filter { $0["noteable_iid"] as? Int == noted }
            if store.agents {
                all += store.agent(noted)["notes"] as? [[String: Any]] ?? []
                let written = { (note: [String: Any]) in note["created_at"] as? String ?? "" }
                all.sort { written($0) < written($1) }
                if request.query["sort"] == "desc" { all.reverse() }
            }
        }
        let kept = all.filter { item in
            if let state = request.query["state"], item["state"] as? String != state { return false }
            if let epic = request.query["epic_id"], (item["epic"] as? [String: Any])?["id"] as? Int != Int(epic) {
                return false
            }
            if let title = request.query["milestone"],
                (item["milestone"] as? [String: Any])?["title"] as? String != title
            {
                return false
            }
            if let labels = request.query["labels"]?.split(separator: ",").map(String.init),
                !Set(labels).isSubset(of: item["labels"] as? [String] ?? [])
            {
                return false
            }
            if !isExpected(item, by: request) { return false }
            guard let updated = item["updated_at"] as? String else { return true }
            if let after = request.query["updated_after"], updated <= after { return false }
            if let before = request.query["updated_before"], updated > before { return false }
            return true
        }
        return FakeStore.page(of: kept, for: request)
    }

    /// The filters of what the inbox asks. Every pipeline of the made-up project is one of Alex's.
    private static func isExpected(_ item: [String: Any], by request: Request) -> Bool {
        let query = request.query
        if let id = query["project_id"], (item["project"] as? [String: Any])?["id"] as? Int != Int(id) {
            return false
        }
        if query["action"] == "commented", item["action_name"] as? String != "commented on" { return false }
        if query["target_type"] == "note", (item["target_type"] as? String)?.hasSuffix("Note") != true { return false }
        // Only the days after this one.
        if let day = query["after"], (item["created_at"] as? String ?? "").prefix(10) <= day { return false }
        if let status = query["status"], item["status"] as? String != status { return false }
        if let username = query["username"], username != "alex" { return false }
        return true
    }

    /// The lists about one issue that only cloud agents need. Nil for a request about anything else.
    private static func agentAnswer(_ request: Request, _ store: FakeStore) -> FakeServer.Answer? {
        let path = /.*\/atelier%2Fweb\/issues\/([0-9]+)\/(resource_label_events|related_merge_requests)/
        guard let match = request.path.wholeMatch(of: path), let iid = Int(match.1) else { return nil }
        guard store.list("issues")?.contains(where: { $0["iid"] as? Int == iid }) == true else {
            return FakeStore.notFound
        }
        let isAboutLabels = match.2 == "resource_label_events"
        let requests = store.agent(iid)["related_merge_requests"] as? [[String: Any]] ?? []
        return FakeStore.page(of: isAboutLabels ? store.labelEvents(of: iid) : requests, for: request)
    }
}

/// Tokens in memory, for the tests that are not about the Keychain.
public final class FakeTokens: TokenStore {
    private let tokens: Mutex<[String: GitLabToken]>
    private let failure: GitLabProblem?

    public init(_ tokens: [String: GitLabToken] = [:], failing failure: GitLabProblem? = nil) {
        self.tokens = Mutex(tokens)
        self.failure = failure
    }

    public func token(for host: String) throws(GitLabProblem) -> GitLabToken? {
        if let failure { throw failure }
        return tokens.withLock { $0[host] }
    }
    public func hasToken(for host: String) -> Bool { tokens.withLock { $0[host] != nil } }
    public func save(_ token: GitLabToken, for host: String) throws(GitLabProblem) {
        if let failure { throw failure }
        tokens.withLock { $0[host] = token }
    }
    public func remove(for host: String) throws(GitLabProblem) { tokens.withLock { $0[host] = nil } }
}
