/// The spaces: their selector, their menu, and the sheet and the questions about one of them.
enum SpaceTexts {
    static var changeSpace: String { translated(french: "Changer d’espace", english: "Change space") }
    static var changeSpaceWithShortcut: String {
        translated(french: "Changer d’espace (⇧⌘S)", english: "Change space (⇧⌘S)")
    }
    static var spaces: String { translated(french: "Espaces", english: "Spaces") }
    static var searchSpace: String { translated(french: "Rechercher un espace", english: "Search for a space") }
    static var noSpaceFound: String { translated(french: "Aucun espace trouvé", english: "No space found") }
    static var escapeKey: String { translated(french: "Échap", english: "Esc") }

    // What a space is doing.
    static func agentsWorking(_ count: Int) -> String {
        translatedPlural(
            count: count, french: ("\(count) agent actif", "\(count) agents actifs"),
            english: ("\(count) agent working", "\(count) agents working"))
    }
    static var noAgentWorking: String { translated(french: "Aucun agent actif", english: "No agent working") }
    static var terminalOnly: String { translated(french: "Terminal seul", english: "Terminal only") }
    static func waiting(_ count: Int) -> String {
        translatedPlural(
            count: count, french: ("\(count) réponse attendue", "\(count) réponses attendues"),
            english: ("\(count) waiting for you", "\(count) waiting for you"))
    }

    static func actions(of name: String) -> String {
        translated(french: "Actions de l’espace « \(name) »", english: "Actions of the space “\(name)”")
    }
    static var edit: String { translated(french: "Modifier…", english: "Edit…") }
    static var gitLabProject: String { translated(french: "Projet GitLab…", english: "GitLab project…") }
    static var moveUp: String { translated(french: "Monter", english: "Move up") }
    static var moveDown: String { translated(french: "Descendre", english: "Move down") }
    static var deleteWithQuestion: String { translated(french: "Supprimer…", english: "Delete…") }

    static var newSpace: String { translated(french: "Nouvel espace", english: "New space") }
    static var editTitle: String { translated(french: "Modifier l’espace", english: "Edit the space") }

    static func deleteQuestion(_ name: String) -> String {
        translated(french: "Supprimer l’espace « \(name) » ?", english: "Delete the space “\(name)”?")
    }
    static var itsSessionGoesOn: String {
        translated(
            french: "Sa session continue de tourner et sera dans « Hors espace ».",
            english: "Its session keeps running and will be in “Outside a space”.")
    }
    static func itsSessionsGoOn(_ count: Int) -> String {
        translated(
            french: "Ses \(count) sessions continuent de tourner et seront dans « Hors espace ».",
            english: "Its \(count) sessions keep running and will be in “Outside a space”.")
    }
    static var changeFailed: String { translated(french: "Le changement a échoué", english: "The change failed") }
}
