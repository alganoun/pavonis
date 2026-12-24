import Foundation
import GitLab
import Synchronization

/// The agents of the user at Cursor, through its Cloud Agents API v1, for the repositories of the settings.
///
/// An agent there is durable, and each message to it is a run. Its status is the one of its last run. No run says that it
/// waits for an answer, so an agent never needs input here.
public struct CursorProvider: CloudAgentProvider {
    public static let name = "cursor"
    /// Where its key is in the Keychain, apart from the tokens of GitLab.
    public static let service = "dev.pavonis.cursor"
    private static let host = "api.cursor.com"

    public var name: String { Self.name }
    private let repositories: [Repository: CursorConfig]
    private let key: GitLabToken
    private let server: URL
    private let session: URLSession
    private let pace: PollingPace
    private let now: @Sendable () -> Date
    private let kept = Kept()

    private static let statuses: StatusMap = [
        "CREATING": .queued, "RUNNING": .running, "WAITING_FOR_BACKGROUND_WORK": .running, "FINISHED": .finished,
        "ERROR": .error, "EXPIRED": .error, "CANCELLED": .cancelled,
    ]
    private static let ended: Set<String> = ["FINISHED", "ERROR", "EXPIRED", "CANCELLED"]
    /// The merge request can come a bit after the end of a run, so that agent is read again for a while.
    private static let settling: TimeInterval = 600

    // MARK: What the API says

    /// What the list says of an agent. Anything new in it means that the agent is to be read again.
    private struct Summary: Equatable, Decodable {
        var id: String
        var name: String?
        var url: URL
        var updatedAt: Date
        var latestRunId: String?
    }

    private struct Repos: Decodable {
        struct Repo: Decodable { var url: String }
        var repos: [Repo]?
    }

    fileprivate struct Run: Decodable {
        struct Git: Decodable { var branches: [Branch] }
        struct Branch: Decodable {
            var repoUrl: String
            var branch: String?
            var prUrl: URL?
        }
        var id: String
        var agentId: String
        var status: String
        var createdAt: Date
        var updatedAt: Date
        var durationMs: Double?
        var result: String?
        var git: Git?

        var isOver: Bool { CursorProvider.ended.contains(status) }
        var end: Date { durationMs.map { createdAt.addingTimeInterval($0 / 1000) } ?? updatedAt }
    }

    private struct Page<Item: Decodable>: Decodable {
        var items: [Item]
        /// Absent on the last page.
        var nextCursor: String?
    }

    private struct Created: Decodable {
        var agent: Summary
        var run: Run
    }

    /// Cursor understood what was asked, and said no.
    fileprivate struct Refusal: Error, Decodable {
        struct Reason: Decodable {
            var code: String
            var message: String
        }
        var error: Reason
    }

    // MARK: What is kept between two polls

    private struct Known {
        var summary: Summary
        var agent: CloudAgent
        /// The newest first.
        var runs: [Run]
        var lastRun: Run? { runs.first }

        func isSettled(at now: Date) -> Bool {
            guard let lastRun, lastRun.isOver else { return false }
            return now.timeIntervalSince(lastRun.updatedAt) > CursorProvider.settling
        }
    }

    private struct Sent {
        var text: String
        /// The last run before it.
        var after: String?
        var date: Date

        /// A later run can also come from elsewhere, so only one that started at about the same time is this message.
        /// Also when others came after it.
        func isAmong(_ runs: [Run]) -> Bool {
            runs.prefix { $0.id != after }.contains { CursorProvider.isAnswer($0.createdAt, sentAt: date) }
        }
    }

    private final class Kept: Sendable {
        struct State {
            /// The repository of each agent, which never changes. Without one, it is not in the settings.
            var places: [String: Repository?] = [:]
            var read: [String: Known] = [:]
            /// Started from here since the current list was asked for: it may not have them.
            var launched: [String] = []
            /// The last run of each agent as it was given to the reader. `read` can be ahead of it, when a poll goes on or
            /// failed.
            var shown: [String: String] = [:]
            /// The messages that were not confirmed, by their agent.
            var unanswered: [String: Sent] = [:]
            /// One for each reader of the events.
            var live: [ObjectIdentifier: LiveRuns] = [:]

