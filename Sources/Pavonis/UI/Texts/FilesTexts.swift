import Files
import Foundation
import Git

/// The files of a folder: the explorer and the text of the chosen file.
enum FilesTexts {
    static var folderIsGone: String {
        translated(french: "Ce dossier n’existe plus.", english: "This folder no longer exists.")
    }
    static var folderNotAllowed: String {
        translated(
            french: "Tu n’as pas le droit de lire ce dossier.", english: "You are not allowed to read this folder.")
    }
    static var chooseInExplorer: String {
        translated(french: "Choisis un fichier dans l’explorateur.", english: "Choose a file in the Explorer.")
    }

    static func folder(_ path: String) -> String { translated(french: "Dossier \(path)", english: "Folder \(path)") }
    static func codeLanguage(_ name: String) -> String {
        translated(french: "Langage \(name)", english: "Language \(name)")
    }

    static var tooLongToCopy: String {
        translated(
            french: "Le fichier est trop long : seul son début est affiché, il n’est pas copié.",
            english: "The file is too long: only its start is shown, and it is not copied.")
    }
    static var copyText: String { translated(french: "Copier le texte", english: "Copy the text") }
    static var textCopied: String { translated(french: "Texte copié", english: "Text copied") }

    static func startOfFile(read: String, of size: String) -> String {
        translated(french: "Début du fichier : \(read) sur \(size)", english: "Start of the file: \(read) of \(size)")
    }
    static func modifiedToday(at time: String) -> String {
        translated(french: "Modifié à \(time)", english: "Modified at \(time)")
    }
    static func modified(on day: String) -> String {
        translated(french: "Modifié le \(day)", english: "Modified on \(day)")
    }
    static var mixedLineEndings: String { translated(french: "Fins mêlées", english: "Mixed endings") }
    static func contentOfFile(_ name: String) -> String {
        translated(french: "Contenu de \(name)", english: "Content of \(name)")
    }

    static var explorer: String { translated(french: "Explorateur", english: "Explorer") }
    static var searchFile: String { translated(french: "Rechercher un fichier", english: "Search for a file") }
    static var searchFileWithShortcut: String {
        translated(french: "Rechercher un fichier (⌘F)", english: "Search for a file (⌘F)")
    }
    static var emptyFolder: String { translated(french: "Ce dossier est vide.", english: "This folder is empty.") }
    static var noFileFound: String { translated(french: "Aucun fichier trouvé", english: "No file found") }
    static var filesFound: String { translated(french: "Fichiers trouvés", english: "Files found") }

    static var containsChanges: String { translated(french: "Contient des changements", english: "Contains changes") }
    static var openFolder: String { translated(french: "ouvert", english: "open") }
    static var closedFolder: String { translated(french: "fermé", english: "closed") }
    static var copyPath: String { translated(french: "Copier le chemin", english: "Copy the path") }
    static var copyRelativePath: String {
        translated(french: "Copier le chemin relatif", english: "Copy the relative path")
    }
}

extension FileProblem {
    /// What the page says in place of the text.
    var words: String {
        switch self {
        case .gone, .isFolder:
            translated(french: "Ce fichier a été supprimé.", english: "This file was deleted.")
        case .notText(let size):
            translated(
                french: "Ce fichier n’est pas du texte (\(size.formattedFileSize)).",
                english: "This file is not text (\(size.formattedFileSize)).")
        case .refused(let reason):
            [EACCES, EPERM].map { String(cString: strerror($0)) }.contains(reason)
                ? translated(
                    french: "Tu n’as pas le droit de lire ce fichier.",
                    english: "You are not allowed to read this file.")
                : translated(
                    french: "Ce fichier ne peut pas être lu (\(reason)).",
                    english: "This file cannot be read (\(reason)).")
        }
    }
}

extension FileStatuses.Status {
    var words: String {
        switch self {
        case .modified: translated(french: "Modifié", english: "Modified")
        case .added: translated(french: "Ajouté", english: "Added")
        case .untracked:
            translated(french: "Nouveau, pas encore suivi par git", english: "New, not yet tracked by git")
        case .deleted: translated(french: "Supprimé", english: "Deleted")
        case .renamed: translated(french: "Renommé", english: "Renamed")
        case .conflicted: translated(french: "En conflit", english: "In conflict")
        }
    }
}
