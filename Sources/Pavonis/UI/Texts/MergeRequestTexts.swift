import GitLab

/// The merge requests of a project, and the page of one.
enum MergeRequestTexts {
    static var open: String { translated(french: "Ouvertes", english: "Open") }
    static var merged: String { translated(french: "Fusionnées", english: "Merged") }
    static var notShown: String {
        translated(
            french: "GitLab ne montre pas les merge requests de ce projet à ton compte.",
            english: "GitLab does not show the merge requests of this project to your account.")
    }
    static var noRequest: String {
        translated(
            french: "Aucune merge request ouverte, ni fusionnée récemment.",
            english: "No merge request is open, and none was merged recently.")
    }
    /// « Mise à jour », as a merge request is feminine.
    static func updated(_ date: String) -> String {
        translated(french: "Mise à jour le \(date)", english: "Updated on \(date)")
    }
    static func spokenNumber(_ number: Int) -> String {
        translated(french: "Merge request \(number)", english: "Merge request \(number)")
    }

    static var overview: String { translated(french: "Aperçu", english: "Overview") }
    static var diff: String { translated(french: "Diff", english: "Diff") }
    static var readingDiff: String { translated(french: "Lecture du diff…", english: "Reading the diff…") }
    static var filesNotGiven: String {
        translated(
            french: "GitLab ne donne pas les fichiers de cette merge request.",
            english: "GitLab does not give the files of this merge request.")
    }
    static var changesNoFile: String {
        translated(
            french: "Cette merge request ne change aucun fichier.", english: "This merge request changes no file.")
    }

    static func kindAndNumber(_ number: Int) -> String {
        translated(french: "Demande de fusion  ·  !\(number)", english: "Merge request  ·  !\(number)")
    }
    static func branches(from source: String, to target: String) -> String {
        translated(french: "De \(source) vers \(target)", english: "From \(source) to \(target)")
    }
    static var summary: String { translated(french: "Résumé", english: "Summary") }
    static var readingDetails: String {
        translated(french: "Lecture du pipeline et des fichiers…", english: "Reading the pipeline and the files…")
    }
    static var changedFiles: String { translated(french: "Fichiers modifiés", english: "Changed files") }
    static var noFile: String { translated(french: "Aucun fichier.", english: "No files.") }
    static var diffMissing: String { translated(french: "diff absent", english: "no diff") }

    static var participants: String { translated(french: "Participants", english: "Participants") }
    static var author: String { translated(french: "Auteur", english: "Author") }
    static var reviewers: String { translated(french: "Review", english: "Reviewers") }
    static var linkedTicket: String { translated(french: "Ticket lié", english: "Linked ticket") }
    static var linkedTickets: String { translated(french: "Tickets liés", english: "Linked tickets") }
    static func openTicket(_ number: Int) -> String {
        translated(french: "Ouvrir le ticket #\(number)", english: "Open ticket #\(number)")
    }
    static func spokenTicket(_ number: Int, _ title: String) -> String {
        translated(french: "Ticket \(number), \(title)", english: "Ticket \(number), \(title)")
    }
    static func showTerminal(of agent: String) -> String {
        translated(french: "Afficher le terminal de « \(agent) »", english: "Show the terminal of “\(agent)”")
    }
    static func backWithShortcut(to page: String) -> String {
        translated(french: "Retour : \(page) (Échap)", english: "Back: \(page) (Esc)")
    }
}

extension MergeRequest {
    var stateTitle: String {
        switch state {
        case "merged": translated(french: "Fusionnée", english: "Merged")
        case "closed": translated(french: "Fermée", english: "Closed")
        default:
            draft == true ? Readiness.draft.title : translated(french: "Ouverte", english: "Open")
        }
    }

    /// Whether it can be merged, or what is missing. Nil when the rest of its page says it already.
    func missing(approvals: Approvals?) -> String? {
        switch readiness {
        case nil, .draft: nil
        case .approval:
            approvals.map { $0.left > 0 } == true
                ? nil : translated(french: "Il manque une approbation", english: "An approval is missing")
        case .ready: translated(french: "GitLab peut la fusionner", english: "GitLab can merge it")
        case .checking:
            translated(
                french: "GitLab vérifie si elle peut être fusionnée",
                english: "GitLab is checking whether it can be merged")
        case .changesRequested:
            translated(french: "Une review demande des changements", english: "A review requests changes")
        case .discussions:
            translated(french: "Des discussions ne sont pas résolues", english: "Some discussions are not resolved")
        case .pipelineRunning, .pipelineNeeded:
            translated(
                french: "Le pipeline doit réussir avant la fusion", english: "The pipeline must pass before the merge")
        case .conflict: translated(french: "Conflit avec \(targetBranch)", english: "Conflict with \(targetBranch)")
        case .rebase: translated(french: "À rebaser sur \(targetBranch)", english: "Needs a rebase on \(targetBranch)")
        case .blocked:
            translated(
                french: "Une règle du projet empêche la fusion", english: "A rule of the project prevents the merge")
        }
    }
}

extension MergeRequest.Readiness {
    /// In the list.
    var title: String {
        switch self {
        case .ready: translated(french: "Peut être fusionnée", english: "Can be merged")
        case .draft: translated(french: "Brouillon", english: "Draft")
        case .checking: translated(french: "Pas encore vérifiée", english: "Not checked yet")
        case .approval: translated(french: "Approbation requise", english: "Approval required")
        case .changesRequested: translated(french: "Changements demandés", english: "Changes requested")
        case .discussions: translated(french: "Discussions ouvertes", english: "Open discussions")
        case .pipelineRunning: PipelineStatus.running.pipelineTitle
        case .pipelineNeeded: translated(french: "Pipeline à réussir", english: "Pipeline must pass")
        case .conflict: translated(french: "Conflit", english: "Conflict")
        case .rebase: translated(french: "À rebaser", english: "Needs a rebase")
        case .blocked: translated(french: "Bloquée", english: "Blocked")
        }
    }
}

extension Approvals {
    /// Nil when none is needed and nobody gave one.
    var words: String? {
        if left > 0 {
            return translatedPlural(
                count: left, french: ("Une approbation requise", "\(left) approbations requises"),
                english: ("One approval required", "\(left) approvals required"))
        }
        let names = people.map(\.name).joinedAsList(.and)
        return people.isEmpty ? nil : translated(french: "Approuvée par \(names)", english: "Approved by \(names)")
    }
}
