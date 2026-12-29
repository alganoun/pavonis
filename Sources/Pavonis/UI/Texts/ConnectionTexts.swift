/// What the window says in place of a session: the state of Herdr Core, or that no session is shown.
enum ConnectionTexts {
    static var coreIsStarting: String {
        translated(french: "Démarrage de Herdr Core…", english: "Starting Herdr Core…")
    }
    static var connectingToCore: String {
        translated(french: "Connexion à Herdr Core…", english: "Connecting to Herdr Core…")
    }
    static var coreCannotStartTitle: String {
        translated(french: "Herdr Core ne démarre pas", english: "Herdr Core does not start")
    }

    static var coreDoesNotAnswerTitle: String {
        translated(french: "Herdr Core ne répond pas", english: "Herdr Core does not answer")
    }
    static var coreDoesNotAnswerExplanation: String {
        translated(
            french: "Pavonis réessaie tout seul. Tes sessions s’afficheront dès qu’il répondra.",
            english: "Pavonis tries again by itself. Your sessions will show as soon as it answers.")
    }

    static var connectionLostTitle: String {
        translated(french: "Connexion interrompue", english: "Connection lost")
    }
    static func connectionLostExplanation(lastStateAt time: String) -> String {
        translated(
            french: "Dernier état reçu à \(time). Pavonis se reconnecte tout seul. "
                + "D’ici là, rien de ce que tu tapes n’est envoyé.",
            english: "Last state received at \(time). Pavonis reconnects by itself. "
                + "Until then, nothing that you type is sent.")
    }

    static var noSessionShownTitle: String {
        translated(french: "Aucune session affichée", english: "No session shown")
    }
    static var noSessionShownExplanation: String {
        translated(french: "Choisis une session dans la barre latérale.", english: "Choose a session in the sidebar.")
    }
}