            /// The agent, on its way to the reader. A message that was not confirmed and that shows now is settled: the
            /// same words later are another message.
            mutating func show(_ known: Known) -> CloudAgent {
                let id = known.summary.id
                shown[id] = known.lastRun?.id
                if unanswered[id]?.isAmong(known.runs) == true { unanswered[id] = nil }
                return known.agent
            }
        }

        let state = Mutex(State())

        /// Has the next poll come now, which follows the runs that go on: one was just started from here.
        func pollNow() {
            for live in state.withLock({ Array($0.live.values) }) { live.wake() }
        }
    }

    /// `server` is another one than Cursor's only to try this without it.
    public init(
        repositories: [Repository: CursorConfig], key: GitLabToken, server: URL? = nil,
        session: URLSession = GitLabReader.session, pace: PollingPace = PollingPace(),
        now: @escaping @Sendable () -> Date = { .now }
    ) {
        var address = URLComponents()
        (address.scheme, address.host) = ("https", Self.host)
        guard let usual = address.url else { preconditionFailure("\(Self.host) is not a host") }
        (self.repositories, self.key, self.server) = (repositories, key, server ?? usual)
        (self.session, self.pace, self.now) = (session, pace, now)
    }

    /// The account of the key in the Keychain: its server, so that a key never goes to another one.
    public static func account(on server: URL? = nil) -> String {
        guard let server, let name = server.host() else { return host }
        return server.port.map { "\(name):\($0)" } ?? name
    }

    // MARK: Reading

    public func list() async throws(CloudAgentError) -> [CloudAgent] {
        do {
            kept.state.withLock { $0.launched = [] }
            let summaries = try await summaries()
            let failures = try await fewAtOnce(summaries) { summary -> (any Error)? in
                do {
                    try await readIfNew(summary)
                } catch GitLabProblem.projectNotFound {
                    // It was deleted since the list.
                    kept.state.withLock { $0.read[summary.id] = nil }
                } catch let problem as GitLabProblem where Self.isOfOneAgent(problem) {
                    return problem
                }
                return nil
            }.compactMap(\.self)
            // One that cannot be read stays as it was last known, and does not hold back the others.
            if let failure = failures.first, failures.count == summaries.count { throw failure }
            // Those kept are at least as new as what this poll read: a message may have been sent meanwhile.
            return kept.state.withLock { state in
                let listed = summaries.map(\.id)
                let ids = state.launched.reversed().filter { !listed.contains($0) } + listed
                let known = Set(ids)
                state.read = state.read.filter { known.contains($0.key) }
                return ids.compactMap { id in state.read[id].map { state.show($0) } }
            }
        } catch {
            throw CloudAgentError(asking: error)
        }
    }

    /// Whether the others may well be readable.
    private static func isOfOneAgent(_ problem: GitLabProblem) -> Bool {
        switch problem {
        case .notAllowed, .serverFailed, .notUnderstood: true
        default: false
        }
    }

    public func get(_ id: CloudAgent.ID) async throws(CloudAgentError) -> CloudAgent {
        do {
            guard let known = try await read(id.key) else { throw CloudAgentError.notFound }
            return kept.state.withLock { $0.show(known) }
        } catch {
            throw CloudAgentError(asking: error)
        }
    }

    /// The newest first, without the archived ones nor those that did not change for as long as closed tickets are read.
    private func summaries() async throws -> [Summary] {
        let limit = now().addingTimeInterval(-Double(GitLabReader.closedFor) * 86400)
        var (found, seen): ([Summary], Set<String>) = ([], [])
        var cursor: String?
        repeat {
            var query = ["limit": "100", "includeArchived": "false"]
            query["cursor"] = cursor
            let page: Page<Summary> = try await decode(ask("GET", "/v1/agents", query))
            // One that is started while the list is read moves the others to the next page.
            let recent = page.items.filter { $0.updatedAt >= limit && seen.insert($0.id).inserted }
            found += recent
            cursor = recent.isEmpty ? nil : page.nextCursor
        } while cursor != nil
        return found
    }

    private func readIfNew(_ summary: Summary) async throws {
        let (known, now) = (kept.state.withLock { $0.read[summary.id] }, now())
        if let known, known.summary == summary, known.isSettled(at: now) { return }
        if let place = kept.state.withLock({ $0.places[summary.id] }) {
            if let place { try await read(summary, in: place) }
        } else {
            _ = try await read(summary.id)
        }
    }

