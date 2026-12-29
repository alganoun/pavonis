/// The page of a ticket, and the ticket beside a terminal.
enum TicketPageTexts {
    static var activity: String { translated(french: "Activité", english: "Activity") }
    static var development: String { translated(french: "Développement", english: "Development") }
    static var properties: String { translated(french: "Propriétés", english: "Properties") }
    static var dueDate: String { translated(french: "Échéance", english: "Due date") }
    static var branch: String { translated(french: "Branche", english: "Branch") }
    static var changeLabels: String { translated(french: "Changer les labels", english: "Change the labels") }

    static func openRequest(_ number: Int) -> String {
        translated(french: "Ouvrir !\(number)", english: "Open !\(number)")
    }
    static func spokenRequest(_ number: Int, _ title: String, state: String, from source: String, to target: String)
        -> String
    {
        translated(
            french: "Merge request \(number), \(title), \(state), de \(source) vers \(target)",
            english: "Merge request \(number), \(title), \(state), from \(source) to \(target)")
    }

    static var ticketAndTerminal: String { translated(french: "Ticket + terminal", english: "Ticket + terminal") }
    static func showBeside(_ session: String) -> String {
        translated(
            french: "Afficher « \(session) » avec ce ticket à côté",
            english: "Show “\(session)” with this ticket beside")
    }

    static var backWithShortcut: String { translated(french: "Retour (Échap)", english: "Back (Esc)") }
    static var copy: String { translated(french: "Copier", english: "Copy") }
    static var copyLink: String { translated(french: "Copier le lien", english: "Copy the link") }
    static var copyNumber: String { translated(french: "Copier le numéro", english: "Copy the number") }

    // Beside a terminal.
    static func ticket(_ number: Int) -> String { translated(french: "Ticket \(number)", english: "Ticket \(number)") }
    static func reference(_ number: Int) -> String {
        translated(french: "GitLab · #\(number)", english: "GitLab · #\(number)")
    }
    static func openTicketInGitLab(_ number: Int) -> String {
        translated(french: "Ouvrir le ticket \(number) dans GitLab", english: "Open ticket \(number) in GitLab")
    }
}
