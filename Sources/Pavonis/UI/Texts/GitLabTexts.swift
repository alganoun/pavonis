/// The words that several pages of GitLab share.
enum GitLabTexts {
    static var openInGitLab: String { translated(french: "Ouvrir dans GitLab", english: "Open in GitLab") }
    static var refresh: String { translated(french: "Actualiser", english: "Refresh") }
    static var send: String { translated(french: "Envoyer", english: "Send") }
    static var sending: String { translated(french: "Envoi…", english: "Sending…") }
    static var undo: String { translated(french: "Rétablir", english: "Undo") }

    /// The way back to the page before, whose name is given.
    static func back(to page: String) -> String { translated(french: "Retour : \(page)", english: "Back: \(page)") }

    static var status: String { translated(french: "Statut", english: "Status") }
    static var priority: String { translated(french: "Priorité", english: "Priority") }
    static var type: String { translated(french: "Type", english: "Type") }
    static var project: String { translated(french: "Projet", english: "Project") }
    static var assignee: String { translated(french: "Assigné à", english: "Assignee") }
    static var labels: String { translated(french: "Labels", english: "Labels") }
    static var nobody: String { translated(french: "Personne", english: "Nobody") }
    static var linkedAgents: String { translated(french: "Agents liés", english: "Linked agents") }

    static func updated(_ date: String) -> String {
        translated(french: "Mis à jour le \(date)", english: "Updated on \(date)")
    }
    /// The title over the advice about a problem.
    static func problem(_ title: String) -> String {
        translated(french: "GitLab · \(title)", english: "GitLab · \(title)")
    }
}