    /// Nil when its repository is not in the settings.
    private func read(_ id: String) async throws -> Known? {
        let data = try await ask("GET", "/v1/agents/\(escaped(id))")
        let (summary, repos): (Summary, Repos) = try (decode(data), decode(data))
        let place = (repos.repos ?? []).lazy.compactMap { repository(at: $0.url) }.first
        kept.state.withLock { $0.places[id] = .some(place) }
        guard let place else { return nil }
        return try await read(summary, in: place)
    }

    /// The last runs say everything at once: the status, the last message, the merge request and the history.
    @discardableResult private func read(_ summary: Summary, in place: Repository) async throws -> Known {
        let page: Page<Run> = try await decode(
            ask("GET", "/v1/agents/\(escaped(summary.id))/runs", ["limit": "20"]))
        return keep(summary, page.items, in: place)
    }

    @discardableResult private func keep(_ summary: Summary, _ runs: [Run], in place: Repository) -> Known {
        let last = runs.first
        // Every run has all the branches of its agent, in all its repositories.
        let branches = (last?.git?.branches ?? []).filter { isSame($0.repoUrl, place) }
        let branch = branches.last { $0.prUrl != nil } ?? branches.last
        let agent = CloudAgent(
            id: .init(provider: name, key: summary.id), name: summary.name ?? place.project,
            status: last.map(status) ?? .unknown, repository: place, branch: branch?.branch, changeURL: branch?.prUrl,
            webURL: summary.url,
            lastMessage: runs.first { $0.result != nil }.flatMap { run in
                run.result.map { .init(text: $0, author: "Cursor", date: run.end) }
            },
            updatedAt: summary.updatedAt, history: runs.reversed().flatMap(steps), startedAt: last?.createdAt)
        let known = Known(summary: summary, agent: agent, runs: runs)
        kept.state.withLock { $0.read[summary.id] = known }
        return known
    }

    private func status(of run: Run) -> CloudAgentStatus { Self.statuses.status(of: [run.status]) }

    /// A run says when it was asked for and when it ended, not when it left the queue.
    private func steps(of run: Run) -> [CloudAgent.Step] {
        let now = CloudAgent.Step(status: status(of: run), date: run.isOver ? run.end : run.createdAt)
        return run.isOver ? [.init(status: .running, date: run.createdAt), now] : [now]
    }

    private func repository(at address: String) -> Repository? { repositories.keys.first { isSame(address, $0) } }

    /// Cursor gives the address of a repository with or without its scheme. Forges ignore the case.
    private func isSame(_ address: String, _ repository: Repository) -> Bool {
        var address = address.lowercased()
        for scheme in ["https://", "http://"] where address.hasPrefix(scheme) { address.removeFirst(scheme.count) }
        for end in ["/", ".git"] where address.hasSuffix(end) { address.removeLast(end.count) }
        return address == "\(repository.host)/\(repository.project)".lowercased()
    }

    // MARK: Starting and answering

    private struct Prompt: Encodable { var text: String }

    private struct NewAgent: Encodable {
        struct Repo: Encodable {
            var url: String
            var startingRef: String?
        }
        var agentId: String
        var name: String?
        var prompt: Prompt
        var repos: [Repo]
        var autoCreatePR: Bool
    }

    private struct NewRun: Encodable { var prompt: Prompt }

    /// Whether a run that started then is the message that was sent at that time and never confirmed. Cursor says of no run
    /// where it comes from.
    public static func isAnswer(_ start: Date, sentAt date: Date) -> Bool {
        abs(start.timeIntervalSince(date)) < 120
    }

    /// The id is ours, so Cursor refuses to start twice an agent whose first answer was lost.
    public func launch(_ launch: CloudAgentLaunch) async throws(CloudAgentError) -> CloudAgent {
        guard case .prompt(let text, let ref) = launch.work else { throw .unsupported("an issue") }
        let place = launch.repository
        guard let config = repositories[place] else { throw .unsupported("a repository without settings") }
        let id = "bc-\(launch.id.uuidString.lowercased())"
        do {
            let known = try await start(
                NewAgent(
                    agentId: id, name: launch.name.map { String($0.prefix(100)) }, prompt: Prompt(text: text),
                    repos: [
                        .init(
                            url: "https://\(place.host)/\(place.project)", startingRef: ref ?? config.startingBranch)
                    ],
                    autoCreatePR: config.opensMergeRequest),
                in: place)
            let agent = kept.state.withLock { state in
                state.launched.append(id)
                return state.show(known)
            }
            kept.pollNow()
            return agent
        } catch {
            throw CloudAgentError(asking: error)
        }
    }

