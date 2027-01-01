/// The card of an agent that waits, in its conversation.
enum QuestionTexts {
    static var answer: String { translated(french: "Répondre", english: "Answer") }
    static var answerInTerminal: String {
        translated(french: "Répondre dans le terminal", english: "Answer in the terminal")
    }
    static var answerSent: String { translated(french: "Réponse envoyée", english: "Answer sent") }

    static func allow(_ action: String) -> String {
        translated(french: "Autoriser : \(action) ?", english: "Allow: \(action)?")
    }
    static var allow: String { translated(french: "Autoriser", english: "Allow") }
    static var allowOnce: String {
        translated(french: "Autoriser cette fois seulement", english: "Allow this time only")
    }
    static var deny: String { translated(french: "Refuser", english: "Deny") }
    static var denyAndStop: String {
        translated(
            french: "Refuser et arrêter l’agent, qui attend la suite",
            english: "Deny and stop the agent, which then waits for you")
    }
    static func reason(_ reason: String) -> String {
        translated(french: "Sa raison : \(reason)", english: "Its reason: \(reason)")
    }

    static var approvePlan: String { translated(french: "Approuver ce plan ?", english: "Approve this plan?") }
    static func askedBySubagent(_ name: String) -> String {
        translated(french: "Demandé par un sous-agent (\(name)).", english: "Asked by a subagent (\(name)).")
    }
    /// When the journal does not say what it is.
    static var isInTerminal: String {
        translated(french: "Sa question est dans son terminal.", english: "Its question is in its terminal.")
    }
}
