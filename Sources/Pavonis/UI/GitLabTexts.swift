import Foundation
import GitLab

extension GitLabProblem {
    var title: String {
        switch self {
        case .noToken: "aucun token"
        case .tokenRefused: "token refusé"
        case .notAllowed: "accès refusé"
        case .projectNotFound: "projet introuvable"
        case .moved: "adresse changée"
        case .noNetwork: "pas de réseau"
        case .unreachable: "injoignable"
        case .notTrusted: "connexion non sûre"
        case .tooManyRequests: "trop de demandes"
        case .serverFailed: "en panne"
        case .notUnderstood: "réponse inattendue"
        case .keychain: "Trousseau fermé"
        }
    }

    var advice: String {
        switch self {
        case .noToken: "Ajoute un token GitLab avec le droit « read_api »."
        case .tokenRefused:
            "Il a expiré ou a été révoqué. Crées-en un dans GitLab avec le droit « read_api », puis remplace-le."
        case .notAllowed:
            "Il faut un token avec le droit « read_api », et un compte qui peut voir les tickets du projet."
        case .projectNotFound: "Vérifie le chemin du projet, et que ton compte peut le voir."
        case .moved: "Le projet ou le serveur a changé d’adresse. Vérifie l’hôte et le chemin."
        case .noNetwork: "Vérifie ta connexion, puis actualise."
        case .unreachable: "Vérifie l’hôte, et ton VPN s’il en faut un, puis actualise."
        case .notTrusted: "Le certificat du serveur n’est pas reconnu par macOS. Rien ne lui a été envoyé."
        case .tooManyRequests(let until?): "GitLab demande d’attendre jusqu’à \(until.clockTime)."
        case .tooManyRequests: "GitLab demande d’attendre. Actualise dans quelques minutes."
        case .serverFailed(let status): "Le serveur a répondu par l’erreur \(status). Actualise plus tard."
        case .notUnderstood: "Ce serveur ne répond pas comme un GitLab. Vérifie l’hôte."
        case .keychain(let status):
            "macOS n’a pas laissé Pavonis utiliser le Trousseau (erreur \(status)). Actualise, puis accepte sa demande."
        }
    }

    /// What to say when something could not be sent. After a lost answer, never that nothing changed.
    var writeMessage: String {
        guard !mayHaveBeenReceived else {
            return "Pas de réponse de GitLab : il l’a peut-être reçu. Vérifie avant de réessayer."
        }
        return "\(refusal) Rien n’a été changé."
    }

    /// The same for a new ticket, which the list shows if it was made.
    var creationMessage: String {
        mayHaveBeenReceived
            ? "Pas de réponse de GitLab : il l’a peut-être reçu. Regarde dans la liste avant de réessayer."
            : writeMessage
    }

    private var refusal: String {
        switch self {
        case .noToken: "Ajoute un token GitLab avec le droit « api »."
        case .tokenRefused:
            "Token refusé : il a expiré ou a été révoqué. Crées-en un dans GitLab avec le droit « api »."
        case .notAllowed:
            "Accès refusé : il faut un token avec le droit « api », et un rôle dans le projet qui le permet."
        case .projectNotFound:
            "GitLab ne le trouve pas. Actualise les tickets, et vérifie que ton rôle permet de le changer."
        case .moved: "Le projet ou le serveur a changé d’adresse. Vérifie l’hôte et le chemin."
        case .notTrusted: "Le certificat du serveur n’est pas reconnu par macOS."
        case .tooManyRequests(let until?): "GitLab demande d’attendre jusqu’à \(until.clockTime)."
        case .tooManyRequests: "GitLab demande d’attendre quelques minutes."
        case .serverFailed(let status): "GitLab l’a refusé (erreur \(status))."
        case .keychain(let status):
            "macOS n’a pas laissé Pavonis utiliser le Trousseau (erreur \(status)). Accepte sa demande."
        // Their answer is lost, so they are not refusals.
        case .noNetwork, .unreachable, .notUnderstood: "GitLab · \(title)."
        }
    }

    /// Whether the settings of the project are the place to repair it.
    var isInSettings: Bool {
        switch self {
        case .noToken, .tokenRefused, .notAllowed, .projectNotFound, .moved, .unreachable, .notUnderstood: true
        case .noNetwork, .notTrusted, .tooManyRequests, .serverFailed, .keychain: false
        }
    }
}

