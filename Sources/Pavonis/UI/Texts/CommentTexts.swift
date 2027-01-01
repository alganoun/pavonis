/// The comments of a ticket, and the field that adds one.
enum CommentTexts {
    static var comments: String { translated(french: "Commentaires", english: "Comments") }
    static var reading: String { translated(french: "Lecture des commentaires…", english: "Reading the comments…") }
    static var noComment: String { translated(french: "Aucun commentaire.", english: "No comments.") }
    static func unreadable(_ count: Int) -> String {
        translatedPlural(
            count: count,
            french: ("\(count) commentaire n’a pas pu être lu.", "\(count) commentaires n’ont pas pu être lus."),
            english: ("\(count) comment could not be read.", "\(count) comments could not be read."))
    }

    static var placeholder: String { translated(french: "Ajouter un commentaire…", english: "Add a comment…") }
    static var comment: String { translated(french: "Commentaire", english: "Comment") }
    static var send: String { translated(french: "Commenter", english: "Comment") }
    static var sendAnyway: String { translated(french: "Commenter quand même", english: "Comment anyway") }
    static func withShortcut(_ title: String) -> String {
        translated(french: "\(title) (⌘↩)", english: "\(title) (⌘↩)")
    }

    static var newOnesArrived: String {
        translated(
            french: "De nouveaux commentaires sont arrivés, peut-être le tien. Relis avant de renvoyer.",
            english: "New comments have arrived, maybe yours. Read them before you send again.")
    }
    static func notSent(because reason: String) -> String {
        translated(french: "\(reason) Ton texte est gardé.", english: "\(reason) Your text is kept.")
    }
    static var sent: String { translated(french: "Envoyé", english: "Sent") }
    static var deleting: String { translated(french: "Suppression…", english: "Deleting…") }
    /// The answer may be lost, so the English does not say that the comment is still there.
    static func notDeleted(because reason: String) -> String {
        translated(french: "Suppression non confirmée. \(reason)", english: "Deletion not confirmed. \(reason)")
    }
    static var undoExplanation: String {
        translated(
            french: "Supprimer ce commentaire et reprendre son texte",
            english: "Delete this comment and take its text back")
    }
}
