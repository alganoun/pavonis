/// What a folder changes: the list of the files and of the commits, and what is above the diff.
enum ChangesTexts {
    static var reading: String { translated(french: "Lecture des modifications…", english: "Reading the changes…") }
    static var commitChangesNoFile: String {
        translated(french: "Ce commit ne change aucun fichier.", english: "This commit changes no file.")
    }
    static var noChangeSinceLastCommit: String {
        translated(
            french: "Aucune modification depuis le dernier commit.", english: "No change since the last commit.")
    }
    static func noChange(comparedWith base: String) -> String {
        translated(french: "Aucune modification par rapport à \(base).", english: "No change compared with \(base).")
    }
    static var chooseInList: String {
        translated(french: "Choisis un fichier dans la liste.", english: "Choose a file in the list.")
    }
    static var notARepository: String {
        translated(
            french: "Ce dossier n’est pas dans un dépôt git.", english: "This folder is not in a git repository.")
    }

    static var changedFiles: String { translated(french: "Fichiers changés", english: "Changed files") }
    static var noCommitToShow: String { translated(french: "Aucun commit à montrer.", english: "No commit to show.") }
    static func noCommit(since base: String) -> String {
        translated(french: "Aucun commit depuis \(base).", english: "No commit since \(base).")
    }
    static var commits: String { translated(french: "Commits", english: "Commits") }
    static func filesTab(_ count: Int) -> String { translated(french: "Fichiers \(count)", english: "Files \(count)") }
    static func commitsTab(_ count: Int) -> String {
        translated(french: "Commits \(count)", english: "Commits \(count)")
    }

    /// The French is plural also for one line.
    static func spokenLines(added: Int, removed: Int) -> String {
        translatedPlural(
            count: added,
            french: (
                singular: "\(added) lignes ajoutées, \(removed) supprimées",
                plural: "\(added) lignes ajoutées, \(removed) supprimées"
            ),
            english: (
                singular: "\(added) line added, \(removed) removed",
                plural: "\(added) lines added, \(removed) removed"
            ))
    }
    static var binary: String { translated(french: "binaire", english: "binary") }
    static var markAsNotReviewed: String {
        translated(french: "Marquer comme non relu", english: "Mark as not reviewed")
    }
    /// The dot of a file that changed since it was reviewed.
    static var toReviewAgain: String { translated(french: "À relire", english: "To review again") }

    static var showList: String { translated(french: "Afficher la liste", english: "Show the list") }
    static var expandDiff: String { translated(french: "Agrandir le diff", english: "Expand the diff") }
    static var allFiles: String { translated(french: "Tous les fichiers", english: "All files") }
    static func fileCount(_ count: Int) -> String {
        translatedPlural(
            count: count, french: (singular: "\(count) fichier", plural: "\(count) fichiers"),
            english: (singular: "\(count) file", plural: "\(count) files"))
    }

    static var backToTerminal: String { translated(french: "Retour au terminal", english: "Back to the terminal") }
    static var backToTerminalWithShortcut: String {
        translated(french: "Retour au terminal (Échap)", english: "Back to the terminal (Esc)")
    }
    static func comparedWith(_ base: String) -> String {
        translated(french: ", comparée à \(base)", english: ", compared with \(base)")
    }
}

extension BranchReview.Problem {
    /// What the page says in place of the changes.
    var words: String {
        switch self {
        case .notARepository: ChangesTexts.notARepository
        case .noGit: GitProblemTexts.gitNotFound
        case .refused(let words): GitProblemTexts.gitRefused(words)
        }
    }
}

extension ReadingMarks.Reading {
    /// What VoiceOver adds to the row of the file.
    var words: String {
        switch self {
        case .toRead: ""
        case .read: translated(french: "relu", english: "reviewed")
        case .toReadAgain: translated(french: "à relire", english: "to review again")
        }
    }
}
