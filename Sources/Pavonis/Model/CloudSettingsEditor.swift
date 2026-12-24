import CloudAgents
import Foundation
import GitLab
import Observation

/// What the fields hold for one repository, checked before anything is written.
struct CloudDraft: Equatable {
    var host = ""
    var path = ""

    var hasLabels = false
    var trigger = ""
    var follow = ""
    var bot = ""
    /// The labels of each status, separated by commas: GitLab allows none in a label.
    private var labels: [CloudAgentStatus: String] = [:]

    var hasCursor = false
    var branch = ""
    var opensMergeRequest = true

    enum Problem: LocalizedError, Equatable {
        case project(GitLabProject.Mistake)
        case nothingOn, noTrigger, noBot, comma, branch, secret
        case twoStatuses(label: String)

        var errorDescription: String? {
            switch self {
            case .project(let mistake): mistake.advice
            case .nothingOn: "Coche « Forge labels » ou « API » pour suivre les agents de ce dépôt."
            case .noTrigger: "Donne le label déclencheur : c’est lui qui lance un agent."
            case .noBot: "Donne le compte du bot, pour reconnaître ses commentaires."
            case .comma: "Un label GitLab n’a pas de virgule. Le déclencheur et le suivi n’en ont qu’un chacun."
            case .branch: "Le nom d’une branche n’a pas d’espace."
            case .secret: "Ce texte ne peut pas être un token ni une clé."
            case .twoStatuses(let label): "« \(label) » ne peut pas vouloir dire deux statuts."
            }
        }
    }

    init(host: String = "", path: String = "") { (self.host, self.path) = (host, path) }

    init(_ settings: CloudSettings) {
        (host, path) = (settings.repository.host, settings.repository.project)
        if let config = settings.labels {
            hasLabels = true
            (trigger, follow, bot) = (config.triggerLabel, config.followLabel ?? "", config.botMarker)
            // Also those of a status without a field, so that saving does not lose them.
            for status in CloudAgentStatus.allCases {
                self[status] = config.statuses.words(for: status).joined(separator: ", ")
            }
        }
        if let config = settings.cursor {
            hasCursor = true
            (branch, opensMergeRequest) = (config.startingBranch ?? "", config.opensMergeRequest)
        }
    }

    subscript(status: CloudAgentStatus) -> String {
        get { labels[status] ?? "" }
        set { labels[status] = newValue.isEmpty ? nil : newValue }
    }

    /// Nil while its host cannot be one.
    var knownHost: String? { try? GitLabProject(host: host, path: "any/project").host }

    /// What to write. Nil when no service is on.
    func checked() throws(Problem) -> CloudSettings? {
        guard hasLabels || hasCursor else { return nil }
        let project: GitLabProject
        do { project = try GitLabProject(host: host, path: path) } catch { throw .project(error) }
        let repository = Repository(host: project.host, project: project.path)
        return CloudSettings(
            repository: repository, labels: hasLabels ? try labelConfig(for: repository) : nil,
            cursor: hasCursor ? try cursorConfig() : nil)
    }

    private func labelConfig(for repository: Repository) throws(Problem) -> LabelConfig {
        let (trigger, follow, bot) = (Self.trimmed(trigger), Self.trimmed(follow), Self.trimmed(bot))
        guard !trigger.isEmpty else { throw .noTrigger }
        guard !trigger.contains(","), !follow.contains(",") else { throw .comma }
        guard !bot.isEmpty else { throw .noBot }
        var statuses: [String: CloudAgentStatus] = [:]
        for status in CloudAgentStatus.allCases {
            for label in self[status].split(separator: ",").map({ Self.trimmed(String($0)) }) where !label.isEmpty {
                guard statuses[label] == nil || statuses[label] == status else { throw .twoStatuses(label: label) }
                statuses[label] = status
            }
        }
        return LabelConfig(
            repository: repository, triggerLabel: trigger, followLabel: follow.isEmpty ? nil : follow,
            statuses: StatusMap(statuses), botMarker: bot)
    }

    private func cursorConfig() throws(Problem) -> CursorConfig {
        let branch = Self.trimmed(branch)
        guard !branch.contains(where: \.isWhitespace) else { throw .branch }
        return CursorConfig(startingBranch: branch.isEmpty ? nil : branch, opensMergeRequest: opensMergeRequest)
    }

    private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// The settings of the cloud agents while they are changed, for the main thread. What is typed is kept until it is saved
/// or Pavonis quits.
@MainActor
@Observable
final class CloudSettingsEditor {
    enum Row: Hashable {
        case repository(Repository)
        /// The one being added.
        case new
    }

