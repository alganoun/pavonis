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
            sources.first { $0.repository == config.repository } ?? Source(repository: config.repository)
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

    /// Asks less often while nobody sees the window.
    func setHidden(_ isHidden: Bool) { pace.setHidden(isHidden) }

    private func follow(_ config: LabelConfig) async {
        let (repository, tokens) = (config.repository, tokens)
        do {
            let project = try GitLabProject(host: repository.host, path: repository.project)
            while !Task.isCancelled {
                if let token = try await SpaceTickets.away({ try tokens.token(for: project.host) }) {
                    let provider = try GitLabLabelProvider(
                        config: config, token: token, session: session, pace: pace, now: now)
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
