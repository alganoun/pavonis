import Foundation
import GitLab
import Synchronization

/// The agents that the user started on the issues of a GitLab project, followed through their labels. It only reads.
public struct GitLabLabelProvider: CloudAgentProvider {
    public let name: String
    private let config: LabelConfig
    private let reader: GitLabReader
    private let pace: PollingPace
    private let now: @Sendable () -> Date
    private let kept = Kept()

    /// What was read and holds until an issue changes, so that a poll where nothing did costs its searches only.
    private final class Kept: Sendable {
        struct State {
            var me: Person?
            /// By the number of the issue: how it was listed, and its agent. Without one, it is not of the user.
            var read: [Int: (issue: Issue, agent: CloudAgent?)] = [:]
        }

        let state = Mutex(State())
    }

    public init(
        config: LabelConfig, token: GitLabToken, session: URLSession = GitLabReader.session,
        pace: PollingPace = PollingPace(), now: @escaping @Sendable () -> Date = { .now }
    ) throws(GitLabProject.Mistake) {
        let project = try GitLabProject(host: config.repository.host, path: config.repository.project)
        name = "gitlab \(project.host)/\(project.path)"
        reader = GitLabReader(project: project, token: token, session: session)
        (self.config, self.pace, self.now) = (config, pace, now)
    }

    public func list() async throws(CloudAgentError) -> [CloudAgent] {
        do {
            let me = try await me()
            let issues = try await issues().sorted { $0.iid > $1.iid }
            let listed = Set(issues.map(\.iid))
            kept.state.withLock { $0.read = $0.read.filter { listed.contains($0.key) } }
            return try await Self.fewAtOnce(issues) { try await unchangedAgent(on: $0, startedBy: me) }
                .compactMap { $0 }
        } catch {
            throw CloudAgentError(reading: error)
        }
    }

    /// Reads it again whatever its issue says, and keeps it, so that the next poll does not bring the older one back.
    public func get(_ id: CloudAgent.ID) async throws(CloudAgentError) -> CloudAgent {
        guard let iid = Int(id.key) else { throw .notFound }
        let found: CloudAgent?
        do {
            let me = try await me()
            found = try await readAgent(on: reader.issue(iid), startedBy: me)
        } catch {
            throw CloudAgentError(reading: error)
        }
        guard let found else { throw .notFound }
        return found
    }

    public func launch(_ launch: CloudAgentLaunch) async throws(CloudAgentError) -> CloudAgent {
        throw .unsupported("starting an agent")
    }

    public func followUp(_ id: CloudAgent.ID, message: String) async throws(CloudAgentError) {
        throw .unsupported("answering an agent")
    }

    public func events() -> AsyncStream<CloudAgentEvent> { polled(at: pace) }

    private func me() async throws -> Person {
        if let me = kept.state.withLock({ $0.me }) { return me }
        let me = try await reader.user()
        kept.state.withLock { $0.me = me }
        return me
    }

    /// Without a request for an issue that is listed as it was.
    private func unchangedAgent(on issue: Issue, startedBy me: Person) async throws -> CloudAgent? {
        if let last = kept.state.withLock({ $0.read[issue.iid] }), last.issue == issue { return last.agent }
        return try await readAgent(on: issue, startedBy: me)
    }

    /// Each one is kept as soon as it is read, so that a list that fails halfway does not start over.
    private func readAgent(on issue: Issue, startedBy me: Person) async throws -> CloudAgent? {
        let agent = try await agent(on: issue, startedBy: me)
        kept.state.withLock { $0.read[issue.iid] = (issue, agent) }
        return agent
    }

    /// The issues that have an agent, whoever started it.
    private func issues() async throws -> [Issue] {
        let now = now()
        return try await withThrowingTaskGroup(of: [Issue].self) { group in
            for label in config.searchLabels {
                group.addTask { try await reader.issues(labelled: label, now: now) }
            }
            let found = try await group.reduce(into: [Int: Issue]()) { found, issues in
                // One that changes while it is read can differ from one label to the other.
                for issue in issues {
                    found.merge([issue.iid: issue]) { $0.updatedAt < $1.updatedAt ? $1 : $0 }
                }
            }
            return Array(found.values)
        }
    }

