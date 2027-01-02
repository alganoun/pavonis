/// What is wrong or missing with the cloud agents, and what to do about it.
enum CloudAdviceTexts {
    static var openSettings: String { translated(french: "Ouvrir les réglages", english: "Open the settings") }

    static var settingsAreUnreadable: String {
        translated(french: "Réglages des agents cloud illisibles.", english: "Cloud agent settings cannot be read.")
    }
    static var findSettingsFile: String {
        translated(
            french: "Pavonis ne suit aucun agent. Ouvre les réglages pour trouver le fichier.",
            english: "Pavonis follows no agent. Open the settings to find the file.")
    }

    // MARK: A service that does not work

    static func noToken(for host: String) -> String {
        translated(french: "Aucun token GitLab pour \(host).", english: "No GitLab token for \(host).")
    }
    static var addToken: String {
        translated(
            french: "Sans lui, les tickets restent en lecture seule et aucun agent n’est suivi. "
                + "Ajoute-le dans les réglages.",
            english: "Without it, tickets stay read-only and no agent is followed. "
                + "Add it in the settings.")
    }
    static var noCursorKey: String { translated(french: "Aucune clé Cursor.", english: "No Cursor key.") }
    static var addCursorKey: String {
        translated(
            french: "Sans elle, Pavonis ne peut ni lancer ni suivre d’agent. Ajoute-la dans les réglages.",
            english: "Without it, Pavonis can neither start nor follow agents. Add it in the settings.")
    }
    static var keychainRefused: String {
        translated(
            french: "macOS n’a pas laissé Pavonis lire le Trousseau.",
            english: "macOS did not let Pavonis read the Keychain.")
    }
    /// With the words of the button of macOS.
    static var alwaysAllow: String {
        translated(
            french: "Réessaie, puis choisis « Toujours autoriser ».",
            english: "Try again, then choose “Always Allow”.")
    }
    static func refusesToken(_ service: String) -> String {
        translated(french: "\(service) refuse le token.", english: "\(service) refuses the token.")
    }
    static var replaceToken: String {
        translated(
            french: "Il a peut-être expiré, ou n’a pas le droit « read_api ». Remplace-le dans les réglages.",
            english: "It may have expired, or may lack the “read_api” scope. Replace it in the settings.")
    }
    static func refusesKey(_ service: String) -> String {
        translated(french: "\(service) refuse la clé.", english: "\(service) refuses the key.")
    }
    static var replaceKey: String {
        translated(
            french: "Elle a peut-être été supprimée. Remplace-la dans les réglages.",
            english: "It may have been deleted. Replace it in the settings.")
    }
    static func doesNotFind(_ project: String, _ service: String) -> String {
        translated(french: "\(service) ne trouve pas \(project).", english: "\(service) does not find \(project).")
    }
    static var checkPathAndToken: String {
        translated(
            french: "Vérifie son chemin dans les réglages, et que ton token y a accès.",
            english: "Check its path in the settings, and that your token has access to it.")
    }
    static var checkPathAndKey: String {
        translated(
            french: "Vérifie son chemin dans les réglages, et que ta clé y a accès.",
            english: "Check its path in the settings, and that your key has access to it.")
    }
    static func doesNotAnswer(_ service: String) -> String {
        translated(french: "\(service) ne répond pas.", english: "\(service) does not answer.")
    }
    static func lastKnownState(at time: String) -> String {
        translated(
            french: "Le dernier état connu de ses agents reste affiché : \(time). Pavonis réessaie tout seul.",
            english: "The last known state of its agents is still shown: \(time). Pavonis tries again by itself.")
    }
    static var checkConnection: String {
        translated(
            french: "Vérifie ta connexion. Pavonis réessaie tout seul.",
            english: "Check your connection. Pavonis tries again by itself.")
    }
    static func asksToWait(_ service: String) -> String {
        translated(french: "\(service) demande d’attendre.", english: "\(service) asks you to wait.")
    }
    static func triesAgain(at time: String) -> String {
        translated(french: "Pavonis réessaiera à \(time).", english: "Pavonis will try again at \(time).")
    }
    static var triesAgainInMinutes: String {
        translated(
            french: "Pavonis réessaiera dans quelques minutes.", english: "Pavonis will try again in a few minutes.")
    }
    static func unexpectedAnswer(_ service: String) -> String {
        translated(
            french: "\(service) a donné une réponse inattendue.", english: "\(service) gave an unexpected answer.")
    }
    static var checkHost: String {
        translated(
            french: "Pavonis réessaie tout seul. Si cela dure, vérifie l’hôte dans les réglages.",
            english: "Pavonis tries again by itself. If this goes on, check the host in the settings.")
    }

