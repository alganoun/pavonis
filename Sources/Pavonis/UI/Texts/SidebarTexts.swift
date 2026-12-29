/// The sidebar: its sections, its buttons and what it says at its edges.
enum SidebarTexts {
    static var agents: String { translated(french: "Agents", english: "Agents") }
    static var sessions: String { translated(french: "Sessions", english: "Sessions") }

    static var search: String { translated(french: "Rechercher", english: "Search") }
    static var searchWithShortcut: String { translated(french: "Rechercher (⇧⌘P)", english: "Search (⇧⌘P)") }
    static var files: String { translated(french: "Fichiers", english: "Files") }
    static var filesWithShortcut: String { translated(french: "Fichiers (⇧⌘E)", english: "Files (⇧⌘E)") }
    static var settings: String { translated(french: "Réglages", english: "Settings") }
    static var settingsWithShortcut: String { translated(french: "Réglages (⌘,)", english: "Settings (⌘,)") }
    static var activity: String { translated(french: "Activité", english: "Activity") }
    static var activityWithShortcut: String { translated(french: "Activité (⇧⌘A)", english: "Activity (⇧⌘A)") }
    static func activity(waiting count: Int) -> String {
        translatedPlural(
            count: count,
            french: ("Activité, \(count) réponse attendue", "Activité, \(count) réponses attendues"),
            english: ("Activity, \(count) waiting for you", "Activity, \(count) waiting for you"))
    }

    static func update(to version: String) -> String {
        translated(french: "Mise à jour \(version)…", english: "Update to \(version)…")
    }

    static func waitingAbove(_ title: String) -> String {
        translated(french: "Réponse attendue plus haut : \(title)", english: "Waiting for you above: \(title)")
    }
    static func waitingBelow(_ title: String) -> String {
        translated(french: "Réponse attendue plus bas : \(title)", english: "Waiting for you below: \(title)")
    }
}
