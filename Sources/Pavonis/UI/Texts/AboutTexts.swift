/// The window « À propos de Pavonis ». The state of the core that it shares with the main window is in `ConnectionTexts`.
enum AboutTexts {
    static func coreCannotStart(_ reason: String) -> String {
        translated(
            french: "Herdr Core ne démarre pas, nouvel essai… \(reason)",
            english: "Herdr Core does not start, trying again… \(reason)")
    }
    static func offline(_ reason: String) -> String {
        translated(french: "Hors ligne, nouvel essai… \(reason)", english: "Offline, trying again… \(reason)")
    }
    static var fonts: String {
        translated(
            french: "Polices Geist et JetBrains Mono\nsous licence OFL",
            english: "Geist and JetBrains Mono fonts\nunder the OFL license")
    }
    /// The logos of the agents only say which program a session runs.
    static var trademarks: String {
        translated(
            french: "Les noms et logos des agents appartiennent à leurs propriétaires.\n"
                + "Pavonis n’est affilié à aucun d’eux.",
            english: "The names and logos of the agents belong to their owners.\n"
                + "Pavonis is not affiliated with any of them.")
    }
}