    /// Nil when the user did not start it. Nothing more than its labels is read of such an issue.
    private func agent(on issue: Issue, startedBy me: Person) async throws -> CloudAgent? {
        let events = try await reader.labelEvents(of: issue.iid)
        let starts = events.filter { $0.action == "add" && $0.label?.name == config.triggerLabel }
        guard let first = starts.map(\.createdAt).min(),
            let mine = starts.filter({ $0.user?.id == me.id }).map(\.createdAt).max()
        else { return nil }
        let marker = config.botMarker
        async let comment = reader.lastComment(of: issue.iid) { Self.isBot($0, marker) }
        async let requests = reader.relatedRequests(of: issue.iid)
        let request = try await Self.request(of: requests, since: first, bot: marker)
        return try await CloudAgent(
            id: .init(provider: name, key: String(issue.iid)), name: issue.title,
            status: config.status(of: issue.labels), repository: config.repository, branch: request?.sourceBranch,
            changeURL: request?.webUrl, webURL: issue.webUrl,
            lastMessage: comment.map { .init(text: $0.body, author: $0.author.name, date: $0.createdAt) },
            updatedAt: issue.updatedAt, history: config.history(of: events), labels: issue.labels, startedAt: mine)
    }

    /// Its own account, or a signature. A person who calls it is not it.
    private static func isBot(_ comment: Comment, _ marker: String) -> Bool {
        comment.author.username == marker || comment.body.contains(marker) && !comment.body.contains("@" + marker)
    }

    /// The merge request of the agent, among those that name its issue. One that was there before the agent is not its
    /// own, and no link is better than a wrong one.
    private static func request(of requests: [MergeRequest], since start: Date, bot: String) -> MergeRequest? {
        let later = requests.filter { request in request.createdAt.map { $0 >= start } ?? false }
        let ofBot = later.filter { $0.author?.username == bot }
        func rank(_ request: MergeRequest) -> (Int, Date) {
            (["opened": 2, "merged": 1][request.state] ?? 0, request.createdAt ?? .distantPast)
        }
        return (ofBot.isEmpty ? later : ofBot).max { rank($0) < rank($1) }
    }

    /// The results in the order of the items. Only a few at once: a project can have hundreds of issues with an agent.
    private static func fewAtOnce<Item: Sendable, Value: Sendable>(
        _ items: [Item], _ work: @escaping @Sendable (Item) async throws -> Value
    ) async throws -> [Value] {
        try await withThrowingTaskGroup(of: (Int, Value).self) { group in
            var values: [(Int, Value)] = []
            for (index, item) in items.enumerated() {
                if index >= 6, let value = try await group.next() { values.append(value) }
                group.addTask { try await (index, work(item)) }
            }
            for try await value in group { values.append(value) }
            return values.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }
}

extension CloudAgentError {
    /// What it means that GitLab could not be read.
    fileprivate init(reading error: any Error) {
        guard let problem = error as? GitLabProblem else {
            self =
                error is CancellationError ? .unreachable("cancelled") : .badAnswer(error.localizedDescription)
            return
        }
        self =
            switch problem {
            case .noToken, .tokenRefused, .notAllowed: .notAllowed
            case .projectNotFound: .notFound
            case .noNetwork: .unreachable("no network")
            case .unreachable: .unreachable("the server does not answer")
            case .notTrusted: .unreachable("the certificate of the server is not trusted")
            case .tooManyRequests(let until): .tooManyRequests(until: until)
            case .serverFailed(let status): .badAnswer("HTTP \(status)")
            case .moved: .badAnswer("the server sends to another address")
            case .notUnderstood: .badAnswer("not what a GitLab answers")
            case .keychain(let status): .badAnswer("Keychain error \(status)")
            }
    }
}
