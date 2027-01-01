/// The page of one cloud agent, without the field that answers it.
enum CloudAgentTexts {
    static var myCloudAgents: String { translated(french: "Mes agents cloud", english: "My cloud agents") }
    static var linkedTicket: String { translated(french: "Ticket lié", english: "Linked ticket") }
    static func openTicket(_ number: String) -> String {
        translated(french: "Ouvrir le ticket #\(number)", english: "Open ticket #\(number)")
    }
    static var isNoLongerFollowed: String {
        translated(french: "Cet agent n’est plus suivi.", english: "This agent is no longer followed.")
    }

    static var followedOnGitLab: String {
        translated(french: "Suivi GitLab · périodique", english: "GitLab updates · periodic")
    }
    static var followedOnCursor: String { translated(french: "Suivi Cursor", english: "Cursor updates") }

    static var lastComment: String { translated(french: "Dernier commentaire", english: "Last comment") }
    static var lastMessage: String { translated(french: "Dernier message", english: "Last message") }
    static var noCommentYet: String {
        translated(
            french: "L’agent n’a pas encore écrit de commentaire.", english: "The agent has not written a comment yet.")
    }
    static var noMessage: String { translated(french: "Aucun message.", english: "No message.") }

    static var links: String { translated(french: "Liens", english: "Links") }
    static func ticket(_ number: String) -> String {
        translated(french: "Ticket \(number)", english: "Ticket \(number)")
    }
    static var agentInCursor: String { translated(french: "Agent dans Cursor", english: "Agent in Cursor") }
    static func pullRequest(_ number: Int) -> String {
        translated(french: "Pull request #\(number)", english: "Pull request #\(number)")
    }
    static func mergeRequest(_ number: Int) -> String {
        translated(french: "Merge request !\(number)", english: "Merge request !\(number)")
    }

    static var history: String { translated(french: "Historique", english: "History") }
    static var noKnownChange: String { translated(french: "Aucun changement connu.", english: "No known change.") }
    static var today: String { translated(french: "Aujourd’hui", english: "Today") }
    static func inLocalTime(_ day: String) -> String {
        translated(french: "\(day) · heure locale", english: "\(day) · local time")
    }

    static var ticketLabels: String { translated(french: "Labels du ticket", english: "Labels of the ticket") }
    static func triggeredToday(at time: String) -> String {
        translated(
            french: "Label déclencheur posé par moi à \(time).", english: "Trigger label added by me at \(time).")
    }
    static func triggered(on dayAndTime: String) -> String {
        translated(
            french: "Label déclencheur posé par moi le \(dayAndTime).",
            english: "Trigger label added by me on \(dayAndTime).")
    }
}
