/// The page with the agents of every space.
enum ActivityTexts {
    static var title: String { translated(french: "Activité", english: "Activity") }
    static var allSpaces: String { translated(french: "/ Tous les espaces", english: "/ All spaces") }
    static var agentActivity: String { translated(french: "Activité des agents", english: "Agent activity") }
    static func spaces(_ count: Int) -> String {
        translatedPlural(
            count: count, french: ("\(count) espace", "\(count) espaces"),
            english: ("\(count) space", "\(count) spaces"))
    }
    static var noAgent: String {
        translated(french: "Aucun agent dans tes espaces.", english: "No agent in your spaces.")
    }

    static var live: String { translated(french: "En direct", english: "Live") }
    /// Short: macOS hides what does not fit in the title bar.
    static func lastState(at time: String) -> String {
        translated(french: "Dernier état reçu à \(time)", english: "Last state at \(time)")
    }
    static var connecting: String { translated(french: "Connexion…", english: "Connecting…") }

    static var answer: String { translated(french: "Répondre", english: "Answer") }
    static func answer(_ title: String) -> String {
        translated(french: "Répondre à \(title)", english: "Answer \(title)")
    }
    static var questionIsInTerminal: String {
        translated(french: "Sa question est dans son terminal.", english: "Its question is in its terminal.")
    }

    // The groups of those that wait for no answer.
    static var errors: String { translated(french: "Erreurs", english: "Errors") }
    static var working: String { translated(french: "En cours", english: "Working") }
    static var done: String { translated(french: "Terminés", english: "Done") }
    static var idle: String { translated(french: "Inactifs", english: "Idle") }
    static var withoutStatus: String { translated(french: "Sans statut", english: "No status") }
    static var ended: String { translated(french: "Sessions terminées", english: "Ended sessions") }

    // The button of a row.
    static var watch: String { translated(french: "Voir", english: "View") }
    static var examine: String { translated(french: "Examiner", english: "Review") }
    static var resume: String { translated(french: "Reprendre", english: "Resume") }

    static var justNow: String { translated(french: "à l’instant", english: "just now") }
    static func ago(_ duration: String) -> String {
        translated(french: "il y a \(duration)", english: "\(duration) ago")
    }
    static func minutes(_ count: Int) -> String { translated(french: "\(count) min", english: "\(count) min") }
    static func hours(_ count: Int) -> String { translated(french: "\(count) h", english: "\(count) h") }
    static func days(_ count: Int) -> String { translated(french: "\(count) j", english: "\(count) d") }
}
