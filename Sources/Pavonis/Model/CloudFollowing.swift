import CloudAgents
import Foundation
import GitLab
import Observation

/// The cloud agents of the repositories of the settings file, for the main thread.
@MainActor
@Observable
final class CloudFollowing {
    /// Why a repository cannot be followed now.
    enum Problem: Equatable {
        case noToken
        case keychain
        case provider(CloudAgentError)
    }

    struct Source: Identifiable, Equatable {
        let repository: Repository
        /// What starts an agent on an issue.
        var triggerLabel: String
        /// What stays on the issue of every agent, when the settings have it.
        var followLabel: String?
        /// The last known ones, also when the forge could not be asked since.
        var agents: [CloudAgent] = []
        var answeredAt: Date?
        var problem: Problem?

        var id: String { "\(repository.host)/\(repository.project)" }

        /// Those that wait for an answer first, else as the provider gives them.
        var ordered: [CloudAgent] {
            agents.filter { $0.status == .needsInput } + agents.filter { $0.status != .needsInput }
        }
    }

    private(set) var sources: [Source] = []
    /// What is typed for each agent, and what became of it. Kept until Pavonis quits.
    private(set) var answers: [CloudAgent.ID: AnswerDraft] = [:]
    /// Its projects say whether the agents can be started and answered. Without it, they cannot.
    @ObservationIgnored weak var tickets: SpaceTickets?
    /// What follows each repository now.
    @ObservationIgnored private var providers: [Repository: GitLabLabelProvider] = [:]
    private(set) var hasUnreadableSettings = false
    /// Nil to follow nothing.
    private let file: URL?
    private let tokens: any TokenStore
    private let session: URLSession
    private let pace: PollingPace
    private let now: @Sendable () -> Date

    init(
        file: URL? = nil, tokens: any TokenStore = KeychainTokens(), session: URLSession = GitLabReader.session,
        pace: PollingPace = PollingPace(), now: @escaping @Sendable () -> Date = { .now }
    ) {
        (self.file, self.tokens, self.session, self.pace, self.now) = (file, tokens, session, pace, now)
    }

    /// Follows until the task is cancelled. Without a settings file, it returns at once.
    func follow() async {
        guard let file else { return }
        var configs: [LabelConfig] = []
        do {
            configs = try await SpaceTickets.away { try LabelConfig.read(file) }
            hasUnreadableSettings = false
        } catch CocoaError.fileReadNoSuchFile {
        } catch {
            hasUnreadableSettings = true
        }
        var named: Set<Repository> = []
        configs = configs.filter { named.insert($0.repository).inserted }
        sources = configs.map { config in
            var source = Source(repository: config.repository, triggerLabel: config.triggerLabel)
            if let known = sources.first(where: { $0.repository == config.repository }) {
                source = known
                source.triggerLabel = config.triggerLabel
            }
            source.followLabel = config.followLabel
            return source
        }
        await withTaskGroup(of: Void.self) { group in
            for config in configs { group.addTask { await self.follow(config) } }
        }
    }

    /// The source that has this agent.
    func source(of id: CloudAgent.ID) -> Source? { sources.first { $0.agents.contains { $0.id == id } } }

    func agent(_ id: CloudAgent.ID) -> CloudAgent? { source(of: id)?.agents.first { $0.id == id } }

    /// Reads one agent again, as when its page opens: an edited comment does not mark its issue as updated, so the polls
    /// would not see it. A failure changes nothing: the polls say what is wrong.
    func refresh(_ id: CloudAgent.ID) async {
        guard let repository = source(of: id)?.repository, let provider = providers[repository],
            let agent = try? await provider.get(id)
        else { return }
        update(repository) { source in
            if let index = source.agents.firstIndex(where: { $0.id == id }) { source.agents[index] = agent }
        }
    }

    // MARK: Starting and answering. Only a button calls these.

    /// Whether the switch of the project is on in one of the spaces.
    func canWrite(to repository: Repository) -> Bool {
        guard let project = try? GitLabProject(host: repository.host, path: repository.project) else { return false }
        return tickets?.settings(allowingToWrite: project) != nil
    }

    /// Starts an agent on an issue, or gives the one of the user that is already at work there.
    func start(on iid: Int, in repository: Repository) async throws(CloudAgentError) -> CloudAgent.ID {
        // Without a provider, there is no token to use.
        guard let provider = providers[repository] else { throw .notAllowed }
        let agent = try await provider.launch(.init(repository: repository, work: .issue(iid)))
        update(repository) { source in
            source.agents.removeAll { $0.id == agent.id }
            // The provider gives the newest issue first.
            let place = source.agents.firstIndex { (Int($0.id.key) ?? 0) < iid }
            source.agents.insert(agent, at: place ?? source.agents.count)
        }
        return agent.id
    }

    /// What the page of an agent shows of the answer to it.
    func answer(to agent: CloudAgent) -> AnswerDraft { answers[agent.id]?.now(for: agent) ?? AnswerDraft() }

    func type(_ text: String, to id: CloudAgent.ID) {
        guard let agent = agent(id) else { return }
        var draft = answer(to: agent)
        guard draft.canEdit, draft.text != text else { return }
        draft.text = text
        answers[id] = draft
    }

    /// Sends what is typed to an agent that waits for it, then reads that agent again.
    func sendAnswer(to id: CloudAgent.ID) async {
        guard let source = source(of: id), canWrite(to: source.repository), let provider = providers[source.repository],
            let agent = agent(id), agent.status == .needsInput
        else { return }
        var draft = answer(to: agent)
        guard draft.canSend else { return }
        (draft.step, draft.asked) = (.running, .init(agent))
        answers[id] = draft
        do {
            try await provider.followUp(id, message: draft.text)
            (draft.step, draft.text) = (.sent, "")
        } catch {
            draft.step = .failed(error)
        }
        answers[id] = draft
        await refresh(id)
    }

    /// Asks less often while nobody sees the window.
    func setHidden(_ isHidden: Bool) { pace.setHidden(isHidden) }

    private func follow(_ config: LabelConfig) async {
        let (repository, tokens) = (config.repository, tokens)
        do {
            let project = try GitLabProject(host: repository.host, path: repository.project)
            while !Task.isCancelled {
                if let token = try await SpaceTickets.away({ try tokens.token(for: project.host) }) {
                    let provider = try GitLabLabelProvider(
                        config: config, token: token, session: session, pace: pace, now: now,
                        writer: { [weak tickets = self.tickets] in try await tickets?.writer(to: project) })
                    providers[repository] = provider
                    for await event in provider.events() {
                        take(event, of: repository)
                        if case .failed(.notAllowed) = event { break }
                    }
                } else {
                    update(repository) { $0.problem = .noToken }
                }
                // A token that is missing or refused may be added or replaced.
                await pace.pause(slowly: true)
            }
        } catch is GitLabProject.Mistake {
            update(repository) { $0.problem = .provider(.notFound) }
        } catch {
            // Only the Keychain is left. Each try can ask the user, so there is no other.
            update(repository) { $0.problem = .keychain }
        }
    }

    private func take(_ event: CloudAgentEvent, of repository: Repository) {
        update(repository) { source in
            switch event {
            case .agents(let agents): (source.agents, source.answeredAt, source.problem) = (agents, now(), nil)
            // The agents and their time stay: a lost connection never changes a status.
            case .failed(let error): source.problem = .provider(error)
            }
        }
    }

    private func update(_ repository: Repository, _ edit: (inout Source) -> Void) {
        if let index = sources.firstIndex(where: { $0.repository == repository }) { edit(&sources[index]) }
    }
}
