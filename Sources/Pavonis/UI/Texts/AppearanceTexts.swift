/// The settings of the look.
enum AppearanceTexts {
    static var settings: String { translated(french: "Réglages", english: "Settings") }
    static var pageAfterSettings: String { translated(french: "/ Apparence", english: "/ Appearance") }
    static var title: String { translated(french: "Apparence", english: "Appearance") }

    static var accent: String { translated(french: "Accent", english: "Accent") }
    static var stone: String { translated(french: "Pierre", english: "Stone") }
    static var iris: String { translated(french: "Iris", english: "Iris") }
    static var sage: String { translated(french: "Sauge", english: "Sage") }

    static var interfaceFont: String { translated(french: "Police de l’interface", english: "Interface font") }
    static var terminalFont: String { translated(french: "Police du terminal", english: "Terminal font") }
    static var font: String { translated(french: "Police", english: "Font") }
    static var size: String { translated(french: "Taille", english: "Size") }
    static func pixels(_ count: Int) -> String { translated(french: "\(count) px", english: "\(count) px") }

    static var sidebarWidth: String { translated(french: "Largeur de la barre latérale", english: "Sidebar width") }
    static var width: String { translated(french: "Largeur", english: "Width") }
    static var showsProgram: String { translated(french: "Afficher le fournisseur", english: "Show the program") }
    static var showsIdleSubagents: String {
        translated(french: "Afficher les sous-agents inactifs", english: "Show idle subagents")
    }
    static var checksForUpdatesEachDay: String {
        translated(french: "Rechercher les mises à jour chaque jour", english: "Check for updates every day")
    }
}