    // MARK: An agent that needs a look

    static var botHasNotStarted: String {
        translated(
            french: "Le bot n’a pas encore pris ta demande.", english: "The bot has not taken your request yet.")
    }
    static func waitsForBot(_ label: String) -> String {
        translated(
            french: "Le label \(label) est posé, et l’agent reste en file tant que le bot ne le prend pas. "
                + "S’il ne vient pas, vérifie que le bot du projet fonctionne.",
            english: "The label \(label) is there, and the agent stays queued until the bot takes it. "
                + "If it does not come, check that the bot of the project works.")
    }
    static var runIsDone: String { translated(french: "Le run est terminé.", english: "The run is done.") }
    static var mayHaveAsked: String {
        translated(
            french: "Cursor ne dit jamais qu’un agent attend une réponse : lis son dernier message, il pose "
                + "peut-être une question.",
            english: "Cursor never says that an agent waits for an answer: read its last message, it may ask "
                + "a question.")
    }
    static var stoppedOnError: String {
        translated(french: "L’agent s’est arrêté sur une erreur.", english: "The agent stopped on an error.")
    }
    static var readCommentThenStartAgain: String {
        translated(
            french: "Lis son dernier commentaire, puis relance-le depuis son ticket.",
            english: "Read its last comment, then start it again from its ticket.")
    }
    static var startAgainFromTicket: String {
        translated(french: "Relance-le depuis son ticket.", english: "Start it again from its ticket.")
    }
    static var readMessageThenWrite: String {
        translated(
            french: "Lis son dernier message, puis écris-lui pour le relancer.",
            english: "Read its last message, then write to it to start it again.")
    }
    static var writeToStartAgain: String {
        translated(french: "Écris-lui pour le relancer.", english: "Write to it to start it again.")
    }
    static var wasCanceled: String { translated(french: "L’agent a été annulé.", english: "The agent was canceled.") }
    static var startAgainIfWorkIsLeft: String {
        translated(
            french: "Relance-le depuis son ticket si le travail reste à faire.",
            english: "Start it again from its ticket if the work is still to be done.")
    }
    static var writeIfWorkIsLeft: String {
        translated(
            french: "Écris-lui pour le relancer si le travail reste à faire.",
            english: "Write to it to start it again if the work is still to be done.")
    }
    static var statusIsUnknown: String {
        translated(
            french: "Pavonis ne sait pas où en est cet agent.", english: "Pavonis does not know how far this agent is.")
    }
    static var checkLabels: String {
        translated(
            french: "Les labels du ticket ne correspondent à aucun statut, ou se contredisent. "
                + "Vérifie-les dans les réglages.",
            english: "The labels of the ticket match no status, or contradict each other. "
                + "Check them in the settings.")
    }
    static var openInCursor: String {
        translated(
            french: "Cursor ne donne pas son état. Ouvre l’agent dans Cursor.",
            english: "Cursor does not give its status. Open the agent in Cursor.")
    }

    // MARK: No agent to show, or to start

    static var noRepository: String {
        translated(french: "Aucun dépôt configuré.", english: "No repository set up.")
    }
    static var turnOnService: String {
        translated(
            french: "Active un fournisseur pour suivre des agents cloud.",
            english: "Turn on a provider to follow cloud agents.")
    }
    static var noAgentOfYours: String {
        translated(french: "Aucun agent lancé par toi.", english: "No agent started by you.")
    }
    static var startFromTicket: String {
        translated(
            french: "Ouvre un ticket, puis « Lancer un agent ».", english: "Open a ticket, then “Start an agent”.")
    }
    static func hasNoCloudAgents(_ project: String) -> String {
        translated(french: "\(project) n’a pas d’agents cloud.", english: "\(project) has no cloud agents.")
    }
    static var turnOnServiceForTicket: String {
        translated(
            french: "Active un fournisseur dans les réglages pour en lancer depuis ce ticket.",
            english: "Turn on a provider in the settings to start some from this ticket.")
    }
    static var gitLabIsNotOffered: String {
        translated(french: "« Via GitLab » n’est pas proposé.", english: "“Via GitLab” is not offered.")
    }
    static var allowChangesInProject: String {
        translated(
            french: "Autorise les changements dans « Projet GitLab… », dans le menu de l’espace.",
            english: "Allow changes in “GitLab project…”, in the menu of the space.")
    }
}
