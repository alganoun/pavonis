import GitLab

/// The page of an epic or of a milestone.
enum GoalTexts {
    static var tickets: String { translated(french: "Tickets associés", english: "Its tickets") }
    static var viewList: String { translated(french: "Voir la liste", english: "View the list") }
    static func due(_ day: String) -> String { translated(french: "Livraison le \(day)", english: "Due on \(day)") }
    static func created(by author: String) -> String {
        translated(french: "Créé par \(author)", english: "Created by \(author)")
    }
    static var progress: String { translated(french: "Progression", english: "Progress") }
    static func onlyTickets(of project: String) -> String {
        translated(french: "Seulement les tickets de \(project)", english: "Only the tickets of \(project)")
    }
}

extension Goal.Kind {
    var title: String {
        switch self {
        case .epic: translated(french: "Epic", english: "Epic")
        case .milestone: translated(french: "Milestone", english: "Milestone")
        }
    }
    var titles: String {
        switch self {
        case .epic: translated(french: "Epics", english: "Epics")
        case .milestone: translated(french: "Milestones", english: "Milestones")
        }
    }
}

extension GoalProgress {
    var doneText: String {
        translatedPlural(
            count: done, french: ("\(done) sur \(total) terminé", "\(done) sur \(total) terminés"),
            english: ("\(done) of \(total) done", "\(done) of \(total) done"))
    }
}
