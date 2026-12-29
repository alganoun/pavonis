/// The question before a session is closed or removed from the list, and what becomes of its folder.
enum ClosingTexts {
    static func closeQuestion(_ title: String) -> String {
        translated(french: "Fermer « \(title) » ?", english: "Close “\(title)”?")
    }
    static func deleteQuestion(_ title: String) -> String {
        translated(french: "Supprimer « \(title) » ?", english: "Delete “\(title)”?")
    }

    static var closeAndDeleteFolder: String {
        translated(french: "Fermer et supprimer le dossier", english: "Close and delete the folder")
    }
    static var closeAndKeepFolder: String {
        translated(french: "Fermer et garder le dossier", english: "Close and keep the folder")
    }
    static var deleteWithFolder: String {
        translated(french: "Supprimer la session et son dossier", english: "Delete the session and its folder")
    }
    static var deleteAndKeepFolder: String {
        translated(french: "Supprimer la session, garder le dossier", english: "Delete the session, keep the folder")
    }

    static func folderCanGo(_ folder: String) -> String {
        translated(
            french: "Son dossier « \(folder) » n’a aucun travail à garder. Sa branche reste, avec ses commits. "
                + "Les fichiers que git ignore partent avec le dossier.",
            english: "Its folder “\(folder)” has no work to keep. Its branch stays, with its commits. "
                + "The files that git ignores go with the folder.")
    }
    static func folderIsKept(_ folder: String, because reason: String) -> String {
        translated(
            french: "Le dossier « \(folder) » est gardé : \(reason).",
            english: "The folder “\(folder)” is kept: \(reason).")
    }
    static func endedWithFolderKept(_ folder: String, because reason: String) -> String {
        translated(
            french: "La session est terminée, et le dossier « \(folder) » est gardé : \(reason).",
            english: "The session has ended, and the folder “\(folder)” is kept: \(reason).")
    }
    static var programStillWorks: String {
        translated(
            french: "Son programme travaille encore et sera arrêté.",
            english: "Its program is still working and will be stopped.")
    }

    // Why a folder is kept.
    static var holdsWork: String {
        translated(
            french: "il contient du travail non commité, ou des commits sans branche",
            english: "it holds work that is not committed, or commits without a branch")
    }
    static var isShared: String {
        translated(french: "une autre session y travaille", english: "another session works there")
    }
    static func isUnreadable(_ words: String) -> String {
        translated(
            french: "git ne peut pas dire ce qu’il contient (\(words))",
            english: "git cannot say what it holds (\(words))")
    }
}
