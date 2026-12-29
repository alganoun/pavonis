/// The search over everything.
enum SearchTexts {
    static var searchEverything: String {
        translated(
            french: "Rechercher une session, un espace, un ticket ou un fichier",
            english: "Search for a session, a space, a ticket or a file")
    }
    static var onlyFirstFiles: String {
        translated(
            french: "Seuls les 20 000 premiers fichiers sont cherchés.",
            english: "Only the first 20,000 files are searched.")
    }
    static var noResult: String { translated(french: "Aucun résultat", english: "No result") }
    static var results: String { translated(french: "Résultats", english: "Results") }
    static func shown(_ shown: Int, of count: Int) -> String {
        let total = count.formatted(.number.locale(AppLanguage.current.locale))
        if shown >= count { return total }
        return translated(french: "\(shown) sur \(total)", english: "\(shown) of \(total)")
    }

    static var sessions: String { translated(french: "Sessions", english: "Sessions") }
    static var spaces: String { translated(french: "Espaces", english: "Spaces") }
    static var tickets: String { translated(french: "Tickets", english: "Tickets") }
    static var files: String { translated(french: "Fichiers", english: "Files") }
}
