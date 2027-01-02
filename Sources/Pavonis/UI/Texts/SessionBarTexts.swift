/// Above and below the terminal: the buttons of the title bar, and the line under the session.
enum SessionBarTexts {
    static var tickets: String { translated(french: "Tickets", english: "Tickets") }
    static var mergeRequests: String { translated(french: "Merge requests", english: "Merge requests") }
    static var inbox: String { translated(french: "Inbox", english: "Inbox") }
    static var newTicket: String { translated(french: "Nouveau ticket", english: "New ticket") }
    static var addTicket: String { translated(french: "Ajouter un ticket", english: "Add a ticket") }

    static var viewDiff: String { translated(french: "Voir le diff", english: "View the diff") }
    static var viewDiffOfFile: String {
        translated(french: "Voir le diff de ce fichier", english: "View the diff of this file")
    }
    static var changes: String { translated(french: "Modifications", english: "Changes") }
    static var changesWithShortcut: String {
        translated(french: "Modifications (⇧⌘D)", english: "Changes (⇧⌘D)")
    }

    static var hideTicket: String { translated(french: "Masquer le ticket", english: "Hide the ticket") }
    static var hideTicketWithShortcut: String {
        translated(french: "Masquer le ticket (⌃⌘T)", english: "Hide the ticket (⌃⌘T)")
    }
    static func showTicketBeside(_ title: String) -> String {
        translated(
            french: "\(title)\nAfficher à côté du terminal (⌃⌘T)", english: "\(title)\nShow beside the terminal (⌃⌘T)")
    }
    static func showTicket(_ number: Int, _ title: String) -> String {
        translated(french: "Afficher le ticket \(number), \(title)", english: "Show ticket \(number), \(title)")
    }

    static var terminal: String { translated(french: "Terminal", english: "Terminal") }
    static var terminalWithShortcut: String { translated(french: "Terminal (⇧⌘L)", english: "Terminal (⇧⌘L)") }
    static var conversation: String { translated(french: "Conversation", english: "Conversation") }
    static var conversationWithShortcut: String {
        translated(french: "Conversation (⇧⌘L)", english: "Conversation (⇧⌘L)")
    }

    static var cloudAgents: String { translated(french: "Agents cloud", english: "Cloud agents") }
    static var cloudAgentSettings: String {
        translated(french: "Réglages des agents cloud", english: "Cloud agent settings")
    }
    static var closeSettings: String { translated(french: "Fermer les réglages", english: "Close the settings") }
    static var closeSettingsWithShortcut: String {
        translated(french: "Fermer les réglages (Esc)", english: "Close the settings (Esc)")
    }

    static var fullScreen: String { translated(french: "Plein écran", english: "Full screen") }
    static var leaveFullScreen: String { translated(french: "Quitter le plein écran", english: "Exit full screen") }

    static func branch(_ name: String) -> String { translated(french: "Branche \(name)", english: "Branch \(name)") }
    static var readOnly: String { translated(french: "Lecture seule", english: "Read-only") }
    static var usedElsewhere: String {
        translated(french: "Lecture seule, utilisée ailleurs", english: "Read-only, used elsewhere")
    }
    static var typeHere: String { translated(french: "Écrire ici", english: "Type here") }
}