extension GitLabProject.Mistake {
    var advice: String {
        switch self {
        case .host: "Donne seulement le nom du serveur, comme gitlab.com."
        case .path: "Donne le chemin complet du projet, comme groupe/projet."
        case .notEncrypted: "Pavonis n’envoie un token qu’en https."
        }
    }
}

extension LabelMeaning {
    static let groups: [(title: String, meanings: [LabelMeaning])] = [
        ("Statut", TicketStatus.allCases.map(LabelMeaning.status)),
        ("Priorité", TicketPriority.allCases.map(LabelMeaning.priority)),
        ("Type", TicketType.allCases.map(LabelMeaning.type)),
        ("Autre", [.project]),
    ]

    var title: String {
        switch self {
        case .status(.backlog): "Backlog"
        case .status(.inProgress): "En cours"
        case .status(.inReview): "En revue"
        case .status(.done): "Terminé"
        case .priority(.urgent): "Urgente"
        case .priority(.high): "Haute"
        case .priority(.medium): "Moyenne"
        case .priority(.low): "Basse"
        case .type(.bug): "Bug"
        case .type(.task): "Tâche"
        case .project: "Projet"
        }
    }
}

extension TicketGroup {
    var title: String {
        switch self {
        case .inReview: LabelMeaning.status(.inReview).title
        case .inProgress: LabelMeaning.status(.inProgress).title
        case .contradictory: "Statuts contradictoires"
        case .backlog: LabelMeaning.status(.backlog).title
        case .done: LabelMeaning.status(.done).title
        }
    }
}

extension TicketStage {
    var title: String {
        switch self {
        case .active: "Actifs"
        case .backlog: "Backlog"
        case .all: "Tous les tickets"
        }
    }
}

extension TicketList.Filter {
    var title: String {
        switch self {
        case .person: "Personne"
        case .label: "Label"
        case .project: "Projet"
        case .goal: Goal.Kind.epic.title
        }
    }
}

extension MergeRequest {
    var stateTitle: String {
        switch state {
        case "merged": "Fusionnée"
        case "closed": "Fermée"
        default: draft == true ? "Brouillon" : "Ouverte"
        }
    }

    /// Whether it can be merged, or what is missing. Nil when the rest of its page says it already.
    func missing(approvals: Approvals?) -> String? {
        switch readiness {
        case nil, .draft: nil
        case .approval: approvals.map { $0.left > 0 } == true ? nil : "Il manque une approbation"
        case .ready: "GitLab peut la fusionner"
        case .checking: "GitLab vérifie si elle peut être fusionnée"
        case .changesRequested: "Une review demande des changements"
        case .discussions: "Des discussions ne sont pas résolues"
        case .pipelineRunning, .pipelineNeeded: "Le pipeline doit réussir avant la fusion"
        case .conflict: "Conflit avec \(targetBranch)"
        case .rebase: "À rebaser sur \(targetBranch)"
        case .blocked: "Une règle du projet empêche la fusion"
        }
    }
}

extension MergeRequest {
    /// What says that there is nothing left to merge. Nil while it is open.
    var overWords: String? {
        switch state {
        case "opened": nil
        case "merged": "Elle est fusionnée."
        case "closed": "Elle a été fermée sans être fusionnée."
        case "locked": "GitLab est en train de la fusionner."
        default: "Elle n’est plus ouverte."
        }
    }
}

extension MergeSight {
    /// What says whether it can be merged, in the sheet. The pipeline and the approvals have rows of their own.
    func words(approvals: Approvals?) -> [String] {
        var words = canMerge == false ? ["Ton compte ne peut pas la fusionner"] : []
        switch request.readiness {
        case nil: words.append("GitLab ne dit pas si elle peut être fusionnée")
        case .draft: words.append("C’est un brouillon : marque-la comme prête dans GitLab")
        case .ready:
            if isMergeable {
                words.append("GitLab peut la fusionner")
            } else if canMerge != false {
                words.append("GitLab ne donne pas son dernier commit")
            }
        default: if let missing = request.missing(approvals: approvals) { words.append(missing) }
        }
        return words
    }
}

