import GitLab

/// The tickets of a project, as a list and as a board, with the sidebar and the filters beside them.
enum TicketsTexts {
    static var agents: String { translated(french: "Agents", english: "Agents") }
    static var tickets: String { translated(french: "Tickets", english: "Tickets") }
    static var mergeRequests: String { translated(french: "Merge requests", english: "Merge requests") }
    static var myTickets: String { translated(french: "Mes tickets", english: "My tickets") }
    static var allTickets: String { translated(french: "Tous les tickets", english: "All tickets") }
    static var views: String { translated(french: "Vues", english: "Views") }
    static var board: String { translated(french: "Tableau", english: "Board") }
    static func count(_ count: Int) -> String {
        count == 1
            ? translated(french: "1 ticket", english: "1 ticket")
            : translated(french: "\(count) tickets", english: "\(count) tickets")
    }

    // Why no ticket is shown.
    static var noSpace: String {
        translated(french: "Choisis un espace pour voir ses tickets.", english: "Choose a space to see its tickets.")
    }
    static var noProject: String {
        translated(
            french: "Cet espace n’a pas encore de projet GitLab.", english: "This space has no GitLab project yet.")
    }
    static var reading: String { translated(french: "Lecture des tickets…", english: "Reading the tickets…") }
    static func noTicket(closedForDays days: Int) -> String {
        translated(
            french: "Ce projet n’a aucun ticket ouvert, ni fermé depuis \(days) jours.",
            english: "This project has no open ticket, and none closed in the last \(days) days.")
    }
    static var unknownAccount: String {
        translated(
            french: "GitLab n’a pas dit quel compte est le tien. Actualise les tickets.",
            english: "GitLab did not say which account is yours. Refresh the tickets.")
    }
    static var noMatch: String {
        translated(french: "Aucun ticket ne correspond aux filtres.", english: "No ticket matches the filters.")
    }
    static var noActive: String { translated(french: "Aucun ticket actif.", english: "No active ticket.") }
    static var emptyBacklog: String { translated(french: "Le backlog est vide.", english: "The backlog is empty.") }
    static var noneMine: String {
        translated(french: "Aucun ticket ne t’est attribué.", english: "No ticket is assigned to you.")
    }
    static var allColumnsHidden: String {
        translated(french: "Toutes les colonnes sont masquées.", english: "All the columns are hidden.")
    }

    static var chooseProject: String { translated(french: "Choisir le projet…", english: "Choose the project…") }
    static var showColumns: String { translated(french: "Afficher les colonnes", english: "Show the columns") }
    static var showAllColumns: String {
        translated(french: "Afficher toutes les colonnes", english: "Show all the columns")
    }

    static var clearFilters: String { translated(french: "Effacer les filtres", english: "Clear the filters") }
    static var filterTickets: String { translated(french: "Filtrer les tickets", english: "Filter the tickets") }
    static var filters: String { translated(french: "Filtres", english: "Filters") }
    static var columns: String { translated(french: "Colonnes", english: "Columns") }
    static var previousColumns: String { translated(french: "Colonnes précédentes", english: "Previous columns") }
    static var nextColumns: String { translated(french: "Colonnes suivantes", english: "Next columns") }
    static var showAsBoard: String { translated(french: "Afficher en tableau", english: "Show as a board") }
    static var showAsList: String { translated(french: "Afficher en liste", english: "Show as a list") }

    static var folded: String { translated(french: "replié", english: "collapsed") }
    static var unfolded: String { translated(french: "déplié", english: "expanded") }
    static var hideColumn: String { translated(french: "Masquer la colonne", english: "Hide the column") }
    static func hideColumn(_ title: String) -> String {
        translated(french: "Masquer la colonne \(title)", english: "Hide the column \(title)")
    }
    static func newTicket(in group: String) -> String {
        translated(french: "Nouveau ticket · \(group)", english: "New ticket · \(group)")
    }
    static func spokenNewTicket(in group: String) -> String {
        translated(french: "Nouveau ticket \(group)", english: "New ticket \(group)")
    }

    static func priority(_ title: String) -> String {
        translated(french: "Priorité : \(title)", english: "Priority: \(title)")
    }
    /// In the middle of what VoiceOver reads of a ticket.
    static func spokenPriority(_ title: String) -> String {
        translated(french: "priorité \(title)", english: "\(title) priority")
    }
    static func spokenRequest(_ number: Int) -> String {
        translated(french: "merge request \(number)", english: "merge request \(number)")
    }
    static var unassigned: String { translated(french: "Sans personne", english: "Unassigned") }
}

extension LabelMeaning {
    static var groups: [(title: String, meanings: [LabelMeaning])] {
        [
            (GitLabTexts.status, TicketStatus.allCases.map(LabelMeaning.status)),
            (GitLabTexts.priority, TicketPriority.allCases.map(LabelMeaning.priority)),
            (GitLabTexts.type, TicketType.allCases.map(LabelMeaning.type)),
            (GitLabProjectTexts.otherMeanings, [.project]),
        ]
    }

    var title: String {
        switch self {
        case .status(.backlog): translated(french: "Backlog", english: "Backlog")
        case .status(.inProgress): translated(french: "En cours", english: "In progress")
        case .status(.inReview): translated(french: "En revue", english: "In review")
        case .status(.done): translated(french: "Terminé", english: "Done")
        case .priority(.urgent): translated(french: "Urgente", english: "Urgent")
        case .priority(.high): translated(french: "Haute", english: "High")
        case .priority(.medium): translated(french: "Moyenne", english: "Medium")
        case .priority(.low): translated(french: "Basse", english: "Low")
        case .type(.bug): translated(french: "Bug", english: "Bug")
        case .type(.task): translated(french: "Tâche", english: "Task")
        case .project: GitLabTexts.project
        }
    }
}

extension TicketGroup {
    var title: String {
        switch self {
        case .inReview: LabelMeaning.status(.inReview).title
        case .inProgress: LabelMeaning.status(.inProgress).title
        case .contradictory: translated(french: "Statuts contradictoires", english: "Conflicting statuses")
        case .backlog: LabelMeaning.status(.backlog).title
        case .done: LabelMeaning.status(.done).title
        }
    }
}

extension TicketStage {
    var title: String {
        switch self {
        case .active: translated(french: "Actifs", english: "Active")
        case .backlog: LabelMeaning.status(.backlog).title
        case .all: TicketsTexts.allTickets
        }
    }
}

extension TicketList.Filter {
    var title: String {
        switch self {
        case .person: translated(french: "Personne", english: "Person")
        case .label: translated(french: "Label", english: "Label")
        case .project: GitLabTexts.project
        case .goal: Goal.Kind.epic.title
        }
    }
}
