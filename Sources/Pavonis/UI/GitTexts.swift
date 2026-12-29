import Foundation
import Git

/// A path as the app shows it.
private func shown(_ path: String) -> String { (path as NSString).abbreviatingWithTildeInPath }

extension GitProblem: LocalizedError {
    public var errorDescription: String? {
        let nothing = "Rien n’a été lancé."
        return switch self {
        case .noGit: "La commande « git » est introuvable dans le PATH de ton shell. \(nothing)"
        case .notARepository(let folder):
            "Le dossier « \(shown(folder)) » n’est pas dans un dépôt git : aucun dossier à part ne peut en être tiré. "
                + nothing
        case .badFolder(let folder):
            "Le dossier « \(folder) » ne convient pas : donne un chemin complet, hors du dossier principal. \(nothing)"
        case .badBranch(let branch): "git refuse « \(branch) » comme nom de branche. \(nothing)"
        case .branchExists(let branch): "La branche « \(branch) » existe déjà. Donne un autre nom. \(nothing)"
        case .folderExists(let folder, let hasWork):
            "Le dossier « \(shown(folder)) » existe déjà"
                + (hasWork ? " et contient du travail non commité" : "") + ". Donne un autre dossier. \(nothing)"
        case .unknownStart(let start):
            "git ne trouve aucune branche ni aucun commit nommé « \(start) ». \(nothing)"
        case .holdsWork(let folder):
            "Le dossier « \(shown(folder)) » est gardé : \(Closing.Reason.hasWork.text)."
        case .stayed(let folder, let branch, let reason):
            "Le dossier « \(shown(folder)) » et sa branche « \(branch) » ont été créés et n’ont pas pu être retirés. "
                + "Aucun agent n’a été lancé. git dit : \(reason)"
        case .refused(let words): "git a refusé. Il dit : \(words)"
        }
    }
}

extension TicketAgentProblem: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .noProject: "Cet espace n’a plus de projet GitLab. Rien n’a été lancé."
        case .notConfirmed: "Confirme d’abord le premier agent cloud de ce projet. Rien n’a été lancé."
        case .noCommand: "Donne la commande de l’agent. Rien n’a été lancé."
        case .unanswered(let folder, let branch):
            "Herdr Core n’a pas répondu : l’agent a peut-être démarré. Le dossier « \(shown(folder)) » et la branche "
                + "« \(branch) » ont été créés et sont gardés."
        case .folderKept(let folder, let reason):
            ClosingTexts.endedWithFolderKept(shown(folder), because: reason.text)
        }
    }
}

extension Closing.Reason {
    var text: String {
        switch self {
        case .hasWork: ClosingTexts.holdsWork
        case .shared: ClosingTexts.isShared
        case .unreadable(let words): ClosingTexts.isUnreadable(words)
        }
    }
}

extension Closing {
    /// An ended session is only removed from the list.
    @MainActor var verb: String { item.isLive ? CommonTexts.close : CommonTexts.delete }

    @MainActor var question: String {
        item.isLive ? ClosingTexts.closeQuestion(item.title) : ClosingTexts.deleteQuestion(item.title)
    }

    @MainActor var message: String {
        var lines: [String] = []
        switch folder {
        case .removable(let path):
            lines.append(ClosingTexts.folderCanGo(shown(path)))
        case .kept(let path, let reason): lines.append(ClosingTexts.folderIsKept(shown(path), because: reason.text))
        case nil: break
        }
        if item.isBusy { lines.append(ClosingTexts.programStillWorks) }
        return lines.joined(separator: "\n\n")
    }
}
