import GitLab

/// The pipeline of a merge request, and its jobs.
enum PipelineTexts {
    static var noPipeline: String { translated(french: "Aucun pipeline visible", english: "No visible pipeline") }
    static var jobsNotShown: String {
        translated(
            french: "GitLab ne montre pas les jobs à ton compte.",
            english: "GitLab does not show the jobs to your account.")
    }
    static var openInGitLab: String {
        translated(french: "Ouvrir le pipeline dans GitLab", english: "Open the pipeline in GitLab")
    }
    static var viewFewerJobs: String { translated(french: "Voir moins de jobs", english: "View fewer jobs") }
    static func viewJobs(_ count: Int) -> String {
        translated(french: "Voir les \(count) jobs", english: "View the \(count) jobs")
    }
    static func jobs(_ count: Int) -> String {
        count == 1
            ? translated(french: "1 job", english: "1 job")
            : translated(french: "\(count) jobs", english: "\(count) jobs")
    }
    static func since(_ time: String) -> String { translated(french: "depuis \(time)", english: "since \(time)") }
    static func openRequest(_ title: String) -> String {
        translated(french: "Ouvrir la merge request « \(title) »", english: "Open the merge request “\(title)”")
    }
}

extension PipelineStatus {
    var pipelineTitle: String {
        switch self {
        case .passed: translated(french: "Pipeline réussi", english: "Pipeline passed")
        case .failed, .tolerated: translated(french: "Pipeline échoué", english: "Pipeline failed")
        case .running: translated(french: "Pipeline en cours", english: "Pipeline running")
        case .waiting: translated(french: "Pipeline en attente", english: "Pipeline pending")
        case .manual: translated(french: "Pipeline à lancer à la main", english: "Pipeline to start by hand")
        case .skipped: translated(french: "Pipeline ignoré", english: "Pipeline skipped")
        case .canceled: translated(french: "Pipeline annulé", english: "Pipeline canceled")
        }
    }

    /// What this many jobs are.
    func title(of count: Int) -> String {
        switch self {
        case .passed: translatedPlural(count: count, french: ("réussi", "réussis"), english: ("passed", "passed"))
        case .failed: translatedPlural(count: count, french: ("échoué", "échoués"), english: ("failed", "failed"))
        case .tolerated:
            translatedPlural(
                count: count, french: ("échoué sans bloquer", "échoués sans bloquer"),
                english: ("failed without blocking", "failed without blocking"))
        case .running: translated(french: "en cours", english: "running")
        case .waiting: translated(french: "en attente", english: "pending")
        case .manual: translatedPlural(count: count, french: ("manuel", "manuels"), english: ("manual", "manual"))
        case .skipped: translatedPlural(count: count, french: ("ignoré", "ignorés"), english: ("skipped", "skipped"))
        case .canceled: translatedPlural(count: count, french: ("annulé", "annulés"), english: ("canceled", "canceled"))
        }
    }
}
