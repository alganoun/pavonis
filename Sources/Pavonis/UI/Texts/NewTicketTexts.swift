/// The sheet that creates a ticket.
enum NewTicketTexts {
    static var newTicket: String { translated(french: "Nouveau ticket", english: "New ticket") }
    static var title: String { translated(french: "Titre", english: "Title") }
    static var description: String { translated(french: "Description", english: "Description") }
    static var goal: String { translated(french: "Epic ou milestone", english: "Epic or milestone") }
    /// No label, epic or milestone.
    static var none: String { translated(french: "Aucun", english: "None") }
    static func labelsToSend(_ labels: String) -> String {
        translated(french: "Labels envoyés : \(labels)", english: "Labels sent: \(labels)")
    }
    static var creating: String { translated(french: "Création du ticket…", english: "Creating the ticket…") }
    static var create: String { translated(french: "Créer le ticket", english: "Create the ticket") }
}
