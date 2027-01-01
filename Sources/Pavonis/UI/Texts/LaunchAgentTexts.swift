import SwiftUI

/// The sheet that starts an agent on a ticket, and the first message of this agent.
enum LaunchAgentTexts {
    static var command: String { translated(french: "Commande", english: "Command") }
    static var folder: String { translated(french: "Dossier", english: "Folder") }
    static var branch: String { translated(french: "Branche", english: "Branch") }
    static var startingFrom: String { translated(french: "À partir de", english: "Starting from") }
    static var message: String { translated(french: "Message", english: "Message") }
    static var start: String { translated(french: "Démarrer", english: "Start") }

    static var creatingFolder: String { translated(french: "Création du dossier…", english: "Creating the folder…") }
    static var readingRepository: String {
        translated(french: "Lecture du dépôt…", english: "Reading the repository…")
    }
    static var worksInNewFolder: String {
        translated(
            french: "L’agent travaille dans un nouveau dossier, sur sa branche.",
            english: "The agent works in a new folder, on its own branch.")
    }
    static func leavesOutChanges(of folder: String) -> String {
        translated(
            french: "Les changements non commités de « \(folder) » n’y seront pas.",
            english: "The changes of “\(folder)” that are not committed will not be there.")
    }
    static func branchIsTaken(_ branch: String) -> String {
        translated(
            french: "La branche « \(branch) » ou son dossier existe déjà : un autre nom est proposé.",
            english: "The branch “\(branch)” or its folder already exists: another name is suggested.")
    }
    static func noAgentStarted(_ reason: String) -> String {
        translated(french: "\(reason)\nAucun agent n’a été lancé.", english: "\(reason)\nNo agent was started.")
    }

    // MARK: Where the agent works

    static var place: String { translated(french: "Où l’agent travaille", english: "Where the agent works") }
    static var onThisMac: String { translated(french: "Sur ce Mac", english: "On this Mac") }
    static func via(_ service: String) -> String { translated(french: "Via \(service)", english: "Via \(service)") }
    static func sending(to service: String) -> String {
        translated(french: "Envoi à \(service)…", english: "Sending to \(service)…")
    }
    static var viewAgent: String { translated(french: "Voir l’agent", english: "View the agent") }
    static func isAlreadyOnTicket(_ status: String) -> String {
        translated(
            french: "Ton agent cloud est déjà sur ce ticket : \(status).",
            english: "Your cloud agent is already on this ticket: \(status).")
    }

    static func cursorWorks(in project: String, from branch: Text) -> LocalizedStringKey {
        translated(
            french: "Cursor travaille dans \(project), à partir de \(branch).",
            english: "Cursor works in \(project), starting from \(branch).")
    }
    static func cursorWorksFromDefaultBranch(in project: String) -> String {
        translated(
            french: "Cursor travaille dans \(project), à partir de la branche par défaut.",
            english: "Cursor works in \(project), starting from the default branch.")
    }
    static var cursorOpensMergeRequest: String {
        translated(
            french: "Il ouvre une merge request quand il a terminé.",
            english: "It opens a merge request when it is done.")
    }
    static var cursorUsesYourKey: String {
        translated(
            french: "L’agent utilise ta clé et compte dans ton abonnement Cursor.",
            english: "The agent uses your key and counts in your Cursor subscription.")
    }

    static func firstAddLabel(_ label: Text, to ticket: String) -> LocalizedStringKey {
        translated(
            french: "1. Poser le label \(label) sur #\(ticket).", english: "1. Add the label \(label) to #\(ticket).")
    }
    static func firstAddLabelAgain(_ label: Text, to ticket: String) -> LocalizedStringKey {
        translated(
            french: "1. Reposer le label \(label) sur #\(ticket).",
            english: "1. Add the label \(label) to #\(ticket) again.")
    }
    /// Under the first step, whose number it does not take.
    static func withTrackingLabel(_ label: Text) -> LocalizedStringKey {
        translated(
            french: "    Avec \(label), qui sert à suivre l’agent.",
            english: "    With \(label), which is used to follow the agent.")
    }
    static func thenBotStarts(in project: String) -> String {
        translated(
            french: "2. Le bot du projet \(project) lance l’agent.",
            english: "2. The bot of the project \(project) starts the agent.")
    }
    static var worksOnGitLab: String {
        translated(
            french: "L’agent travaille sur GitLab, pas sur ce Mac. Sa page le suit.",
            english: "The agent works on GitLab, not on this Mac. Its page follows it.")
    }

    // MARK: The first cloud agent of a project

    static func confirmFirstCursorAgent(in project: String) -> String {
        translated(
            french: "Lancer un premier agent Cursor dans \(project) ?",
            english: "Start a first Cursor agent in \(project)?")
    }
    static func confirmFirstCloudAgent(in project: String) -> String {
        translated(
            french: "Lancer un premier agent cloud dans \(project) ?",
            english: "Start a first cloud agent in \(project)?")
    }
    static func labelWillBeAdded(_ label: String, to ticket: Int, on host: String) -> String {
        translated(
            french:
                "Le label \(label) sera posé sur le ticket #\(ticket) de \(host). Le bot de ce projet y travaillera "
                + "en ton nom. Pavonis ne le redemandera plus pour ce projet.",
            english:
                "The label \(label) will be added to ticket #\(ticket) on \(host). The bot of this project will work "
                + "on it in your name. Pavonis will not ask again for this project.")
    }
    static func messageWillBeSent(about ticket: Int, on host: String) -> String {
        translated(
            french: "Le message, avec le texte du ticket #\(ticket), sera envoyé à Cursor. L’agent travaillera sur "
                + "\(host) avec ta clé, et Cursor peut te le facturer. Pavonis ne le redemandera plus pour ce projet.",
            english: "The message, with the text of ticket #\(ticket), will be sent to Cursor. The agent will work on "
                + "\(host) with your key, and Cursor can bill you for it. Pavonis will not ask again for this project.")
    }
    static func start(in project: String) -> String {
        translated(french: "Lancer dans \(project)", english: "Start in \(project)")
    }
    static var back: String { translated(french: "Retour", english: "Back") }

    // MARK: The message to the agent

    /// Its description comes after, as it is on GitLab.
    static func workOnTicket(_ number: Int, _ title: String, _ address: String) -> String {
        translated(
            french: "Travaille sur le ticket #\(number) : \(title)\n\(address)",
            english: "Work on ticket #\(number): \(title)\n\(address)")
    }
}
