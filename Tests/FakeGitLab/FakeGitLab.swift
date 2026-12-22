import FakeServer
import Foundation
import GitLab
import Synchronization
import Testing

/// A GitLab on a `FakeServer`, with the made-up project of the boards. It only takes requests that read.
public final class FakeGitLab: Sendable {
    public typealias Request = FakeServer.Request

    public enum Answer: Sendable {
        /// What the made-up project says.
        case project
        case status(Int, headers: [String: String] = [:], body: String = "{}")
        case failure(URLError.Code)
        /// Waits for `release`, then answers as the project.
        case held
    }

    public static let secret = "made-up-token"
    /// During the days that the made-up project shows.
    public static let now = Date(timeIntervalSince1970: 1_797_000_000)

    public var host: String { server.host }
    public var session: URLSession { server.session }
    private let server: FakeServer
    private let answering: Answering

    /// Apart, as the server needs it before the rest is there.
    private final class Answering: Sendable {
        struct State {
            var rule: @Sendable (Request) -> Answer = { _ in .project }
            var held: [@Sendable () -> Void] = []
        }

        let state = Mutex(State())
    }

    /// Fails the test if anything but a read was asked, whatever the test is about.
    /// With `tickets`, the project is a big one: the made-up issues come again until there are that many.
    public static func with(
        tickets: Int? = nil, isolation: isolated (any Actor)? = #isolation,
        _ body: (FakeGitLab) async throws -> Void
    ) async throws {
        let server = FakeGitLab(tickets: tickets)
        try await body(server)
        for request in server.requests {
            #expect(request.method == "GET" && request.body.isEmpty, "\(request.method) \(request.path)")
        }
    }

    private init(tickets: Int?) {
        let answering = Answering()
        self.answering = answering
        server = FakeServer { request in
            answering.state.withLock { state in
                switch state.rule(request) {
                case .project: return Self.byProject(request, tickets)
                case .status(let status, let headers, let body):
                    return .reply(status: status, headers: headers, body: Data(body.utf8))
                case .failure(let code): return .failure(URLError(code))
                case .held:
                    let (answers, held) = AsyncStream<FakeServer.Answer>.makeStream()
                    state.held.append { held.yield(Self.byProject(request, tickets)) }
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

    /// Changes what the next requests get.
    public func answers(_ rule: @escaping @Sendable (Request) -> Answer) { answering.state.withLock { $0.rule = rule } }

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
    private static func byProject(_ request: Request, _ count: Int?) -> FakeServer.Answer {
        guard request.headers["PRIVATE-TOKEN"] == secret else {
            return .reply(status: 401, body: #"{"message":"401 Unauthorized"}"#)
        }
        guard request.method == "GET" else { return .reply(status: 405) }
        let files = [
            "/api/v4/projects/42/issues": "issues", "/api/v4/projects/42/labels": "labels",
            "/api/v4/projects/42/members/all": "members", "/api/v4/projects/42/merge_requests": "merge_requests",
            "/api/v4/groups/atelier/epics": "epics",
        ]
        let alone = ["/api/v4/projects/atelier%2Fweb": "project", "/api/v4/user": "user"]
        if let file = alone[request.path], let data = data(of: file) {
            return .reply(body: data)
        }
        let notFound = FakeServer.Answer.reply(status: 404, body: #"{"message":"404 Not Found"}"#)
        let ofProject = "/api/v4/projects/atelier%2Fweb/"
        let uploads = ofProject + "uploads/0123456789abcdef0123456789abcdef/"
        if request.path == uploads + "remboursement.png",
            let image = data(of: "remboursement", "png")
        {
            return .reply(headers: ["Content-Type": "image/png"], body: image)
        }
        let one = request.path.wholeMatch(of: /.*\/atelier%2Fweb\/issues\/([0-9]+)/).flatMap { Int($0.1) }
        if let one {
            let found = issues(count).first { $0["iid"] as? Int == one }
            guard let found, let body = try? JSONSerialization.data(withJSONObject: found) else { return notFound }
            return .reply(body: body)
        }
        /// The ticket whose comments are asked.
        let noted = request.path.wholeMatch(of: /.*\/atelier%2Fweb\/issues\/([0-9]+)\/notes/).flatMap { Int($0.1) }
        guard let file = noted == nil ? files[request.path] : "comments", var all = list(file) else {
            return notFound
        }
        if file == "issues" { all = issues(count) }
        if let noted {
            guard issues(count).contains(where: { $0["iid"] as? Int == noted }) else { return notFound }
            all = all.filter { $0["noteable_iid"] as? Int == noted }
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
            guard let updated = item["updated_at"] as? String else { return true }
            if let after = request.query["updated_after"], updated <= after { return false }
            if let before = request.query["updated_before"], updated > before { return false }
            return true
        }
        let page = request.query["page"].flatMap(Int.init) ?? 1
        let size = request.query["per_page"].flatMap(Int.init) ?? 20
        let items = Array(kept.dropFirst((page - 1) * size).prefix(size))
        let body = try? JSONSerialization.data(withJSONObject: items)
        return .reply(headers: ["X-Next-Page": page * size < kept.count ? "\(page + 1)" : ""], body: body ?? Data())
    }

    private static func issues(_ count: Int?) -> [[String: Any]] {
        let issues = list("issues") ?? []
        return count.map { repeated(issues, $0) } ?? issues
    }

    /// The copies have numbers of their own, and were updated up to two months before. `fake-gitlab.py` does the same.
    private static func repeated(_ issues: [[String: Any]], _ count: Int) -> [[String: Any]] {
        let format = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        return (0..<count).map { index in
            var issue = issues[index % issues.count]
            guard index >= issues.count, let iid = issue["iid"] as? Int, let page = issue["web_url"] as? String,
                let updated = (issue["updated_at"] as? String).flatMap({ try? format.parse($0) })
            else { return issue }
            let new = 2000 + index
            issue["id"] = 60000 + index
            issue["iid"] = new
            issue["web_url"] = page.replacingOccurrences(of: "/\(iid)", with: "/\(new)")
            issue["updated_at"] = updated.addingTimeInterval(-Double(index * 7 % 60) * 86400).formatted(format)
            return issue
        }
    }

    private static func list(_ file: String) -> [[String: Any]]? {
        data(of: file).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: Any]] }
    }

    private static func data(of file: String, _ kind: String = "json") -> Data? {
        Bundle.module.url(forResource: file, withExtension: kind, subdirectory: "Project").flatMap {
            try? Data(contentsOf: $0)
        }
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
