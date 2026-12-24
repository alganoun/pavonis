import CloudAgents
import Foundation
import GitLab
import HerdrCore

/// What is wrong or missing with the cloud agents: what happens, what to do, and the button that does it.
struct CloudAdvice: Equatable {
    enum Action: Equatable {
        /// Opens the settings, on this repository when there is one.
        case settings(Repository?)
        /// Asks again at once.
        case retry
    }

    let happens: String
    let todo: String
    var action: Action?
    /// Has the look of a warning, else of plain information.
    var isProblem = true

    static let unreadableSettings = CloudAdvice(
        happens: "Réglages des agents cloud illisibles.",
        todo: "Pavonis ne suit aucun agent. Ouvre les réglages pour trouver le fichier.", action: .settings(nil))
}

extension CloudFollowing.Problem {
    /// Nothing can be started until the user has done something.
    var blocksStarting: Bool {
        switch self {
        case .noToken, .keychain, .provider(.notAllowed), .provider(.notFound): true
        case .provider(.unreachable), .provider(.tooManyRequests), .provider(.badAnswer), .provider(.unsupported),
            .provider(.refused), .provider(.busy), .provider(.changed), .provider(.onlyPublished):
            false
        }
    }
}

extension CloudFollowing.Source {
    /// Until when its service asks to wait. Nil also for a date that means nothing, which a broken header can give.
    var waitsUntil: Date? {
        guard case .provider(.tooManyRequests(let until?)) = problem, until.timeIntervalSinceNow <= 86400 else {
            return nil
        }
        return until
    }

    /// What is wrong with it. Nil when nothing is.
    var advice: CloudAdvice? {
        guard let problem else { return nil }
        let name = service.words
        let settings = CloudAdvice.Action.settings(repository)
        switch problem {
        case .noToken:
            switch service {
            case .gitLab:
                return CloudAdvice(
                    happens: "Aucun token GitLab pour \(repository.host).",
                    todo: "Sans lui, les tickets restent en lecture seule et aucun agent n’est suivi. "
                        + "Ajoute-le dans les réglages.", action: settings)
            case .cursor:
                return CloudAdvice(
                    happens: "Aucune clé Cursor.",
                    todo: "Sans elle, Pavonis ne peut ni lancer ni suivre d’agent. Ajoute-la dans les réglages.",
                    action: settings)
            }
        case .keychain:
            return CloudAdvice(
                happens: "macOS n’a pas laissé Pavonis lire le Trousseau.",
                todo: "Réessaie, puis choisis « Toujours autoriser ».", action: .retry)
        case .provider(.notAllowed):
            switch service {
            case .gitLab:
                return CloudAdvice(
                    happens: "\(name) refuse le token.",
                    todo: "Il a peut-être expiré, ou n’a pas le droit « read_api ». Remplace-le dans les réglages.",
                    action: settings)
            case .cursor:
                return CloudAdvice(
                    happens: "\(name) refuse la clé.",
                    todo: "Elle a peut-être été supprimée. Remplace-la dans les réglages.", action: settings)
            }
        case .provider(.notFound):
            let access = service == .gitLab ? "ton token" : "ta clé"
            return CloudAdvice(
                happens: "\(name) ne trouve pas \(repository.project).",
                todo: "Vérifie son chemin dans les réglages, et que \(access) y a accès.", action: settings)
        case .provider(.unreachable):
            let todo =
                answeredAt.map {
                    "Le dernier état connu de ses agents reste affiché : \($0.dayAndTime). Pavonis réessaie tout seul."
                } ?? "Vérifie ta connexion. Pavonis réessaie tout seul."
            return CloudAdvice(happens: "\(name) ne répond pas.", todo: todo, action: .retry)
        case .provider(.tooManyRequests):
            let when = waitsUntil.map { "à \($0.clockTime)" } ?? "dans quelques minutes"
            return CloudAdvice(happens: "\(name) demande d’attendre.", todo: "Pavonis réessaiera \(when).")
        case .provider(.badAnswer), .provider(.unsupported), .provider(.refused), .provider(.busy),
            .provider(.changed), .provider(.onlyPublished):
            return CloudAdvice(
                happens: "\(name) a donné une réponse inattendue.",
                todo: "Pavonis réessaie tout seul. Si cela dure, vérifie l’hôte dans les réglages.", action: settings)
        }
    }

    /// Of one of its agents: what is wrong with the source comes first, as the status may be an old one. Only what the
    /// provider said counts: time alone never changes or qualifies a status.
    func advice(for agent: CloudAgent) -> CloudAdvice? { advice ?? statusAdvice(for: agent) }

