/// What a diff says between its lines, and what VoiceOver says of it.
enum DiffTexts {
    /// What to do with the files that a diff has no room for.
    static var chooseInList: String {
        translated(french: "choisis-les dans la liste", english: "choose them in the list")
    }
    static var openInGitLab: String { translated(french: "ouvre-les dans GitLab", english: "open them in GitLab") }

    static func permissions(old: String, new: String) -> String {
        translated(french: "Droits : \(old) → \(new)", english: "Permissions: \(old) → \(new)")
    }
    static var notGivenByGitLab: String {
        translated(french: "GitLab ne donne pas son diff", english: "GitLab does not give its diff")
    }
    static var binaryFile: String { translated(french: "Fichier binaire", english: "Binary file") }
    static var renamedSameContent: String {
        translated(french: "Renommé, contenu identique", english: "Renamed, same content")
    }
    static var emptyFile: String { translated(french: "Fichier vide", english: "Empty file") }
    static var noNewlineAtEnd: String {
        translated(french: "Pas de saut de ligne à la fin", english: "No newline at the end")
    }
    static func startOfDiff(read: String, of size: String) -> String {
        translated(french: "Début du diff : \(read) sur \(size)", english: "Start of the diff: \(read) of \(size)")
    }
    static func moreFiles(_ count: Int, _ whatToDo: String) -> String {
        translatedPlural(
            count: count,
            french: (
                singular: "\(count) fichier de plus : \(whatToDo)", plural: "\(count) fichiers de plus : \(whatToDo)"
            ),
            english: (singular: "\(count) more file: \(whatToDo)", plural: "\(count) more files: \(whatToDo)"))
    }

    static var writeNoteOnCursorLine: String {
        translated(french: "Écrire une note sur la ligne du curseur", english: "Write a note on the line of the cursor")
    }
    static func diffOfFile(_ name: String) -> String {
        translated(french: "Diff de \(name)", english: "Diff of \(name)")
    }
    static var diffOfAllFiles: String {
        translated(french: "Diff de tous les fichiers", english: "Diff of all files")
    }
    static func diffOfCommit(_ hash: String) -> String {
        translated(french: "Diff du commit \(hash)", english: "Diff of commit \(hash)")
    }
    static func diffOfRequest(_ number: Int) -> String {
        translated(french: "Diff de la merge request \(number)", english: "Diff of merge request \(number)")
    }
}
