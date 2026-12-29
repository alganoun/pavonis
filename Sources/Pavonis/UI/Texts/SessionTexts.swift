/// The menu of a session, and the sheets that start an agent and rename a session.
enum SessionTexts {
    static var backToReading: String { translated(french: "Repasser en lecture", english: "Back to read-only") }
    static var write: String { translated(french: "Écrire", english: "Type") }
    static var rename: String { translated(french: "Renommer…", english: "Rename…") }
    static var moveTo: String { translated(french: "Déplacer vers", english: "Move to") }
    static var closeWithQuestion: String { translated(french: "Fermer…", english: "Close…") }
    static var deleteWithQuestion: String { translated(french: "Supprimer…", english: "Delete…") }

    static var ticket: String { translated(french: "Ticket", english: "Ticket") }
    static var openTicketPage: String {
        translated(french: "Ouvrir la page du ticket", english: "Open the ticket page")
    }
    static var chooseTicket: String { translated(french: "Choisir un ticket…", english: "Choose a ticket…") }
    static var removeTicket: String { translated(french: "Retirer le ticket", english: "Remove the ticket") }
    static var followBranch: String { translated(french: "Suivre la branche", english: "Follow the branch") }

    static var command: String { translated(french: "Commande", english: "Command") }
    static var start: String { translated(french: "Démarrer", english: "Start") }
    static func place(inSpace name: String, folder: String) -> String {
        translated(french: "Dans « \(name) », \(folder)", english: "In “\(name)”, \(folder)")
    }
    static func placeOutsideSpaces(folder: String) -> String {
        translated(french: "Hors espace, \(folder)", english: "Outside a space, \(folder)")
    }
    static func commandNotFound(_ program: String) -> String {
        translated(
            french: "La commande « \(program) » est introuvable. "
                + "Vérifie son nom, ou que son dossier est dans le PATH de ton shell.",
            english: "The command “\(program)” was not found. "
                + "Check its name, or that its folder is in the PATH of your shell.")
    }

    static var renameTitle: String { translated(french: "Renommer la session", english: "Rename the session") }
    static var name: String { translated(french: "Nom", english: "Name") }
    static var titleOfProgram: String {
        translated(french: "Le titre du programme", english: "The title that the program gives")
    }
    static var saveName: String { translated(french: "Renommer", english: "Rename") }
}
