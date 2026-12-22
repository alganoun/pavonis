import Foundation
import GitLab
import Synchronization
import Testing

/// A GitLab in the process, with the made-up project of the boards. Nothing reaches the network: `URLProtocol` answers
/// before. Each one has a host of its own, as tests run in parallel. It only takes requests that read.
public final class FakeGitLab: Sendable {
    public struct Request: Sendable {
        public var method: String
        /// Still escaped, so that a project path is one part.
        public var path: String
        public var query: [String: String]
        /// As it was sent.
        public var rawQuery: String
        public var headers: [String: String]
        public var hasBody: Bool
    }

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

    public let host = "\(UUID().uuidString.lowercased()).test"
    public let session: URLSession
    private let state = Mutex(State())

    private struct State {
        var ticketCount: Int?
        var requests: [Request] = []
        var rule: @Sendable (Request) -> Answer = { _ in .project }
        var held: [@Sendable () -> Void] = []
    }

    /// Fails the test if anything but a read was asked, whatever the test is about.
    /// With `tickets`, the project is a big one: the made-up issues come again until there are that many.
    public static func with(
        tickets: Int? = nil, isolation: isolated (any Actor)? = #isolation,
        _ body: (FakeGitLab) async throws -> Void
    ) async throws {
        let server = FakeGitLab()
        server.state.withLock { $0.ticketCount = tickets }
        servers.withLock { $0[server.host] = server }
        defer { servers.withLock { $0[server.host] = nil } }
        try await body(server)
        for request in server.requests {
            #expect(request.method == "GET" && !request.hasBody, "\(request.method) \(request.path)")
        }
    }

    private init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeGitLabProtocol.self]
        session = URLSession(configuration: configuration)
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
    public var requests: [Request] { state.withLock { $0.requests } }

    /// Changes what the next requests get.
    public func answers(_ rule: @escaping @Sendable (Request) -> Answer) { state.withLock { $0.rule = rule } }

    /// Lets the requests that wait have their answer, and every later one too.
    public func release() {
        let held = state.withLock { state in
            defer { state.held = [] }
            state.rule = { _ in .project }
            return state.held
        }
        for answer in held { answer() }
    }

    fileprivate func answer(_ request: Request, _ reply: @escaping @Sendable (Reply) -> Void) {
        let answer = state.withLock { state in
            state.requests.append(request)
            let answer = state.rule(request)
            if case .held = answer { state.held.append { reply(self.byProject(request)) } }
            return answer
        }
        switch answer {
        case .project: reply(byProject(request))
        case .status(let status, let headers, let body): reply(.init(status: status, headers: headers, body: body))
        case .failure(let code): reply(.init(failure: code))
        case .held: break
        }
    }

    fileprivate struct Reply: Sendable {
        var status = 200
        var headers: [String: String] = [:]
        var body = ""
        var failure: URLError.Code?
        /// Sent in place of the body, for a file.
        var file: Data?
    }

    /// As GitLab answers, with the filters and the pages that the reader uses.
    private func byProject(_ request: Request) -> Reply {
        guard request.headers["PRIVATE-TOKEN"] == Self.secret else {
            return Reply(status: 401, body: #"{"message":"401 Unauthorized"}"#)
        }
        guard request.method == "GET" else { return Reply(status: 405) }
        let files = [
            "/api/v4/projects/42/issues": "issues", "/api/v4/projects/42/labels": "labels",
            "/api/v4/projects/42/members/all": "members", "/api/v4/projects/42/merge_requests": "merge_requests",
            "/api/v4/groups/atelier/epics": "epics",
        ]
        let alone = ["/api/v4/projects/atelier%2Fweb": "project", "/api/v4/user": "user"]
        if let file = alone[request.path], let data = Self.data(of: file) {
            return Reply(body: String(decoding: data, as: UTF8.self))
        }
        let notFound = Reply(status: 404, body: #"{"message":"404 Not Found"}"#)
        let ofProject = "/api/v4/projects/atelier%2Fweb/"
        let uploads = ofProject + "uploads/0123456789abcdef0123456789abcdef/"
        if request.path == uploads + "remboursement.png",
            let image = Self.data(of: "remboursement", "png")
        {
            return Reply(headers: ["Content-Type": "image/png"], file: image)
        }
        /// The ticket whose comments are asked.
        let noted = request.path.wholeMatch(of: /.*\/atelier%2Fweb\/issues\/([0-9]+)\/notes/).flatMap { Int($0.1) }
        guard let file = noted == nil ? files[request.path] : "comments", var all = Self.list(file) else {
            return notFound
        }
        let count = state.withLock { $0.ticketCount }
        if file == "issues", let count { all = Self.repeated(all, count) }
        if let noted {
            let issues = Self.list("issues") ?? []
            let known = count.map { Self.repeated(issues, $0) } ?? issues
            guard known.contains(where: { $0["iid"] as? Int == noted }) else { return notFound }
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
        let body = (try? JSONSerialization.data(withJSONObject: items)).map { String(decoding: $0, as: UTF8.self) }
        return Reply(headers: ["X-Next-Page": page * size < kept.count ? "\(page + 1)" : ""], body: body ?? "")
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

private let servers = Mutex<[String: FakeGitLab]>([:])

private final class FakeGitLabProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let server = servers.withLock({ $0[url.host() ?? ""] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let asked = FakeGitLab.Request(
            method: request.httpMethod ?? "", path: url.path(percentEncoded: true),
            query: Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { $1 }),
            rawQuery: url.query(percentEncoded: true) ?? "",
            headers: request.allHTTPHeaderFields ?? [:],
            hasBody: request.httpBody != nil || request.httpBodyStream != nil)
        server.answer(asked) { [self] reply in
            if let code = reply.failure { return client?.urlProtocol(self, didFailWithError: URLError(code)) ?? () }
            guard
                let response = HTTPURLResponse(
                    url: url, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: reply.headers)
            else { return }
            if let place = reply.headers["Location"].flatMap(URL.init) {
                var next = request
                next.url = place
                client?.urlProtocol(self, wasRedirectedTo: next, redirectResponse: response)
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: reply.file ?? Data(reply.body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}