    private func start(_ agent: NewAgent, in place: Repository) async throws -> Known {
        do {
            let created: Created = try await decode(ask("POST", "/v1/agents", body: agent))
            kept.state.withLock { $0.places[agent.agentId] = .some(place) }
            return keep(created.agent, [created.run], in: place)
        } catch let refusal as Refusal where refusal.error.code == "agent_id_conflict" {
            guard let known = try await read(agent.agentId) else { throw CloudAgentError.notFound }
            return known
        }
    }

    /// A message starts a run, and Cursor takes no id for one. So a message that was not confirmed is known to have
    /// arrived by the run that came right after it.
    public func followUp(_ id: CloudAgent.ID, message: String) async throws(CloudAgentError) {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let (shown, last) = kept.state.withLock { ($0.shown[id.key], $0.unanswered[id.key]) }
        func remember(_ sent: Sent?) { kept.state.withLock { $0.unanswered[id.key] = sent } }
        do {
            guard let current = try await read(id.key) else { throw CloudAgentError.notFound }
            if let last, last.text == text, last.isAmong(current.runs) { return remember(nil) }
            guard let run = current.lastRun, run.isOver, run.id == shown else {
                throw CloudAgentError.changed
            }
            remember(Sent(text: text, after: run.id, date: now()))
            _ = try await ask("POST", "/v1/agents/\(escaped(id.key))/runs", body: NewRun(prompt: Prompt(text: text)))
            remember(nil)
            kept.pollNow()
        } catch let refusal as Refusal where refusal.error.code == "agent_busy" {
            // It went on since it was read, maybe with this very message, from the try before.
            remember(last)
            throw .changed
        } catch {
            let problem = CloudAgentError(asking: error)
            if !problem.mayHaveArrived { remember(last) }
            throw problem
        }
    }

    // MARK: Live events

    /// The list is polled, as an agent can be started elsewhere. While the window is seen, the events of the runs that go
    /// on call for the next poll at once, and only that: what an agent is comes from one place.
    public func events() -> AsyncStream<CloudAgentEvent> {
        AsyncStream { continuation in
            let task = Task {
                let live = LiveRuns()
                kept.state.withLock { $0.live[ObjectIdentifier(live)] = live }
                defer {
                    kept.state.withLock { $0.live[ObjectIdentifier(live)] = nil }
                    live.stop()
                }
                let polls = polled(at: pace) {
                    let runs = kept.state.withLock { $0.read.values.compactMap(\.lastRun) }.filter { !$0.isOver }
                    await live.rest(at: pace, following: runs) { await listen(to: $0, $1) }
                }
                for await event in polls { continuation.yield(event) }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Says each status that the run comes to, then its result, until the stream ends. A failure only ends it: the polls
    /// go on.
    private func listen(to run: Run, _ heard: @Sendable (String) -> Void) async {
        struct Status: Decodable { var status: String }
        do {
            var request = try request("GET", "/v1/agents/\(escaped(run.agentId))/runs/\(escaped(run.id))/stream")
            request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
            // An agent can think for long without a word.
            request.timeoutInterval = 300
            let (bytes, response) = try await session.bytes(for: request, delegate: StayHere())
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return }
            var event = ""
            for try await line in bytes.lines {
                if line.hasPrefix("event:") {
                    event = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                } else if event == "result", line.hasPrefix("data:") {
                    heard(event)
                } else if event == "status", line.hasPrefix("data:") {
                    let status: Status = try decode(Data(line.dropFirst(5).utf8))
                    heard(status.status)
                }
            }
        } catch {}
    }

    // MARK: Requests

    private func request(_ method: String, _ path: String, _ query: [String: String] = [:]) throws -> URLRequest {
        var address = URLComponents(url: server, resolvingAgainstBaseURL: false)
        address?.percentEncodedPath = path
        if !query.isEmpty { address?.queryItems = query.map(URLQueryItem.init).sorted { $0.name < $1.name } }
        guard let url = address?.url else { throw CloudAgentError.notFound }
        var request = URLRequest(url: url)
        request.httpMethod = method
        key.authorize(&request)
        return request
    }

    private func ask(_ method: String, _ path: String, _ query: [String: String] = [:]) async throws -> Data {
        try await answer(to: request(method, path, query))
    }

    private func ask(_ method: String, _ path: String, body: some Encodable) async throws -> Data {
        var request = try request(method, path)
        request.httpBody = try JSONEncoder().encode(body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return try await answer(to: request)
    }

    private func answer(to request: URLRequest) async throws -> Data {
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request, delegate: StayHere())
        } catch let error as URLError {
            throw error.code == .cancelled ? CancellationError() : GitLabProblem(error)
        }
        guard let response = response as? HTTPURLResponse else { throw GitLabProblem.notUnderstood }
        // What is sent can be refused for many reasons, which the words of Cursor tell. These three mean the same anywhere.
        if request.httpMethod == "POST", (400..<500).contains(response.statusCode),
            ![401, 404, 429].contains(response.statusCode),
            let refusal = try? decode(data) as Refusal
        {
            throw refusal
        }
        if let problem = GitLabProblem(response, now: .now) { throw problem }
        return data
    }

    private func decode<Value: Decodable>(_ data: Data) throws -> Value {
        do {
            return try GitLabJSON.decoder().decode(Value.self, from: data)
        } catch {
            throw GitLabProblem.notUnderstood
        }
    }

    private func escaped(_ id: String) -> String {
        id.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(["-", "_"])) ?? id
    }
}

