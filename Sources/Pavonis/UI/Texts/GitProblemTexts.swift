import Foundation
import Git

/// A path as the app shows it.
private func shown(_ path: String) -> String { (path as NSString).abbreviatingWithTildeInPath }

/// What git refused, what stopped an agent from starting, and the question before a session is closed.
enum GitProblemTexts {
    static var nothingStarted: String { translated(french: "Rien n’a été lancé.", english: "Nothing was started.") }
    static var gitNotFound: String {
        translated(
            french: "La commande « git » est introuvable dans le PATH de ton shell.",
            english: "The “git” command is not in the PATH of your shell.")
    }
    static func gitRefused(_ words: String) -> String {
        translated(french: "git a refusé. Il dit : \(words)", english: "git refused. It says: \(words)")
    }

    static func notARepository(_ folder: String) -> String {
        translated(
            french: "Le dossier « \(folder) » n’est pas dans un dépôt git : aucun dossier à part ne peut en être tiré.",
            english: "The folder “\(folder)” is not in a git repository: no separate folder can be made from it.")
    }
    static func badFolder(_ folder: String) -> String {
        translated(
            french: "Le dossier « \(folder) » ne convient pas : donne un chemin complet, hors du dossier principal.",
            english: "The folder “\(folder)” does not work: give a full path, outside the main folder.")
    }
    static func badBranch(_ branch: String) -> String {
        translated(
            french: "git refuse « \(branch) » comme nom de branche.",
            english: "git refuses “\(branch)” as a branch name.")
    }
    static func branchExists(_ branch: String) -> String {
        translated(
            french: "La branche « \(branch) » existe déjà. Donne un autre nom.",
            english: "The branch “\(branch)” already exists. Give another name.")
    }
    static func folderExists(_ folder: String, hasWork: Bool) -> String {
        let work =
            hasWork
            ? translated(
                french: " et contient du travail non commité", english: " and holds work that is not committed")
            : ""
        return translated(
            french: "Le dossier « \(folder) » existe déjà\(work). Donne un autre dossier.",
            english: "The folder “\(folder)” already exists\(work). Give another folder.")
    }
    static func unknownStart(_ start: String) -> String {
        translated(
            french: "git ne trouve aucune branche ni aucun commit nommé « \(start) ».",
            english: "git finds no branch and no commit named “\(start)”.")
    }
    static func worktreeStayed(_ folder: String, branch: String, because reason: String) -> String {
        translated(
            french: "Le dossier « \(folder) » et sa branche « \(branch) » ont été créés et n’ont pas pu être retirés. "
                + "Aucun agent n’a été lancé. git dit : \(reason)",
            english: "The folder “\(folder)” and its branch “\(branch)” were created and could not be removed. "
                + "No agent was started. git says: \(reason)")
    }

    static var noProject: String {
        translated(
            french: "Cet espace n’a plus de projet GitLab.", english: "This space no longer has a GitLab project.")
    }
    static var notConfirmed: String {
        translated(
            french: "Confirme d’abord le premier agent cloud de ce projet.",
            english: "Confirm the first cloud agent of this project first.")
    }
    static var noCommand: String {
        translated(french: "Donne la commande de l’agent.", english: "Give the command of the agent.")
    }
    static func unanswered(folder: String, branch: String) -> String {
        translated(
            french: "Herdr Core n’a pas répondu : l’agent a peut-être démarré. Le dossier « \(folder) » et la branche "
                + "« \(branch) » ont été créés et sont gardés.",
            english: "Herdr Core did not answer: the agent may have started. The folder “\(folder)” and the branch "
                + "“\(branch)” were created and are kept.")
    }
}

extension GitProblem: LocalizedError {
    public var errorDescription: String? {
        let nothing = GitProblemTexts.nothingStarted
        return switch self {
        case .noGit: "\(GitProblemTexts.gitNotFound) \(nothing)"
        case .notARepository(let folder): "\(GitProblemTexts.notARepository(shown(folder))) \(nothing)"
        case .badFolder(let folder): "\(GitProblemTexts.badFolder(folder)) \(nothing)"
        case .badBranch(let branch): "\(GitProblemTexts.badBranch(branch)) \(nothing)"
        case .branchExists(let branch): "\(GitProblemTexts.branchExists(branch)) \(nothing)"
        case .folderExists(let folder, let hasWork):
            "\(GitProblemTexts.folderExists(shown(folder), hasWork: hasWork)) \(nothing)"
        case .unknownStart(let start): "\(GitProblemTexts.unknownStart(start)) \(nothing)"
        case .holdsWork(let folder):
            ClosingTexts.folderIsKept(shown(folder), because: Closing.Reason.hasWork.text)
        case .stayed(let folder, let branch, let reason):
            GitProblemTexts.worktreeStayed(shown(folder), branch: branch, because: reason)
        case .refused(let words): GitProblemTexts.gitRefused(words)
        }
    }
}

extension TicketAgentProblem: LocalizedError {
    var errorDescription: String? {
        let nothing = GitProblemTexts.nothingStarted
        return switch self {
        case .noProject: "\(GitProblemTexts.noProject) \(nothing)"
        case .notConfirmed: "\(GitProblemTexts.notConfirmed) \(nothing)"
        case .noCommand: "\(GitProblemTexts.noCommand) \(nothing)"
        case .unanswered(let folder, let branch):
            GitProblemTexts.unanswered(folder: shown(folder), branch: branch)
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
