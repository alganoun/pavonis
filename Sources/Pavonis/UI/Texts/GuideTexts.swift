/// Beside the diff, the guide of a file.
enum GuideTexts {
    static var guide: String { translated(french: "Guide", english: "Guide") }
    static var noLineToExplain: String {
        translated(french: "Ce fichier n’a pas de ligne à expliquer.", english: "This file has no line to explain.")
    }
    static var chooseOneFile: String {
        translated(
            french: "Un guide explique un seul fichier. Choisis-en un.",
            english: "A guide explains one file only. Choose one.")
    }
    static var summaryIsOld: String {
        translated(
            french: "Le ticket ou d’autres fichiers ont changé depuis. Régénère le guide pour un nouveau bilan.",
            english: "The ticket or other files have changed since. Write the guide again for a new summary.")
    }

    static var fileChangedSinceGuide: String {
        translated(french: "Ce fichier a changé depuis son guide", english: "This file has changed since its guide")
    }
    static var noGuide: String {
        translated(french: "Aucun guide pour ce fichier", english: "No guide for this file")
    }
    static func isWriting(_ agent: String) -> String {
        translated(french: "\(agent) écrit le guide…", english: "\(agent) is writing the guide…")
    }
    static var noAgent: String {
        translated(
            french: "Aucun agent de ce Mac ne sait l’écrire. Installe Claude Code ou Codex.",
            english: "No agent on this Mac can write it. Install Claude Code or Codex.")
    }
    static func whatAnAgentCanDo(ticket number: Int?) -> String {
        let ticket = number.map { translated(french: " et le ticket #\($0)", english: " and ticket #\($0)") } ?? ""
        return translated(
            french: "Un agent peut expliquer pourquoi il change et quoi vérifier. Il reçoit le diff de la branche"
                + "\(ticket), sans rien pouvoir modifier. Il utilise ton abonnement.",
            english: "An agent can explain why it changes and what to check. It gets the diff of the branch"
                + "\(ticket), and it can change nothing. It uses your subscription.")
    }
    static func writeWith(_ agent: String) -> String {
        translated(french: "Écrire avec \(agent)", english: "Write with \(agent)")
    }
    static var writing: String { translated(french: "Écriture…", english: "Writing…") }
    static var writeAgain: String { translated(french: "Régénérer", english: "Write again") }
    static func with(_ agent: String) -> String { translated(french: "Avec \(agent)", english: "With \(agent)") }
    static var writeNewGuide: String {
        translated(
            french: "Écrire un nouveau guide de cette version du fichier",
            english: "Write a new guide of this version of the file")
    }

    static func fileAnalysis(by agent: String) -> String {
        translated(french: "\(agent)  ·  Analyse du fichier", english: "\(agent)  ·  File analysis")
    }
    static var why: String { translated(french: "Pourquoi ce fichier change", english: "Why this file changes") }
    static var whatChanges: String { translated(french: "Ce qui change", english: "What changes") }
    static var pointsToCheck: String { translated(french: "Points d’attention", english: "Points to check") }
    static var showLine: String { translated(french: "Montrer cette ligne", english: "Show this line") }
    static var showDeletedLine: String {
        translated(french: "Montrer cette ligne supprimée", english: "Show this deleted line")
    }
    static func spokenPoint(line number: Int, isRemoved: Bool, _ text: String) -> String {
        isRemoved
            ? translated(french: "Ligne supprimée \(number) : \(text)", english: "Deleted line \(number): \(text)")
            : translated(french: "Ligne \(number) : \(text)", english: "Line \(number): \(text)")
    }
    static func lostPoints(_ count: Int) -> String {
        translatedPlural(
            count: count,
            french: (
                singular: "\(count) point sans ligne dans ce diff n’est pas montré.",
                plural: "\(count) points sans ligne dans ce diff ne sont pas montrés."
            ),
            english: (
                singular: "\(count) point without a line in this diff is not shown.",
                plural: "\(count) points without a line in this diff are not shown."
            ))
    }
    static var ticketSummary: String { translated(french: "Bilan du ticket", english: "Ticket summary") }
    static func openTicket(_ number: Int) -> String {
        translated(french: "Ouvrir le ticket \(number) dans GitLab", english: "Open ticket \(number) in GitLab")
    }

    static func serverCannotBeTurnedOff(_ name: String) -> String {
        translated(
            french: "Le serveur MCP « \(name) » ne peut pas être coupé.",
            english: "The MCP server “\(name)” cannot be turned off.")
    }
}

extension GuideProblem {
    var words: String {
        switch self {
        case .noProgram(let agent):
            translated(
                french: "« \(agent.command) » est introuvable dans le PATH de ton shell.",
                english: "“\(agent.command)” is not in the PATH of your shell.")
        case .tooLong:
            translated(
                french: "Le diff de ce fichier est trop long pour un guide.",
                english: "The diff of this file is too long for a guide.")
        case .tooSlow:
            translated(
                french: "L’agent n’a pas répondu en cinq minutes.",
                english: "The agent did not answer within five minutes.")
        case .unreadable:
            translated(
                french: "La réponse de l’agent n’est pas un guide.", english: "The answer of the agent is not a guide.")
        case .refused(let words):
            translated(french: "L’agent a échoué. Il dit : \(words)", english: "The agent failed. It says: \(words)")
        }
    }
}
