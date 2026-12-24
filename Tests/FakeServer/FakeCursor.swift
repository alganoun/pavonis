import Foundation
import Synchronization

/// The Cloud Agents API of Cursor with made-up agents, as its documentation describes v1. Nothing reaches the network.
public final class FakeCursor: Sendable {
    public static let key = "made-up-key"
    /// When the first agent was made. Nothing moves the time but the tests.
    public static let start = Date(timeIntervalSince1970: 1_797_760_800)

    public struct Run: Sendable {
        public var id: String
        public var status = "CREATING"
        public var createdAt: Date
        public var updatedAt: Date
        public var result: String?
    }

    public struct Agent: Sendable {
        public var id: String
        public var name: String?
        public var repository: String?
        public var updatedAt = FakeCursor.start
        public var branch: String?
        public var request: String?
        /// The oldest first.
        public var runs: [Run] = []
    }

    private struct State {
        var agents: [Agent] = []
        var now = FakeCursor.start
        var pageSize = 100
        var streams: [String: [AsyncThrowingStream<String, any Error>.Continuation]] = [:]
        var override: @Sendable (FakeServer.Request) -> FakeServer.Answer? = { _ in nil }
        /// Takes what is sent, and loses its answer.
        var losesAnswers = false
    }

    private final class Store: Sendable {
        let state = Mutex(State())
    }

    private let store = Store()
    public let server: FakeServer

    public init() {
        server = FakeServer { [store] request in Self.answer(request, store) }
    }

    public var requests: [FakeServer.Request] { server.requests }
    /// Method and path of each request, without the server.
    public var asked: [String] { requests.map { "\($0.method) \($0.path)" } }
    public var sent: [FakeServer.Request] { requests.filter { $0.method != "GET" } }
    public var agents: [Agent] { store.state.withLock { $0.agents } }

    /// Before the usual answer. Nil gives that one.
    public func answers(_ override: @escaping @Sendable (FakeServer.Request) -> FakeServer.Answer?) {
        store.state.withLock { $0.override = override }
    }

    public func losesAnswers(_ loses: Bool) { store.state.withLock { $0.losesAnswers = loses } }
    public func pages(of size: Int) { store.state.withLock { $0.pageSize = size } }
    public func now(is date: Date) { store.state.withLock { $0.now = date } }

    /// An agent that was started elsewhere, the newest one, with one run.
    public func add(
        _ id: String, _ status: String = "RUNNING", name: String? = "Refund button",
        in repository: String? = "https://forge.test/atelier/web", result: String? = nil
    ) {
        store.state.withLock { state in
            let run = Run(
                id: "run-\(id)-1", status: status, createdAt: state.now, updatedAt: state.now, result: result)
            state.agents.insert(
                Agent(id: id, name: name, repository: repository, updatedAt: state.now, runs: [run]), at: 0)
        }
    }

    public func remove(_ id: String) { store.state.withLock { $0.agents.removeAll { $0.id == id } } }

    /// What becomes of the last run of an agent. Those who listen to it hear it, unless it is `silent`.
    public func move(
        _ id: String, to status: String, result: String? = nil, branch: String? = nil, request: String? = nil,
        silent: Bool = false
    ) {
        let (run, listeners) = store.state.withLock { state in
            guard let index = state.agents.firstIndex(where: { $0.id == id }) else {
                return ("", state.streams[""] ?? [])
            }
            let last = state.agents[index].runs.count - 1
            state.agents[index].runs[last].status = status
            state.agents[index].runs[last].result = result
            state.agents[index].runs[last].updatedAt = state.now
            state.agents[index].updatedAt = state.now
            state.agents[index].branch = branch ?? state.agents[index].branch
            state.agents[index].request = request ?? state.agents[index].request
            let run = state.agents[index].runs[last].id
            return (run, silent ? [] : state.streams[run] ?? [])
        }
        for listener in listeners { listener.yield(Self.event("status", ["runId": run, "status": status])) }
    }

    /// Something else that a stream says.
    public func say(_ event: String, _ data: [String: String], to id: String) {
        for listener in listeners(of: id) { listener.yield(Self.event(event, data)) }
    }

    /// Ends the streams of the last run of an agent.
    public func hangUp(_ id: String) { for listener in listeners(of: id) { listener.finish() } }

    private func listeners(of id: String) -> [AsyncThrowingStream<String, any Error>.Continuation] {
        store.state.withLock { state in
            let run = state.agents.first { $0.id == id }?.runs.last?.id ?? ""
            return state.streams[run] ?? []
        }
    }

