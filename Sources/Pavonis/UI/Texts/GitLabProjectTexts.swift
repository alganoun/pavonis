import GitLab

/// The line of GitLab in the sidebar, and the sheet that chooses the project of a space.
enum GitLabProjectTexts {
    // The state of the reading, after "GitLab · ".
    static var notReadYet: String { translated(french: "pas encore lu", english: "not read yet") }
    static var reading: String { translated(french: "lecture…", english: "reading…") }
    static var upToDate: String { translated(french: "à jour", english: "up to date") }
    static var inboxIncomplete: String { translated(french: "inbox incomplète", english: "inbox incomplete") }

    static var refreshTickets: String { translated(french: "Actualiser les tickets", english: "Refresh the tickets") }
    static func lastRead(_ time: String) -> String {
        translated(french: "Derniers tickets lus : \(time).", english: "Tickets last read: \(time).")
    }
    static func ticketsRead(_ count: Int, _ time: String) -> String {
        translated(french: "\(count) tickets, lus : \(time)", english: "\(count) tickets, last read: \(time)")
    }
    static var setUpProject: String { translated(french: "Régler le projet…", english: "Set up the project…") }

    static func title(space: String) -> String {
        translated(french: "Projet GitLab de « \(space) »", english: "GitLab project of “\(space)”")
    }
    static var host: String { translated(french: "Hôte GitLab", english: "GitLab host") }
    static var hostExample: String { translated(french: "gitlab.com", english: "gitlab.com") }
    static var path: String { translated(french: "Chemin du projet", english: "Project path") }
    static var pathExample: String { translated(french: "groupe/projet", english: "group/project") }
    static var token: String { translated(french: "Token", english: "Token") }
    static var tokenExample: String { translated(french: "glpat-…", english: "glpat-…") }
    static var tokenIsInKeychain: String { translated(french: "Dans le Trousseau", english: "In the Keychain") }
    static var removeToken: String { translated(french: "Retirer", english: "Remove") }
    static var tokenExplanation: String {
        translated(
            french: "Pour lire les tickets, le droit « read_api » suffit. Pour les changer, il faut « api ». "
                + "Le token va dans le Trousseau de ce Mac.",
            english: "To read the tickets, the “read_api” scope is enough. To change them, it takes “api”. "
                + "The token goes in the Keychain of this Mac.")
    }
    static var notAToken: String {
        translated(
            french: "Ce texte ne peut pas être un token GitLab.", english: "This text cannot be a GitLab token.")
    }
    static var allowChanges: String {
        translated(french: "Autoriser les changements dans GitLab", english: "Allow changes in GitLab")
    }
    static var removeProject: String { translated(french: "Retirer le projet", english: "Remove the project") }
    static var check: String { translated(french: "Vérifier", english: "Check") }

    static var foundWithoutLabel: String {
        translated(french: "Projet trouvé, sans label.", english: "Project found, without labels.")
    }
    static var foundWithLabels: String {
        translated(
            french: "Projet trouvé. Que veulent dire ses labels ?", english: "Project found. What do its labels mean?")
    }
    static var searchLabel: String { translated(french: "Chercher un label", english: "Search for a label") }
    static var plainLabel: String { translated(french: "Simple label", english: "Plain label") }
    static var otherMeanings: String { translated(french: "Autre", english: "Other") }
}

extension GitLabProject.Mistake {
    var advice: String {
        switch self {
        case .host:
            translated(
                french: "Donne seulement le nom du serveur, comme gitlab.com.",
                english: "Give only the name of the server, such as gitlab.com.")
        case .path:
            translated(
                french: "Donne le chemin complet du projet, comme groupe/projet.",
                english: "Give the full path of the project, such as group/project.")
        case .notEncrypted:
            translated(
                french: "Pavonis n’envoie un token qu’en https.", english: "Pavonis only sends a token over https.")
        }
    }
}
