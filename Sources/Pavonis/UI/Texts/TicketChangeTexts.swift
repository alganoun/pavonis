/// The bar with the change of a ticket that the user prepared, until it is sent.
enum TicketChangeTexts {
    static func change(ofTicket number: Int) -> String {
        translated(french: "Changement du ticket \(number)", english: "Change of ticket \(number)")
    }
    static func changedInGitLab(_ number: Int) -> String {
        translated(french: "#\(number) a changé dans GitLab", english: "#\(number) has changed in GitLab")
    }
    static func sent(_ number: Int) -> String {
        translated(french: "#\(number) · Envoyé", english: "#\(number) · Sent")
    }
    static var droppedBoxes: String {
        translated(
            french: "La description a changé : tes cases cochées ne seront pas envoyées.",
            english: "The description has changed: the boxes that you checked will not be sent.")
    }
    static var nothingToSend: String {
        translated(french: "Il n’y a plus rien à envoyer.", english: "There is nothing left to send.")
    }
    static var toSend: String { translated(french: "À envoyer :", english: "To send:") }
    static var notTaken: String { translated(french: "GitLab n’a pas pris :", english: "GitLab did not take:") }
    static var sendWithShortcut: String { translated(french: "Envoyer (⌘↩)", english: "Send (⌘↩)") }
    static var sendAnyway: String { translated(french: "Envoyer quand même", english: "Send anyway") }
    static func more(_ count: Int) -> String { translated(french: "et \(count) de plus", english: "and \(count) more") }

    // One line for each thing that changes.
    static func status(from old: String, to new: String) -> String {
        translated(french: "Statut : \(old) → \(new)", english: "Status: \(old) → \(new)")
    }
    static func assignee(from old: String, to new: String) -> String {
        translated(french: "Assigné à : \(old) → \(new)", english: "Assignee: \(old) → \(new)")
    }
    static func title(_ new: String) -> String { translated(french: "Titre : « \(new) »", english: "Title: “\(new)”") }
    static func milestone(from old: String, to new: String) -> String {
        translated(french: "Milestone : \(old) → \(new)", english: "Milestone: \(old) → \(new)")
    }
    static func epic(from old: String, to new: String) -> String {
        translated(french: "Epic : \(old) → \(new)", english: "Epic: \(old) → \(new)")
    }
    static func dueDate(from old: String, to new: String) -> String {
        translated(french: "Échéance : \(old) → \(new)", english: "Due date: \(old) → \(new)")
    }
    static var descriptionChanged: String { translated(french: "Description modifiée", english: "Description changed") }
    static var noGoal: String { translated(french: "aucun", english: "none") }
    static var noDate: String { translated(french: "aucune", english: "none") }
}
