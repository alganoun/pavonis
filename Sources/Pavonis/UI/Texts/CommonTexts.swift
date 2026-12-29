/// The words that several screens share.
enum CommonTexts {
    static var cancel: String { translated(french: "Annuler", english: "Cancel") }
    static var chooseFolder: String { translated(french: "Choisir…", english: "Choose…") }
    static var close: String { translated(french: "Fermer", english: "Close") }
    static var create: String { translated(french: "Créer", english: "Create") }
    static var delete: String { translated(french: "Supprimer", english: "Delete") }
    static var save: String { translated(french: "Enregistrer", english: "Save") }
    static var startAgain: String { translated(french: "Relancer", english: "Start again") }
    static var tryAgain: String { translated(french: "Réessayer", english: "Try again") }
    static var understood: String { translated(french: "OK", english: "OK") }

    static var newAgent: String { translated(french: "Nouvel agent", english: "New agent") }
    static var newAgentWithMore: String { translated(french: "Nouvel agent…", english: "New agent…") }
    static var newTerminal: String { translated(french: "Nouveau terminal", english: "New terminal") }

    /// In place of the name of a space, for the sessions that belong to none.
    static var outsideSpaces: String { translated(french: "Hors espace", english: "Outside a space") }
    static var noSession: String { translated(french: "Aucune session", english: "No session") }
}