    private let cloud: CloudFollowing
    private let tickets: SpaceTickets
    /// Only those that differ from what is saved.
    private var edited: [Row: CloudDraft] = [:]
    private var picked: Row?
    /// The secrets being typed. They go to the Keychain with the rest, and are forgotten when the page closes.
    var token = ""
    var key = ""
    private(set) var isSaving = false
    private(set) var problem: String?

    init(cloud: CloudFollowing, tickets: SpaceTickets) { (self.cloud, self.tickets) = (cloud, tickets) }

    /// Those of the settings, then the projects of the spaces that have no cloud agents.
    var repositories: [Repository] {
        let saved = cloud.settings.map(\.repository)
        let projects = tickets.entries.values.map(\.settings.project)
            .map { Repository(host: $0.host, project: $0.path) }
        return saved + Set(projects).subtracting(saved).sorted { ($0.project, $0.host) < ($1.project, $1.host) }
    }

    /// The repository on screen: the first one until another is chosen, and a new one when there is none.
    var chosen: Row {
        switch picked {
        case .repository(let repository) where !repositories.contains(repository): break
        case let row?: return row
        case nil: break
        }
        return repositories.first.map(Row.repository) ?? .new
    }

    func choose(_ row: Row) {
        // A token is typed for one server.
        if row != chosen { token = "" }
        (picked, problem) = (row, nil)
    }

    func forgetSecrets() { (token, key) = ("", "") }

    /// Chooses the repository of a project, if it is in the list.
    func choose(_ project: GitLabProject) {
        let found = repositories.first { (try? GitLabProject(host: $0.host, path: $0.project)) == project }
        if let found { choose(.repository(found)) }
    }

    func settings(of row: Row) -> CloudSettings? { cloud.settings.first { row == .repository($0.repository) } }

    private func original(of row: Row) -> CloudDraft {
        if let settings = settings(of: row) { return CloudDraft(settings) }
        guard case .repository(let repository) = row else { return CloudDraft() }
        return CloudDraft(host: repository.host, path: repository.project)
    }

    var draft: CloudDraft {
        get { edited[chosen] ?? original(of: chosen) }
        set {
            guard newValue != draft else { return }
            edited[chosen] = newValue == original(of: chosen) ? nil : newValue
            problem = nil
        }
    }

    var isChanged: Bool { edited[chosen] != nil || !token.isEmpty || !key.isEmpty }

    /// What was typed for the Keychain, with where it goes.
    private func typedSecrets() throws(CloudDraft.Problem) -> [(CloudFollowing.Secret, GitLabToken)] {
        var typed: [(CloudFollowing.Secret, GitLabToken)] = []
        if !token.isEmpty {
            guard let host = draft.knownHost else { throw .project(.host) }
            guard let token = GitLabToken(token) else { throw .secret }
            typed.append((.gitLab(host: host), token))
        }
        if !key.isEmpty {
            guard let key = GitLabToken(key) else { throw .secret }
            typed.append((.cursor, key))
        }
        return typed
    }

    /// Saves the repository on screen and what was typed for the Keychain. A repository without any service leaves the
    /// settings.
    func save() async {
        guard isChanged, !isSaving else { return }
        let (row, old) = (chosen, settings(of: chosen)?.repository)
        (isSaving, problem) = (true, nil)
        defer { isSaving = false }
        do {
            // All is checked before anything is kept.
            let secrets = try typedSecrets()
            let isEdited = edited[row] != nil
            let new = isEdited ? try draft.checked() : nil
            guard !isEdited || new != nil || old != nil else { throw CloudDraft.Problem.nothingOn }
            for (secret, value) in secrets {
                // One that is there has no field: it was typed for another server.
                if await !cloud.has(secret) { try await cloud.save(value, as: secret) }
            }
            forgetSecrets()
            guard isEdited else { return }
            try await cloud.save(new, replacing: old)
            edited[row] = nil
            picked = (new?.repository ?? old).map(Row.repository)
        } catch is CloudSettings.AlreadyThere {
            problem = "Ce dépôt est déjà dans la liste."
        } catch let error as CloudDraft.Problem {
            problem = error.localizedDescription
        } catch let error as GitLabProblem {
            problem = error.keychainWords
        } catch {
            problem = "Rien n’a été enregistré. \(error.localizedDescription)"
        }
    }
}

extension GitLabProblem {
    /// Why the Keychain was not changed.
    var keychainWords: String {
        guard case .keychain(let status) = self else { return advice }
        return "macOS n’a pas laissé Pavonis changer le Trousseau (erreur \(status)). "
            + "Tu peux le faire dans l’app Trousseaux d’accès."
    }
}