extension MergeDifference {
    /// What the user is told, with the merge request as it is now.
    func line(_ now: MergeSight) -> String {
        switch self {
        case .state: "Son état a changé."
        case .commits: "De nouveaux commits sont arrivés sur \(now.request.sourceBranch)."
        case .source: "La branche source est maintenant \(now.request.sourceBranch)."
        case .target: "La branche cible est maintenant \(now.request.targetBranch)."
        case .title: "Le titre a changé."
        case .description: "La description a changé."
        case .readiness: "Ce que GitLab demande avant de la fusionner a changé."
        case .canMerge: "Le droit de ton compte de la fusionner a changé."
        case .pipeline: "\(now.pipeline?.state.pipelineTitle ?? "Aucun pipeline visible") désormais."
        }
    }
}

extension MergeRequest.Readiness {
    /// In the list.
    var title: String {
        switch self {
        case .ready: "Peut être fusionnée"
        case .draft: "Brouillon"
        case .checking: "Pas encore vérifiée"
        case .approval: "Approbation requise"
        case .changesRequested: "Changements demandés"
        case .discussions: "Discussions ouvertes"
        case .pipelineRunning: "Pipeline en cours"
        case .pipelineNeeded: "Pipeline à réussir"
        case .conflict: "Conflit"
        case .rebase: "À rebaser"
        case .blocked: "Bloquée"
        }
    }
}

extension Approvals {
    /// Nil when none is needed and nobody gave one.
    var words: String? {
        if left > 0 { return left == 1 ? "Une approbation requise" : "\(left) approbations requises" }
        return people.isEmpty
            ? nil : "Approuvée par \(people.map(\.name).joinedAsList(.and))"
    }
}

extension PipelineStatus {
    var pipelineTitle: String {
        switch self {
        case .passed: "Pipeline réussi"
        case .failed, .tolerated: "Pipeline échoué"
        case .running: "Pipeline en cours"
        case .waiting: "Pipeline en attente"
        case .manual: "Pipeline à lancer à la main"
        case .skipped: "Pipeline ignoré"
        case .canceled: "Pipeline annulé"
        }
    }

    /// What this many jobs are.
    func title(of count: Int) -> String {
        let s = count > 1 ? "s" : ""
        return switch self {
        case .passed: "réussi\(s)"
        case .failed: "échoué\(s)"
        case .tolerated: "échoué\(s) sans bloquer"
        case .running: "en cours"
        case .waiting: "en attente"
        case .manual: count > 1 ? "manuels" : "manuel"
        case .skipped: "ignoré\(s)"
        case .canceled: "annulé\(s)"
        }
    }
}

extension Double {
    /// "44 s", "12 min 16 s" and "1 h 4 min", for a number of seconds.
    var writtenDuration: String {
        let seconds = Int(rounded(.down))
        let (hours, minutes) = (seconds / 3600, seconds / 60 % 60)
        if hours > 0 { return minutes == 0 ? "\(hours) h" : "\(hours) h \(minutes) min" }
        guard minutes > 0 else { return "\(seconds) s" }
        return seconds % 60 == 0 ? "\(minutes) min" : "\(minutes) min \(seconds % 60) s"
    }
}

extension Goal.Kind {
    var title: String { self == .epic ? "Epic" : "Milestone" }
    var titles: String { title + "s" }
}

extension GoalProgress {
    var doneText: String { "\(done) sur \(total) \(done > 1 ? "terminés" : "terminé")" }
}

extension String {
    /// "18 déc." or "Dec 18" of `2026-12-18`, with the year when it is another one. GitLab gives a day without a time zone.
    func writtenDay(_ month: Date.FormatStyle.Symbol.Month, seenAt now: Date = .now) -> String {
        let parts = split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
            let date = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        else { return self }
        let day = Date.FormatStyle(locale: AppLanguage.current.locale).day().month(month)
        let isThisYear = Calendar.current.isDate(date, equalTo: now, toGranularity: .year)
        return date.formatted(isThisYear ? day : day.year())
    }
}

extension Date {
    /// "4 déc." or "Dec 4", and "déc. 2025" or "Dec 2025" for another year.
    func ticketDay(seenAt now: Date = .now) -> String {
        let style = Date.FormatStyle(locale: AppLanguage.current.locale)
        let isThisYear = Calendar.current.isDate(self, equalTo: now, toGranularity: .year)
        return formatted(isThisYear ? style.day().month(.abbreviated) : style.month(.abbreviated).year())
    }