extension CloudAgentError {
    fileprivate init(asking error: any Error) {
        self =
            (error as? CursorProvider.Refusal).map { .refused($0.error.message) } ?? CloudAgentError(reading: error)
    }
}

/// The streams of the runs that go on, and the rest between two polls, which they cut short.
private final class LiveRuns: Sendable {
    /// `URLSession` opens six connections to an older server, and the polls need some.
    private static let most = 4

    private struct Following {
        /// What the run is already known to have come to. Each one ends a rest once, so that a stream which is ahead of
        /// the list does not have it asked again and again.
        var heard: Set<String>
        var task: Task<Void, Never>?
    }

    private struct State {
        var runs: [String: Following] = [:]
        var hasNews = false
        var rest: Task<Void, Never>?
        var isStopped = false
    }

    private let state = Mutex(State())

    /// Follows these runs and no other, and returns when it is time for the next poll.
    func rest(
        at pace: PollingPace, following runs: [CursorProvider.Run],
        _ listen: @escaping @Sendable (CursorProvider.Run, @escaping @Sendable (String) -> Void) async -> Void
    ) async {
        let runs = runs.sorted { $0.createdAt > $1.createdAt }.prefix(Self.most)
        let rest: Task<Void, Never>? = state.withLock { state in
            guard !state.isStopped else { return nil }
            for (id, following) in state.runs where !runs.contains(where: { $0.id == id }) {
                following.task?.cancel()
                state.runs[id] = nil
            }
            for run in runs {
                var following = state.runs[run.id] ?? Following(heard: [])
                following.heard.insert(run.status)
                following.task =
                    following.task
                    ?? Task {
                        await pace.whileVisible { await listen(run) { self.hear($0, of: run.id) } }
                        self.state.withLock { $0.runs[run.id]?.task = nil }
                    }
                state.runs[run.id] = following
            }
            defer { state.hasNews = false }
            state.rest = state.hasNews ? nil : Task { await pace.pause() }
            return state.rest
        }
        guard let rest else { return }
        await withTaskCancellationHandler {
            await rest.value
        } onCancel: {
            rest.cancel()
        }
        state.withLock { $0.rest = nil }
    }

    private func hear(_ word: String, of run: String) {
        state.withLock { state in
            if state.runs[run]?.heard.insert(word).inserted == true { Self.wake(&state) }
        }
    }

    /// Ends the rest, or has the next one skipped when a poll goes on, as that one may have missed the news.
    func wake() { state.withLock { Self.wake(&$0) } }

    private static func wake(_ state: inout State) {
        if let rest = state.rest { rest.cancel() } else { state.hasNews = true }
    }

    func stop() {
        state.withLock { state in
            state.isStopped = true
            for following in state.runs.values { following.task?.cancel() }
            state.runs = [:]
        }
    }
}