    private static func event(_ name: String, _ data: [String: String]) -> String {
        let data = (try? JSONEncoder().encode(data)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        return "id: 1713033000000-0\nevent: \(name)\ndata: \(data)\n\n"
    }

    // MARK: Answers

    public static func refusal(_ status: Int, _ code: String, _ message: String = "No") -> FakeServer.Answer {
        reply(["error": ["code": code, "message": message]], status: status)
    }

    private static func reply(_ value: [String: Any], status: Int = 200) -> FakeServer.Answer {
        .reply(status: status, body: (try? JSONSerialization.data(withJSONObject: value)) ?? Data())
    }

    private static func answer(_ request: FakeServer.Request, _ store: Store) -> FakeServer.Answer {
        if let answer = store.state.withLock({ $0.override })(request) { return answer }
        guard request.headers["Authorization"] == "Bearer \(key)" else { return refusal(401, "unauthorized") }
        let parts = request.path.split(separator: "/").map(String.init)
        guard parts.starts(with: ["v1", "agents"]) else { return refusal(404, "not_found") }
        return store.state.withLock { state in
            let answer =
                switch (request.method, parts.count) {
                case ("GET", 2): list(request, state)
                case ("POST", 2): create(request, &state)
                case ("GET", 3): agent(parts[2], state) { reply(full($0)) }
                case ("GET", 4) where parts[3] == "runs":
                    agent(parts[2], state) { agent in
                        reply(["items": agent.runs.reversed().prefix(20).map { run($0, of: agent) }])
                    }
                case ("POST", 4) where parts[3] == "runs": follow(parts[2], request, &state)
                case ("GET", 6) where parts[5] == "stream": stream(parts[2], parts[4], &state)
                default: refusal(404, "not_found")
                }
            return state.losesAnswers && request.method == "POST" ? .failure(URLError(.timedOut)) : answer
        }
    }

    private static func agent(
        _ id: String, _ state: State, _ body: (Agent) -> FakeServer.Answer
    ) -> FakeServer.Answer {
        state.agents.first { $0.id == id }.map(body) ?? refusal(404, "agent_not_found")
    }

    private static func list(_ request: FakeServer.Request, _ state: State) -> FakeServer.Answer {
        let from = request.query["cursor"].flatMap { id in state.agents.firstIndex { $0.id == id } } ?? 0
        let page = state.agents[from...].prefix(state.pageSize)
        var value: [String: Any] = ["items": page.map(summary)]
        if page.endIndex < state.agents.endIndex { value["nextCursor"] = state.agents[page.endIndex].id }
        return reply(value)
    }

    private struct New: Decodable {
        struct Prompt: Decodable { var text: String }
        struct Repo: Decodable { var url: String }
        var agentId: String?
        var name: String?
        var prompt: Prompt
        var repos: [Repo]?
    }

    private static func create(_ request: FakeServer.Request, _ state: inout State) -> FakeServer.Answer {
        guard let new = try? JSONDecoder().decode(New.self, from: request.body) else {
            return refusal(400, "validation_error")
        }
        let id = new.agentId ?? "bc-\(state.agents.count)"
        if state.agents.contains(where: { $0.id == id }) { return refusal(409, "agent_id_conflict") }
        let run = Run(id: "run-\(id)-1", createdAt: state.now, updatedAt: state.now)
        let agent = Agent(
            id: id, name: new.name, repository: new.repos?.first?.url, updatedAt: state.now, runs: [run])
        state.agents.insert(agent, at: 0)
        return reply(["agent": full(agent), "run": Self.run(run, of: agent)])
    }

    private static func follow(
        _ id: String, _ request: FakeServer.Request, _ state: inout State
    ) -> FakeServer.Answer {
        guard let index = state.agents.firstIndex(where: { $0.id == id }) else {
            return refusal(404, "agent_not_found")
        }
        let count = state.agents[index].runs.count
        if let last = state.agents[index].runs.last, !ended.contains(last.status) { return refusal(409, "agent_busy") }
        let run = Run(id: "run-\(id)-\(count + 1)", createdAt: state.now, updatedAt: state.now)
        state.agents[index].runs.append(run)
        state.agents[index].updatedAt = state.now
        return reply(["run": Self.run(run, of: state.agents[index])])
    }

    private static func stream(_ id: String, _ run: String, _ state: inout State) -> FakeServer.Answer {
        guard let found = state.agents.first(where: { $0.id == id })?.runs.first(where: { $0.id == run }) else {
            return refusal(404, "run_not_found")
        }
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: String.self)
        continuation.yield(event("status", ["runId": run, "status": found.status]))
        state.streams[run, default: []].append(continuation)
        return .stream(stream)
    }

    private static let ended = ["FINISHED", "ERROR", "EXPIRED", "CANCELLED"]

    private static func text(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }

    /// Without the repository, which only the agent alone has.
    private static func summary(_ agent: Agent) -> [String: Any] {
        var value: [String: Any] = [
            "id": agent.id, "status": "ACTIVE", "env": ["type": "cloud"],
            "url": "https://cursor.test/agents/\(agent.id)", "createdAt": text(agent.updatedAt),
            "updatedAt": text(agent.updatedAt),
        ]
        value["name"] = agent.name
        value["latestRunId"] = agent.runs.last?.id
        return value
    }

    private static func full(_ agent: Agent) -> [String: Any] {
        summary(agent).merging(["repos": agent.repository.map { [["url": $0]] } ?? []]) { $1 }
    }

    private static func run(_ run: Run, of agent: Agent) -> [String: Any] {
        var value: [String: Any] = [
            "id": run.id, "agentId": agent.id, "status": run.status, "createdAt": text(run.createdAt),
            "updatedAt": text(run.updatedAt),
        ]
        value["result"] = run.result
        if let branch = agent.branch, let repository = agent.repository {
            var one = ["repoUrl": repository.replacing("https://", with: ""), "branch": branch]
            one["prUrl"] = agent.request
            value["git"] = ["branches": [one]]
        }
        return value
    }
}
