/// The menu bar. What it shares with the menu of a session or of a space is in `SessionTexts` and `SpaceTexts`.
enum MenuBarTexts {
    static var aboutPavonis: String { translated(french: "À propos de Pavonis", english: "About Pavonis") }
    static var checkForUpdates: String {
        translated(french: "Rechercher les mises à jour…", english: "Check for updates…")
    }
    static var settings: String { translated(french: "Réglages…", english: "Settings…") }
    static var newSpace: String { translated(french: "Nouvel espace…", english: "New space…") }

    static var session: String { translated(french: "Session", english: "Session") }
    static var terminals: String { translated(french: "Terminaux", english: "Terminals") }
    static var noTerminal: String { translated(french: "Aucun terminal", english: "No terminal") }
    static var space: String { translated(french: "Espace", english: "Space") }
    static var noSpace: String { translated(french: "Aucun espace", english: "No space") }

    static var go: String { translated(french: "Aller", english: "Go") }
    static var search: String { translated(french: "Rechercher", english: "Search") }
    static var changeSpace: String { translated(french: "Changer d’espace", english: "Change space") }
    static var agents: String { translated(french: "Agents", english: "Agents") }
    static var tickets: String { translated(french: "Tickets", english: "Tickets") }
    static var inbox: String { translated(french: "Inbox", english: "Inbox") }
    static var terminal: String { translated(french: "Terminal", english: "Terminal") }
    static var files: String { translated(french: "Fichiers", english: "Files") }
    static var activity: String { translated(french: "Activité", english: "Activity") }
    static var changes: String { translated(french: "Modifications", english: "Changes") }
    static var conversation: String { translated(french: "Conversation", english: "Conversation") }
    static var nextWaiting: String {
        translated(french: "Prochaine réponse attendue", english: "Next agent waiting for you")
    }
    static var previousSession: String { translated(french: "Session précédente", english: "Previous session") }
    static var nextSession: String { translated(french: "Session suivante", english: "Next session") }
    static var showTicket: String { translated(french: "Afficher le ticket", english: "Show the ticket") }
    static var hideTicket: String { translated(french: "Masquer le ticket", english: "Hide the ticket") }
    static var sessionList: String { translated(french: "Liste des sessions", english: "List of sessions") }
    static var typeInSession: String { translated(french: "Écrire dans la session", english: "Type in the session") }
}
