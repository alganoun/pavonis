import Foundation
import GitLab

/// What the sheet that starts an agent on a ticket holds.
struct TicketAgent: Equatable {
    var command = AgentCommand.claudeCode
    /// As shown, with `~`.
    var folder: String
    var branch: String
    /// What the branch starts from.
    var start: String
    /// The first message of the agent.
    var message: String

    /// Of a branch, when its title is a long one.
    private static let longestBranch = 50

    /// As GitLab names the branch of a ticket, `1842-autoriser-le-remboursement-partiel`, and `ticket/1842` when that
    /// name would not say the number.
    static func branch(for iid: Int, title: String) -> String {
        let latin = title.applyingTransform(StringTransform("Any-Latin; Latin-ASCII"), reverse: false) ?? title
        let words = latin.lowercased().split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        var name = "\(iid)"
        for word in words {
            guard name.count + 1 + word.count <= longestBranch else { break }
            name += "-" + word
        }
        // A first word too long to fit is cut, rather than lost.
        if name == "\(iid)", let first = words.first { name += "-" + first.prefix(longestBranch - name.count - 1) }
        return TicketChoice.number(inBranch: name) == iid ? name : "ticket/\(iid)"
    }

    /// Beside the main worktree of the repository.
    static func folder(for iid: Int, beside repository: String) -> String { "\(repository)-\(iid)" }

    static func message(for issue: Issue) -> String {
        let first = "Travaille sur le ticket #\(issue.iid) : \(issue.title)\n\(issue.webUrl.absoluteString)"
        let description = issue.description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return description.isEmpty ? first : "\(first)\n\n\(description)"
    }
}

/// The draft of an agent on a ticket, with what its sheet says of it.
struct AgentDraft: Equatable {
    var agent: TicketAgent
    /// The folder of the space, when what is not committed there will not be in the new one.
    var leftOut: String?
    /// The usual branch, when another is proposed because it or its folder is there already.
    var taken: String?
}

/// A session that is about to be closed, with what becomes of the folder that Pavonis made for it.
struct Closing {
    enum Folder: Equatable {
        case removable(String)
        case kept(String, Reason)
    }

    enum Reason: Equatable {
        case hasWork
        /// Another running session works there.
        case shared
        /// Git cannot say what it holds.
        case unreadable(String)
    }

    let item: SessionItem
    /// Nil without one.
    var folder: Folder?
}

/// What stops an agent on a ticket, or the removal of its folder, beside what git and the core say.
enum TicketAgentProblem: Error, Equatable {
    case noProject, noCommand
    /// A first cloud agent in a project, which the user has not confirmed.
    case notConfirmed
    /// The core may have started it, so its folder and its branch stay.
    case unanswered(folder: String, branch: String)
    /// Asked to be removed, and kept after all.
    case folderKept(String, Closing.Reason)
}