    private func statusAdvice(for agent: CloudAgent) -> CloudAdvice? {
        switch agent.status {
        case .queued:
            // The bot takes the label off, or puts another one, when it takes the agent.
            guard case .labels(let trigger, _) = start, agent.labels.contains(trigger) else { return nil }
            return CloudAdvice(
                happens: "Le bot n’a pas encore pris ta demande.",
                todo: "Le label \(trigger) est posé, et l’agent reste en file tant que le bot ne le prend pas. "
                    + "S’il ne vient pas, vérifie que le bot du projet fonctionne.", isProblem: false)
        case .finished:
            guard service == .cursor else { return nil }
            return CloudAdvice(
                happens: "Le run est terminé.",
                todo: "Cursor ne dit jamais qu’un agent attend une réponse : lis son dernier message, il pose "
                    + "peut-être une question.", isProblem: false)
        case .error:
            let hasWritten = agent.lastMessage != nil
            let todo =
                switch service {
                case .gitLab:
                    hasWritten
                        ? "Lis son dernier commentaire, puis relance-le depuis son ticket."
                        : "Relance-le depuis son ticket."
                case .cursor:
                    hasWritten
                        ? "Lis son dernier message, puis écris-lui pour le relancer." : "Écris-lui pour le relancer."
                }
            return CloudAdvice(happens: "L’agent s’est arrêté sur une erreur.", todo: todo)
        case .cancelled:
            let todo =
                switch service {
                case .gitLab: "Relance-le depuis son ticket si le travail reste à faire."
                case .cursor: "Écris-lui pour le relancer si le travail reste à faire."
                }
            return CloudAdvice(happens: "L’agent a été annulé.", todo: todo, isProblem: false)
        case .unknown:
            let happens = "Pavonis ne sait pas où en est cet agent."
            switch service {
            case .gitLab:
                return CloudAdvice(
                    happens: happens,
                    todo: "Les labels du ticket ne correspondent à aucun statut, ou se contredisent. "
                        + "Vérifie-les dans les réglages.", action: .settings(repository))
            case .cursor:
                return CloudAdvice(happens: happens, todo: "Cursor ne donne pas son état. Ouvre l’agent dans Cursor.")
            }
        case .running, .needsInput: return nil
        }
    }
}

extension CloudFollowing {
    /// Of the whole section: why it has no agent to show.
    var advice: CloudAdvice? {
        if hasUnreadableSettings { return .unreadableSettings }
        guard hasReadSettings else { return nil }
        if sources.isEmpty {
            return CloudAdvice(
                happens: "Aucun dépôt configuré.", todo: "Active un fournisseur pour suivre des agents cloud.",
                action: .settings(nil), isProblem: false)
        }
        guard sources.allSatisfy({ $0.answeredAt != nil && $0.problem == nil && $0.agents.isEmpty }) else {
            return nil
        }
        return CloudAdvice(
            happens: "Aucun agent lancé par toi.", todo: "Ouvre un ticket, puis « Lancer un agent ».",
            isProblem: false)
    }
}

extension AppModel {
    /// Why the sheet that starts an agent from a space offers no GitLab, or no cloud at all.
    func cloudGap(for space: Space) -> CloudAdvice? {
        if cloud.hasUnreadableSettings { return .unreadableSettings }
        guard cloud.hasReadSettings, let settings = tickets.entries[space.id]?.settings else { return nil }
        let project = settings.project
        let sources = cloud.sources(of: project)
        if sources.isEmpty {
            return CloudAdvice(
                happens: "\(project.path) n’a pas d’agents cloud.",
                todo: "Active un fournisseur dans les réglages pour en lancer depuis ce ticket.",
                action: .settings(Repository(host: project.host, project: project.path)), isProblem: false)
        }
        guard !settings.allowsWriting, sources.contains(where: { $0.service == .gitLab }) else { return nil }
        return CloudAdvice(
            happens: "« Via GitLab » n’est pas proposé.",
            todo: "Autorise les changements dans « Projet GitLab… », dans le menu de l’espace.", isProblem: false)
    }

    /// What the button of an advice does.
    func act(on action: CloudAdvice.Action) {
        switch action {
        case .settings(let repository):
            openCloudSettings(on: repository.flatMap { try? GitLabProject(host: $0.host, path: $0.project) })
        case .retry: cloud.reload()
        }
    }
}
