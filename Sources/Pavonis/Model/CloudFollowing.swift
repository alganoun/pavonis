import CloudAgents
import Foundation
import GitLab
import Observation

/// The cloud agents of the repositories of the settings file, and these settings, for the main thread.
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
        /// How its agents are started.
        enum Start: Equatable {
            /// The label that a bot waits for, and the one that stays on the issue of every agent when the settings have it.
            case labels(trigger: String, follow: String?)
            case cursor(CursorConfig)
        }

        let repository: Repository
        var start: Start
        /// The last known ones, also when the forge could not be asked since.
        var agents: [CloudAgent] = []
        var answeredAt: Date?
        var problem: Problem?

        /// A repository can have both.
        struct ID: Hashable {
            let repository: Repository
            let service: CloudService
        }

        var service: CloudService { if case .cursor = start { .cursor } else { .gitLab } }
        var id: ID { ID(repository: repository, service: service) }

        /// Cursor says of no agent that it waits, but takes a message as soon as its work is over.
        func takesMessage(_ agent: CloudAgent) -> Bool {
            switch service {
            case .gitLab: agent.status == .needsInput
            case .cursor: [.finished, .error, .cancelled].contains(agent.status)
            }
        }

        /// Those that wait for an answer first, else as the provider gives them.
        var ordered: [CloudAgent] {
            agents.filter { $0.status == .needsInput } + agents.filter { $0.status != .needsInput }
        }
    }

    private(set) var sources: [Source] = []
    /// What is typed for each agent, and what became of it. Kept until Pavonis quits.
    private(set) var answers: [CloudAgent.ID: AnswerDraft] = [:]
    /// The starts that may have gone through, by their name: another try is the same start, so that none is billed twice.
    /// Kept until Pavonis quits.
    private var unconfirmed: [Source.ID: [String: CloudAgentLaunch]] = [:]
    /// Its projects say whether the agents can be started and answered. Without it, they cannot.
    @ObservationIgnored weak var tickets: SpaceTickets?
    /// What follows each source now. All those of Cursor have the same one.
    @ObservationIgnored private var providers: [Source.ID: any CloudAgentProvider] = [:]
    /// What the file says of each repository.
    private(set) var settings: [CloudSettings] = []
    private(set) var hasUnreadableSettings = false
    /// False until the settings file was read once: nothing is known to be missing before that.
    private(set) var hasReadSettings = false
    /// Another number when the settings or the Keychain changed: `follow` is then to be run again.
    private(set) var edition = 0
    /// Nil to follow nothing.
    let file: URL?
    private let tokens: any TokenStore
    /// Where the key of Cursor is, by the name of its server.
    private let keys: any TokenStore
    /// Another server than Cursor's, to try this without it.
    private let cursor: URL?
    private let session: URLSession
    private let pace: PollingPace
    private let now: @Sendable () -> Date

    init(
        file: URL? = nil, tokens: any TokenStore = KeychainTokens(),
        keys: any TokenStore = KeychainTokens(service: CursorProvider.service, name: "Cursor"), cursor: URL? = nil,
        session: URLSession = GitLabReader.session, pace: PollingPace = PollingPace(),
        now: @escaping @Sendable () -> Date = { .now }
    ) {
        (self.file, self.tokens, self.keys, self.cursor) = (file, tokens, keys, cursor)
        (self.session, self.pace, self.now) = (session, pace, now)
    }

    /// Follows until the task is cancelled. Without a settings file, it returns at once.
    func follow() async {
        guard let file else { return }
        // They have the labels and the tokens of before.
        providers = [:]
        var settings: [CloudSettings] = []
        do {
            settings = try await SpaceTickets.away { try CloudSettings.read(file) }
            hasUnreadableSettings = false
        } catch CocoaError.fileReadNoSuchFile {
            hasUnreadableSettings = false
        } catch {
            hasUnreadableSettings = true
        }
        // Another run took over while the file was read.
        guard !Task.isCancelled else { return }
        hasReadSettings = true
        var named: Set<Repository> = []
        settings = settings.filter { named.insert($0.repository).inserted }
        self.settings = settings
        sources = settings.flatMap { entry in
            let starts: [Source.Start?] = [
                entry.labels.map { .labels(trigger: $0.triggerLabel, follow: $0.followLabel) },
                entry.cursor.map { .cursor($0) },
            ]
            return starts.compactMap(\.self).map { start in
                var source = Source(repository: entry.repository, start: start)
                if let known = sources.first(where: { $0.id == source.id }) {
                    source = known
                    source.start = start
                }
                return source
            }
        }
        let withCursor = settings.compactMap { entry in entry.cursor.map { (entry.repository, $0) } }
        await withTaskGroup(of: Void.self) { group in
            for config in settings.compactMap(\.labels) { group.addTask { await self.follow(config) } }
            if !withCursor.isEmpty {
                let repositories = Dictionary(uniqueKeysWithValues: withCursor)
                group.addTask { await self.followCursor(on: repositories) }
            }
        }
    }

    // MARK: Settings. Only a button calls these.

    /// Has `follow` read everything again.
    func reload() { edition += 1 }

    /// Writes what is wanted of a repository in the place of the entry of `old`. Nil takes that entry out.
    func save(_ new: CloudSettings?, replacing old: Repository?) async throws {
        guard let file else { throw CocoaError(.fileNoSuchFile) }
        settings = try await SpaceTickets.away { try CloudSettings.replace(old, with: new, in: file) }
        reload()
    }

    /// What the agents need in the Keychain. Its value goes there and is never given back.
    enum Secret: Hashable {
        /// The one of the tickets too.
        case gitLab(host: String)
        case cursor
    }

    private func place(of secret: Secret) -> (store: any TokenStore, account: String) {
        switch secret {
        case .gitLab(let host): (tokens, host)
        case .cursor: (keys, CursorProvider.account(on: cursor))
        }
    }

    func has(_ secret: Secret) async -> Bool {
        let (store, account) = place(of: secret)
        return await SpaceTickets.away { store.hasToken(for: account) }
    }

    func save(_ token: GitLabToken, as secret: Secret) async throws {
        let (store, account) = place(of: secret)
        try await SpaceTickets.away { try store.save(token, for: account) }
        reload()
        if case .gitLab(let host) = secret { tickets?.readAfterNewToken(for: host) }
    }

    func remove(_ secret: Secret) async throws {
        let (store, account) = place(of: secret)
        try await SpaceTickets.away { try store.remove(for: account) }
        reload()
    }

    /// Those of a project, whatever the spaces allow.
    func sources(of project: GitLabProject) -> [Source] {
        sources.filter { (try? GitLabProject(host: $0.repository.host, path: $0.repository.project)) == project }
    }

    /// The source that has this agent.
    func source(of id: CloudAgent.ID) -> Source? { sources.first { $0.agents.contains { $0.id == id } } }

    func agent(_ id: CloudAgent.ID) -> CloudAgent? { source(of: id)?.agents.first { $0.id == id } }

    /// Reads one agent again, as when its page opens: an edited comment does not mark its issue as updated, so the polls
    /// would not see it. A failure changes nothing: the polls say what is wrong.
    func refresh(_ id: CloudAgent.ID) async {
        guard let source = source(of: id)?.id, let provider = providers[source],
            let agent = try? await provider.get(id)
        else { return }
        update(source) { source in
            if let index = source.agents.firstIndex(where: { $0.id == id }) { source.agents[index] = agent }
        }
    }

    // MARK: Starting and answering. Only a button calls these.

    /// For GitLab, whether the switch of the project is on in one of the spaces. What goes to Cursor changes nothing in
    /// GitLab.
    func canWrite(to source: Source) -> Bool {
        guard source.service == .gitLab else { return true }
        let repository = source.repository
        guard let project = try? GitLabProject(host: repository.host, path: repository.project) else { return false }
        return tickets?.settings(allowingToWrite: project) != nil
    }

    /// Starts an agent, or gives the one of the user that is already at work on this issue.
    func start(
        _ work: CloudAgentLaunch.Work, named name: String? = nil, in source: Source.ID
    ) async throws(CloudAgentError) -> CloudAgent.ID {
        // Without a provider, there is no token to use.
        guard let provider = providers[source] else { throw .notAllowed }
        let launch =
            name.flatMap { unconfirmed[source]?[$0] }
            ?? CloudAgentLaunch(repository: source.repository, work: work, name: name)
        let agent: CloudAgent
        do {
            agent = try await provider.launch(launch)
        } catch {
            if let name, error.mayHaveArrived { unconfirmed[source, default: [:]][name] = launch }
            throw error
        }
        if let name { unconfirmed[source]?[name] = nil }
        update(source) { source in
            source.agents.removeAll { $0.id == agent.id }
            // As the provider gives them: the newest issue first, or the newest agent.
            var place = 0
            if case .issue(let iid) = work {
                place = source.agents.firstIndex { (Int($0.id.key) ?? 0) < iid } ?? source.agents.count
            }
            source.agents.insert(agent, at: place)
        }
        return agent.id
    }

    /// What was asked of an agent that may have started. It cannot be changed any more.
    func unconfirmedPrompt(named name: String, in source: Source.ID) -> String? {
        guard case .prompt(let text, _) = unconfirmed[source]?[name]?.work else { return nil }
        return text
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

    /// Sends what is typed to an agent that takes it, then reads that agent again.
    func sendAnswer(to id: CloudAgent.ID) async {
        guard let source = source(of: id), canWrite(to: source), let provider = providers[source.id],
            let agent = agent(id), source.takesMessage(agent)
        else { return }
        var draft = answer(to: agent)
        guard draft.canSend else { return }
        (draft.step, draft.asked) = (.running, .init(agent))
        answers[id] = draft
        let date = now()
        do {
            try await provider.followUp(id, message: draft.text)
            (draft.step, draft.text, draft.unconfirmed) = (.sent, "", [])
        } catch {
            draft.step = .failed(error)
            if error.mayHaveArrived { draft.unconfirmed.append(date) }
        }
        answers[id] = draft
        await refresh(id)
    }

    /// Asks less often while nobody sees the window.
    func setHidden(_ isHidden: Bool) { pace.setHidden(isHidden) }

    private func follow(_ config: LabelConfig) async {
        let (repository, tokens) = (config.repository, tokens)
        let source = Source.ID(repository: repository, service: .gitLab)
        do {
            let project = try GitLabProject(host: repository.host, path: repository.project)
            try await follow([source]) {
                try tokens.token(for: project.host)
            } provider: { token in
                try GitLabLabelProvider(
                    config: config, token: token, session: session, pace: pace, now: now,
                    writer: { [weak tickets = self.tickets] in try await tickets?.writer(to: project) })
            }
        } catch is GitLabProject.Mistake {
            update(source) { $0.problem = .provider(.notFound) }
        } catch {
            guard !Task.isCancelled else { return }
            // Only the Keychain is left. Each try can ask the user, so there is no other.
            update(source) { $0.problem = .keychain }
        }
    }

    /// One key opens them all, and one list has all their agents.
    private func followCursor(on repositories: [Repository: CursorConfig]) async {
        let ids = repositories.keys.map { Source.ID(repository: $0, service: .cursor) }
        let (keys, host) = (keys, CursorProvider.account(on: cursor))
        do {
            try await follow(ids) {
                try keys.token(for: host)
            } provider: { key in
                CursorProvider(
                    repositories: repositories, key: key, server: cursor, session: session, pace: pace, now: now)
            }
        } catch {
            guard !Task.isCancelled else { return }
            for id in ids { update(id) { $0.problem = .keychain } }
        }
    }

    /// Follows what one token opens. Fails when the token cannot be read, or the provider cannot be made.
    private func follow(
        _ ids: [Source.ID], token: @escaping @Sendable () throws -> GitLabToken?,
        provider: (GitLabToken) throws -> any CloudAgentProvider
    ) async throws {
        while !Task.isCancelled {
            let token = try await SpaceTickets.away(token)
            // The Keychain can take its time, and the settings can change meanwhile.
            guard !Task.isCancelled else { return }
            if let token {
                let provider = try provider(token)
                for id in ids { providers[id] = provider }
                for await event in provider.events() {
                    for id in ids { take(event, of: id) }
                    if case .failed(.notAllowed) = event { break }
                }
            } else {
                for id in ids { update(id) { $0.problem = .noToken } }
            }
            // A token that is missing or refused may be added or replaced.
            await pace.pause(slowly: true)
        }
    }

    private func take(_ event: CloudAgentEvent, of id: Source.ID) {
        update(id) { source in
            switch event {
            case .agents(let agents):
                source.agents = agents.filter { $0.repository == id.repository }
                (source.answeredAt, source.problem) = (now(), nil)
            // The agents and their time stay: a lost connection never changes a status.
            case .failed(let error): source.problem = .provider(error)
            }
        }
    }

    private func update(_ id: Source.ID, _ edit: (inout Source) -> Void) {
        if let index = sources.firstIndex(where: { $0.id == id }) { edit(&sources[index]) }
    }
}
