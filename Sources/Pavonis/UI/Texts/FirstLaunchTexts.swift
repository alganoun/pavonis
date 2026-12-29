/// The card that creates the first space, and the one of a space without a session.
enum FirstLaunchTexts {
    static var createSpaceTitle: String {
        translated(french: "Crée ton premier espace", english: "Create your first space")
    }
    static var createSpaceExplanation: String {
        translated(
            french: "Un espace réunit les sessions d’un projet, avec son dossier.",
            english: "A space holds the sessions of a project, with its folder.")
    }

    static var firstLaunchTitle: String { translated(french: "Premier lancement", english: "First launch") }
    static var noSessionTitle: String { translated(french: "Aucune session", english: "No session") }

    static var lookingForAgents: String {
        translated(french: "Recherche des agents de ce Mac…", english: "Looking for the agents on this Mac…")
    }
    static var noAgentInSpace: String {
        translated(
            french: "Aucun agent dans cet espace. Le terminal reste accessible.",
            english: "No agent in this space. You can still use the terminal.")
    }
    static func noAgentFound(supportedAgents: String) -> String {
        translated(
            french: "Aucun agent trouvé sur ce Mac. Installe \(supportedAgents), puis reviens ici. "
                + "Le terminal reste accessible.",
            english: "No agent found on this Mac. Install \(supportedAgents), then come back here. "
                + "You can still use the terminal.")
    }

    static var startAgent: String { translated(french: "Lancer un agent", english: "Start an agent") }
    static var terminalOnly: String { translated(french: "Terminal seul", english: "Terminal only") }
    static var terminalOnlyWithShortcut: String {
        translated(french: "Terminal seul (⌘T)", english: "Terminal only (⌘T)")
    }
    static var previousAgent: String { translated(french: "Agent précédent", english: "Previous agent") }
    static var nextAgent: String { translated(french: "Agent suivant", english: "Next agent") }
}
