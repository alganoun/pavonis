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

    static var unreadableSettings: CloudAdvice {
        CloudAdvice(
            happens: CloudAdviceTexts.settingsAreUnreadable, todo: CloudAdviceTexts.findSettingsFile,
            action: .settings(nil))
    }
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
                    happens: CloudAdviceTexts.noToken(for: repository.host), todo: CloudAdviceTexts.addToken,
                    action: settings)
            case .cursor:
                return CloudAdvice(
                    happens: CloudAdviceTexts.noCursorKey, todo: CloudAdviceTexts.addCursorKey, action: settings)
            }
        case .keychain:
            return CloudAdvice(
                happens: CloudAdviceTexts.keychainRefused, todo: CloudAdviceTexts.alwaysAllow, action: .retry)
        case .provider(.notAllowed):
            switch service {
            case .gitLab:
                return CloudAdvice(
                    happens: CloudAdviceTexts.refusesToken(name), todo: CloudAdviceTexts.replaceToken, action: settings)
            case .cursor:
                return CloudAdvice(
                    happens: CloudAdviceTexts.refusesKey(name), todo: CloudAdviceTexts.replaceKey, action: settings)
            }
        case .provider(.notFound):
            let todo =
                service == .gitLab ? CloudAdviceTexts.checkPathAndToken : CloudAdviceTexts.checkPathAndKey
            return CloudAdvice(
                happens: CloudAdviceTexts.doesNotFind(repository.project, name), todo: todo, action: settings)
        case .provider(.unreachable):
            let todo =
                answeredAt.map { CloudAdviceTexts.lastKnownState(at: $0.dayAndTime) }
                ?? CloudAdviceTexts.checkConnection
            return CloudAdvice(happens: CloudAdviceTexts.doesNotAnswer(name), todo: todo, action: .retry)
        case .provider(.tooManyRequests):
            let todo =
                waitsUntil.map { CloudAdviceTexts.triesAgain(at: $0.clockTime) } ?? CloudAdviceTexts.triesAgainInMinutes
            return CloudAdvice(happens: CloudAdviceTexts.asksToWait(name), todo: todo)
        case .provider(.badAnswer), .provider(.unsupported), .provider(.refused), .provider(.busy),
            .provider(.changed), .provider(.onlyPublished):
            return CloudAdvice(
                happens: CloudAdviceTexts.unexpectedAnswer(name), todo: CloudAdviceTexts.checkHost, action: settings)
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
                happens: CloudAdviceTexts.botHasNotStarted, todo: CloudAdviceTexts.waitsForBot(trigger),
                isProblem: false)
        case .finished:
            guard service == .cursor else { return nil }
            return CloudAdvice(
                happens: CloudAdviceTexts.runIsDone, todo: CloudAdviceTexts.mayHaveAsked, isProblem: false)
        case .error:
            let hasWritten = agent.lastMessage != nil
            let todo =
                switch service {
                case .gitLab:
                    hasWritten ? CloudAdviceTexts.readCommentThenStartAgain : CloudAdviceTexts.startAgainFromTicket
                case .cursor:
                    hasWritten ? CloudAdviceTexts.readMessageThenWrite : CloudAdviceTexts.writeToStartAgain
                }
            return CloudAdvice(happens: CloudAdviceTexts.stoppedOnError, todo: todo)
        case .cancelled:
            let todo =
                switch service {
                case .gitLab: CloudAdviceTexts.startAgainIfWorkIsLeft
                case .cursor: CloudAdviceTexts.writeIfWorkIsLeft
                }
            return CloudAdvice(happens: CloudAdviceTexts.wasCanceled, todo: todo, isProblem: false)
        case .unknown:
            let happens = CloudAdviceTexts.statusIsUnknown
            switch service {
            case .gitLab:
                return CloudAdvice(
                    happens: happens, todo: CloudAdviceTexts.checkLabels, action: .settings(repository))
            case .cursor:
                return CloudAdvice(happens: happens, todo: CloudAdviceTexts.openInCursor)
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
                happens: CloudAdviceTexts.noRepository, todo: CloudAdviceTexts.turnOnService, action: .settings(nil),
                isProblem: false)
        }
        guard sources.allSatisfy({ $0.answeredAt != nil && $0.problem == nil && $0.agents.isEmpty }) else {
            return nil
        }
        return CloudAdvice(
            happens: CloudAdviceTexts.noAgentOfYours, todo: CloudAdviceTexts.startFromTicket, isProblem: false)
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
                happens: CloudAdviceTexts.hasNoCloudAgents(project.path),
                todo: CloudAdviceTexts.turnOnServiceForTicket,
                action: .settings(Repository(host: project.host, project: project.path)), isProblem: false)
        }
        guard !settings.allowsWriting, sources.contains(where: { $0.service == .gitLab }) else { return nil }
        return CloudAdvice(
            happens: CloudAdviceTexts.gitLabIsNotOffered, todo: CloudAdviceTexts.allowChangesInProject,
            isProblem: false)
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
