/// The notes on the lines of a diff, and the message that gives them to an agent.
enum NotesTexts {
    static var note: String { translated(french: "Note", english: "Note") }
    static var lineHasChanged: String {
        translated(french: "Cette ligne a changé depuis.", english: "This line has changed since.")
    }
    static var placeholder: String {
        translated(
            french: "Ce que l’agent doit savoir de cette ligne…",
            english: "What the agent should know about this line…")
    }
    static func spokenEditor(line: Int) -> String {
        // With the groups of digits of the language, as VoiceOver was given them.
        let line = line.formatted(.number.locale(AppLanguage.current.locale))
        return translated(french: "Note sur la ligne \(line)", english: "Note on line \(line)")
    }
    static var keptOnThisMac: String { translated(french: "Gardée sur ce Mac", english: "Kept on this Mac") }
    static var closeNote: String {
        translated(french: "Fermer la note, qui est gardée (⌘↩)", english: "Close the note, which is kept (⌘↩)")
    }

    static var notes: String { translated(french: "Notes", english: "Notes") }
    static func spokenNotes(_ count: Int) -> String {
        translated(french: "Notes, \(count)", english: "Notes, \(count)")
    }
    static var noNote: String {
        translated(
            french: "Aucune note. Clique sur le + à gauche d’une ligne, ou appuie sur N dans le diff.",
            english: "No note. Click the + to the left of a line, or press N in the diff.")
    }
    static var list: String { translated(french: "Liste des notes", english: "List of notes") }
    static var fileIsGone: String {
        translated(
            french: "Ce fichier n’est plus dans les modifications : la note ne sera pas envoyée.",
            english: "This file is no longer in the changes: the note will not be sent.")
    }
    static var fileHasChanged: String {
        translated(french: "Le fichier a changé depuis.", english: "The file has changed since.")
    }
    static var deleteNote: String { translated(french: "Supprimer la note", english: "Delete the note") }

    /// In place of the name of an agent.
    static var theAgent: String { translated(french: "l’agent", english: "the agent") }
    static var openChangesOfAgent: String {
        translated(
            french: "Ouvre les modifications d’un agent pour lui envoyer tes notes.",
            english: "Open the changes of an agent to send it your notes.")
    }
    static func continueWith(_ agent: String) -> String {
        translated(french: "Continuer avec \(agent)", english: "Continue with \(agent)")
    }
    static func count(_ count: Int) -> String {
        translatedPlural(
            count: count, french: (singular: "\(count) note", plural: "\(count) notes"),
            english: (singular: "\(count) note", plural: "\(count) notes"))
    }
    static func send(_ count: Int, to agent: String) -> String {
        let notes = Self.count(count)
        return translated(
            french: "Envoyer \(notes) à \(agent), en un message", english: "Send \(notes) to \(agent), in one message")
    }
    static func typeTo(_ agent: String) -> String {
        translated(french: "Écrire à \(agent) dans son terminal", english: "Type to \(agent) in its terminal")
    }
    static func sending(_ count: Int) -> String {
        let notes = Self.count(count)
        return translated(french: "Envoi de \(notes)…", english: "Sending \(notes)…")
    }
    static func sent(_ count: Int, to agent: String) -> String {
        translatedPlural(
            count: count,
            french: (singular: "\(count) note envoyée à \(agent)", plural: "\(count) notes envoyées à \(agent)"),
            english: (singular: "\(count) note sent to \(agent)", plural: "\(count) notes sent to \(agent)"))
    }
    static var viewTerminal: String { translated(french: "Voir le terminal", english: "View the terminal") }

    // MARK: The message to the agent

    static func messageStart(_ count: Int) -> String {
        translatedPlural(
            count: count,
            french: (
                singular: "Voici une note de relecture sur les modifications de ce dossier. Traite-la.",
                plural: "Voici \(count) notes de relecture sur les modifications de ce dossier. Traite-les toutes."
            ),
            english: (
                singular: "Here is one review note on the changes of this folder. Address it.",
                plural: "Here are \(count) review notes on the changes of this folder. Address them all."
            ))
    }
    static func messageLine(_ number: Int, isRemoved: Bool) -> String {
        isRemoved
            ? translated(french: "ligne supprimée \(number)", english: "deleted line \(number)")
            : translated(french: "ligne \(number)", english: "line \(number)")
    }
    /// After the line of a note that could not be found again.
    static var messageFileHasChanged: String {
        translated(
            french: " quand j’ai écrit cette note (le fichier a changé depuis)",
            english: " when I wrote this note (the file has changed since)")
    }
}
