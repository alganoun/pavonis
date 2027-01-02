import Foundation
import GitLab

/// The settings of the cloud agents, and why they were not saved.
enum CloudSettingsTexts {
    static var saveWithShortcut: String { translated(french: "Enregistrer (⌘S)", english: "Save (⌘S)") }
    static var nothingIsChecked: String {
        translated(
            french: "Rien n’est coché : une fois enregistré, Pavonis ne suivra plus les agents de ce dépôt.",
            english: "Nothing is checked: once saved, Pavonis will no longer follow the agents of this repository.")
    }
    static var required: String { translated(french: "Obligatoire", english: "Required") }
    static var optional: String { translated(french: "Facultatif", english: "Optional") }

    // MARK: The services

    static var forgeLabels: String { translated(french: "Forge labels", english: "Forge labels") }
    static var triggerLabel: String { translated(french: "Label déclencheur", english: "Trigger label") }
    static var trackingLabel: String { translated(french: "Label de suivi", english: "Tracking label") }
    static var labelsToStatuses: String {
        translated(french: "Label GitLab → statut Pavonis", english: "GitLab label → Pavonis status")
    }
    static func labels(of status: String) -> String {
        translated(french: "Labels du statut \(status)", english: "Labels of the status \(status)")
    }
    static var botAccount: String { translated(french: "Compte du bot", english: "Bot account") }
    static var botAccountExplanation: String {
        translated(
            french: "Son nom d’utilisateur, ou un texte qu’il écrit dans chacun de ses commentaires",
            english: "Its username, or a text that it writes in each of its comments")
    }
    static var labelsExplanation: String {
        translated(
            french: "Label non reconnu → Inconnu. Seul le label de demande de réponse déclenche l’alerte. "
                + "Sépare par une virgule les labels d’un même statut.",
            english: "Label not recognized → Unknown. Only the label that asks for an answer alerts you. "
                + "Put a comma between the labels of one status.")
    }

    static var cursorInterface: String { translated(french: "API", english: "API") }
    static var startingBranch: String { translated(french: "Branche de départ", english: "Starting branch") }
    static var defaultBranch: String {
        translated(french: "Celle par défaut du dépôt", english: "The default one of the repository")
    }
    static var opensMergeRequest: String {
        translated(french: "Créer une MR automatiquement", english: "Create an MR automatically")
    }
    static var cursorExplanation: String {
        translated(
            french: "Cursor ne fournit pas de statut « Réponse attendue ». IDLE signifie que le run est terminé.",
            english: "Cursor has no “Waiting for you” status. IDLE means that the run is done.")
    }

    // MARK: The Keychain

    static var keychain: String { translated(french: "Trousseau macOS", english: "macOS Keychain") }
    static func gitLabToken(for host: String) -> String {
        translated(french: "Token GitLab · \(host)", english: "GitLab token · \(host)")
    }
    static var cursorKey: String { translated(french: "Clé API · Cursor", english: "API key · Cursor") }
    static var keyExample: String { translated(french: "Clé", english: "Key") }
    static var isMissing: String { translated(french: "Absent", english: "Missing") }
    static func spokenRemove(_ name: String) -> String {
        translated(french: "Retirer : \(name)", english: "Remove: \(name)")
    }
    static var keychainExplanation: String {
        translated(
            french: "Le token GitLab sert aussi aux tickets des espaces de ce serveur. "
                + "Une valeur enregistrée n’est jamais affichée.",
            english: "The GitLab token is also used for the tickets of the spaces on this server. "
                + "A saved value is never shown.")
    }

    // MARK: A file that cannot be read

    static var unreadableTitle: String {
        translated(french: "Réglages illisibles", english: "Settings cannot be read")
    }
    static var unreadableExplanation: String {
        translated(
            french: "Le fichier des agents cloud contient une erreur. Pavonis ne l’a pas changé. Corrige-le, ou "
                + "retire-le pour repartir de zéro.",
            english: "The file of the cloud agents has an error. Pavonis did not change it. Correct it, or "
                + "remove it to start from scratch.")
    }
    static var showInFinder: String { translated(french: "Afficher dans le Finder", english: "Show in Finder") }
    static var readAgain: String { translated(french: "Relire", english: "Read again") }

    // MARK: The list of the repositories

    static var repositories: String { translated(french: "Dépôts", english: "Repositories") }
    static var addRepository: String { translated(french: "Ajouter un dépôt", english: "Add a repository") }
    static var newRepository: String { translated(french: "Nouveau dépôt", english: "New repository") }
    static var servicesExplanation: String {
        translated(
            french: "Le mode local reste disponible. Pour le cloud, active GitLab si le bot du projet lance l’agent, "
                + "ou l’API directe si tu utilises ta propre clé.",
            english: "Local mode is still there. For the cloud, turn on GitLab if the bot of the project starts the "
                + "agent, or the direct API if you use your own key.")
    }

    // MARK: Why nothing was saved

    static var alreadyThere: String {
        translated(french: "Ce dépôt est déjà dans la liste.", english: "This repository is already in the list.")
    }
    static func nothingSaved(_ reason: String) -> String {
        translated(french: "Rien n’a été enregistré. \(reason)", english: "Nothing was saved. \(reason)")
    }
}

extension CloudDraft.Problem: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .project(let mistake): mistake.advice
        case .nothingOn:
            translated(
                french: "Coche « Forge labels » ou « API » pour suivre les agents de ce dépôt.",
                english: "Check “Forge labels” or “API” to follow the agents of this repository.")
        case .noTrigger:
            translated(
                french: "Donne le label déclencheur : c’est lui qui lance un agent.",
                english: "Give the trigger label: it is what starts an agent.")
        case .noBot:
            translated(
                french: "Donne le compte du bot, pour reconnaître ses commentaires.",
                english: "Give the account of the bot, to recognize its comments.")
        case .comma:
            translated(
                french: "Un label GitLab n’a pas de virgule. Le déclencheur et le suivi n’en ont qu’un chacun.",
                english: "A GitLab label has no comma. The trigger and the tracking take only one label each.")
        case .branch:
            translated(
                french: "Le nom d’une branche n’a pas d’espace.", english: "The name of a branch has no space.")
        case .secret:
            translated(
                french: "Ce texte ne peut pas être un token ni une clé.",
                english: "This text can be neither a token nor a key.")
        case .twoStatuses(let label):
            translated(
                french: "« \(label) » ne peut pas vouloir dire deux statuts.",
                english: "“\(label)” cannot mean two statuses.")
        }
    }
}

extension GitLabProblem {
    /// Why the Keychain was not changed.
    var keychainWords: String {
        guard case .keychain(let status) = self else { return advice }
        return translated(
            french: "macOS n’a pas laissé Pavonis changer le Trousseau (erreur \(status)). "
                + "Tu peux le faire dans l’app Trousseaux d’accès.",
            english: "macOS did not let Pavonis change the Keychain (error \(status)). "
                + "You can do it in the Keychain Access app.")
    }
}
