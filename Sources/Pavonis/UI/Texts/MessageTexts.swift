/// The field under a conversation, and why its message or the notes on the changes could not be sent.
enum MessageTexts {
    static var typeToAgent: String { translated(french: "Écrire à l’agent", english: "Type to the agent") }
    static var typeToAgentHere: String { translated(french: "Écrire à l’agent…", english: "Type to the agent…") }
    static var addDetail: String { translated(french: "Ajouter une précision…", english: "Add a detail…") }
    static var spokenMessage: String { translated(french: "Message", english: "Message") }
    static var sendWithShortcut: String { translated(french: "Envoyer (⌘↩)", english: "Send (⌘↩)") }
    static var stop: String { translated(french: "Arrêter", english: "Stop") }
    static var stopWithShortcut: String {
        translated(french: "Arrêter l’agent (⌘.)", english: "Stop the agent (⌘.)")
    }
    static var answerFirst: String {
        translated(french: "Réponds d’abord à sa question.", english: "Answer its question first.")
    }
}

extension MessageDraft.Problem {
    var words: String {
        switch self {
        case .halfTyped:
            translated(
                french: "Pas envoyé : le champ du terminal n’est pas vide. Envoie ou efface d’abord son texte.",
                english: "Not sent: the field of the terminal is not empty. Send or clear its text first.")
        case .waiting:
            translated(
                french: "Pas envoyé : réponds d’abord à sa question.", english: "Not sent: answer its question first.")
        case .command:
            translated(
                french: "Pas envoyé : une commande se tape dans le terminal.",
                english: "Not sent: commands are typed in the terminal.")
        case .disconnected:
            translated(
                french: "Connexion perdue. Vérifie le terminal avant de renvoyer.",
                english: "Connection lost. Check the terminal before you send again.")
        case .other(let reason): translated(french: "Pas envoyé. \(reason)", english: "Not sent. \(reason)")
        }
    }
}
