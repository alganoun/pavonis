import CloudAgents

/// The cloud agents in the sidebar, and what every screen calls their statuses.
enum CloudListTexts {
    static var cloud: String { translated(french: "Cloud", english: "Cloud") }

    // The line under the agents of a repository: its service, then how recent they are.
    static func readAt(_ service: String, _ time: String) -> String {
        translated(french: "\(service) · \(time)", english: "\(service) · \(time)")
    }
    /// A forge is asked from time to time. Cursor also sends live events.
    static func readPeriodically(_ service: String, _ time: String) -> String {
        translated(french: "\(service) · périodique · \(time)", english: "\(service) · periodic · \(time)")
    }
    static var reading: String { translated(french: "lecture…", english: "reading…") }
    static func problem(_ service: String, _ problem: String) -> String {
        translated(french: "\(service) · \(problem)", english: "\(service) · \(problem)")
    }
    static func problem(_ service: String, _ problem: String, lastReadAt time: String) -> String {
        translated(
            french: "\(service) · \(problem) · état de \(time)", english: "\(service) · \(problem) · as of \(time)")
    }
    static func asksToWait(_ service: String, until time: String) -> String {
        translated(
            french: "\(service) demande d’attendre jusqu’à \(time).",
            english: "\(service) asks you to wait until \(time).")
    }

    static var noToken: String { translated(french: "aucun token", english: "no token") }
    static var noKey: String { translated(french: "aucune clé", english: "no key") }
    static var keychainClosed: String { translated(french: "Trousseau fermé", english: "Keychain closed") }
    static var accessDenied: String { translated(french: "accès refusé", english: "access denied") }
    static var projectNotFound: String { translated(french: "projet introuvable", english: "project not found") }
    static var unreachable: String { translated(french: "injoignable", english: "unreachable") }
    static var tooManyRequests: String { translated(french: "trop de demandes", english: "too many requests") }
    static var unexpectedAnswer: String { translated(french: "réponse inattendue", english: "unexpected answer") }

    /// In a row, in place of the status of an agent that waits.
    static var answer: String { translated(french: "Répondre", english: "Answer") }
}

extension CloudAgentStatus {
    var words: String {
        switch self {
        case .queued: translated(french: "En file", english: "Queued")
        case .running: translated(french: "En cours", english: "Running")
        case .finished: StatusTexts.done
        case .needsInput: StatusTexts.waiting
        case .error: StatusTexts.error
        case .cancelled: translated(french: "Annulé", english: "Canceled")
        case .unknown: translated(french: "Inconnu", english: "Unknown")
        }
    }
}
