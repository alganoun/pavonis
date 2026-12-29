/// The form that creates or changes a space.
enum SpaceFormTexts {
    static var name: String { translated(french: "Nom", english: "Name") }
    static var folder: String { translated(french: "Dossier", english: "Folder") }
    static var createSpace: String { translated(french: "Créer l’espace", english: "Create the space") }

    /// The name that the first space has until the user chooses another one.
    static var firstSpaceName: String { translated(french: "Personnel", english: "Personal") }

    static var nameIsMissing: String {
        translated(french: "Donne un nom à l’espace.", english: "Give the space a name.")
    }
    static var folderDoesNotExist: String {
        translated(french: "Ce dossier n’existe pas.", english: "This folder does not exist.")
    }
}
