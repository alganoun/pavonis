/// What a session is doing, in the words that every screen uses.
enum StatusTexts {
    static var waiting: String { translated(french: "Réponse attendue", english: "Waiting for you") }
    static var working: String { translated(french: "Actif", english: "Working") }
    static var done: String { translated(french: "Terminé", english: "Done") }
    static var error: String { translated(french: "Erreur", english: "Error") }
    static var idle: String { translated(french: "Inactif", english: "Idle") }
    static var ended: String { translated(french: "Session terminée", english: "Session ended") }
}