    /// The whole date and the time.
    var longDayAndTime: String {
        let day = formatted(.dateTime.day().month(.wide).year().locale(AppLanguage.current.locale))
        return translated(french: "\(day) à \(clockTime)", english: "\(day) at \(clockTime)")
    }

    /// "14 h 32", as on board 03, or "2:32 PM".
    var clockTime: String {
        guard AppLanguage.current == .french else {
            return formatted(.dateTime.hour().minute().locale(AppLanguage.current.locale))
        }
        let clock = Calendar.current.dateComponents([.hour, .minute], from: self)
        return String(format: "%d h %02d", clock.hour ?? 0, clock.minute ?? 0)
    }

    /// The time, with the day unless it is today.
    var dayAndTime: String {
        if Calendar.current.isDateInToday(self) { return clockTime }
        return translated(french: "\(shortDay) à \(clockTime)", english: "\(shortDay) at \(clockTime)")
    }

    /// "2 déc." or "Dec 2".
    var shortDay: String {
        formatted(.dateTime.day().month(.abbreviated).locale(AppLanguage.current.locale))
    }
}

extension InboxEntry {
    static func unreadWords(_ count: Int) -> String { count == 1 ? "1 non lu" : "\(count) non lus" }

    /// What happened, in the list.
    var headline: String {
        switch kind {
        case .comment: body.flatMap(Markdown.firstLine) ?? "Commentaire"
        case .mentioned: "Tu as été mentionné"
        case .reviewRequested: "Review demandée"
        case .assigned(let isRequest): isRequest ? "Merge request assignée" : "Ticket assigné"
        case .buildFailed: "Pipeline en échec"
        case .pipelinePassed: "Pipeline terminé"
        case .approvalRequired: "Approbation demandée"
        case .unmergeable: "Conflit à résoudre"
        case .reviewSubmitted: "Review reçue"
        case .reviewApproved: "Merge request approuvée"
        case .changesRequested: "Changements demandés"
        case .marked: "Ajouté à ta liste"
        case .other: "À voir dans GitLab"
        }
    }

    /// Said where nobody wrote a text.
    var sentence: String {
        switch kind {
        case .comment: "Ce commentaire est vide."
        case .mentioned: "GitLab ne donne pas de texte avec cette mention."
        case .reviewRequested: "Ta review de cette merge request est attendue."
        case .assigned(let isRequest):
            isRequest ? "Cette merge request t’a été assignée." : "Ce ticket t’a été assigné."
        case .buildFailed: "Le pipeline de cette merge request a échoué."
        case .pipelinePassed: "Le pipeline de ta merge request a réussi."
        case .approvalRequired: "Ton approbation est attendue."
        case .unmergeable: "Un conflit empêche de fusionner cette merge request."
        case .reviewSubmitted: "Une review de ta merge request a été envoyée."
        case .reviewApproved: "Cette merge request a été approuvée."
        case .changesRequested: "Une review demande des changements."
        case .marked: "Tu l’as ajouté à ta liste dans GitLab."
        case .other: "GitLab en dit plus sur sa page."
        }
    }

    /// The CI is nobody.
    var senderName: String {
        if let person { return person.name }
        return kind == .pipelinePassed || kind == .buildFailed ? "CI" : "GitLab"
    }

    /// The first name only, as on the board.
    var sender: String {
        person?.name.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? senderName
    }
}

extension Markdown {
    /// The first line of a text that says something, without its marks.
    static func firstLine(of text: String) -> String? {
        text.split(whereSeparator: \.isNewline).lazy.compactMap { line in
            Markdown(String(line), page: URL(filePath: "/")).blocks.lazy.compactMap(\.words).first
        }.first
    }
}

extension Markdown.Block {
    /// Nil when it has none.
    fileprivate var words: String? {
        let words =
            switch self {
            case .heading(_, let text), .text(let text): String(text.characters)
            case .quote(let blocks): blocks.lazy.compactMap(\.words).first ?? ""
            case .list(let items): items.lazy.flatMap(\.blocks).compactMap(\.words).first ?? ""
            case .code(let code, _): code
            case .image(let image): image.alt
            case .table(let table): table.header.map { String($0.characters) }.joined(separator: " ")
            case .rule: ""
            }
        let trimmed = words.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
