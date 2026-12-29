/// The bar under the changes, which goes through the files of a review.
enum ReviewBarTexts {
    static func spokenPosition(_ number: Int, of count: Int) -> String {
        // With the groups of digits of the language, as VoiceOver was given them.
        let locale = AppLanguage.current.locale
        let (number, count) = (number.formatted(.number.locale(locale)), count.formatted(.number.locale(locale)))
        return translated(french: "Fichier \(number) sur \(count)", english: "File \(number) of \(count)")
    }
    static var noFileShown: String { translated(french: "Aucun fichier affiché", english: "No file shown") }

    static func reviewed(_ read: Int, of total: Int) -> String {
        translatedPlural(
            count: total,
            french: (singular: "\(read) sur \(total) fichier relu", plural: "\(read) sur \(total) fichiers relus"),
            english: (singular: "\(read) of \(total) file reviewed", plural: "\(read) of \(total) files reviewed"))
    }
    static func toReviewAgain(_ count: Int) -> String {
        translated(french: " · \(count) à relire", english: " · \(count) to review again")
    }

    static var nextFile: String { translated(french: "Fichier suivant", english: "Next file") }
    static var previousFile: String { translated(french: "Fichier précédent", english: "Previous file") }
    static var next: String { translated(french: "Suivant", english: "Next") }
    static var previous: String { translated(french: "Précédent", english: "Previous") }

    static var reviewedButton: String { translated(french: "Relu", english: "Reviewed") }
    static var reviewedAndNext: String { translated(french: "Relu et suivant", english: "Reviewed, next") }
    static var markAsReviewed: String { translated(french: "Marquer comme relu (V)", english: "Mark as reviewed (V)") }
    static var markAsReviewedAndGoOn: String {
        translated(
            french: "Marquer comme relu et passer au suivant (V)", english: "Mark as reviewed and go to the next (V)")
    }
}
