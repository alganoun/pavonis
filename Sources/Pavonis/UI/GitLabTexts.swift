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
        }
    }
}

extension Date {
    /// "4 déc.", and "déc. 2025" for another year.
    func ticketDay(seenAt now: Date = .now) -> String {
        let french = Date.FormatStyle(locale: Locale(identifier: "fr_FR"))
        let isThisYear = Calendar.current.isDate(self, equalTo: now, toGranularity: .year)
        return formatted(isThisYear ? french.day().month(.abbreviated) : french.month(.abbreviated).year())
    }

    /// The whole date and the time.
    var longDayAndTime: String {
        let french = Date.FormatStyle(locale: Locale(identifier: "fr_FR"))
        return "\(formatted(french.day().month(.wide).year())) à \(clockTime)"
    }

    /// "14 h 32", as on board 03.
    var clockTime: String {
        let clock = Calendar.current.dateComponents([.hour, .minute], from: self)
        return String(format: "%d h %02d", clock.hour ?? 0, clock.minute ?? 0)
    }

    /// The time, with the day unless it is today.
    var dayAndTime: String {
        if Calendar.current.isDateInToday(self) { return clockTime }
        let day = formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "fr_FR")))
        return "\(day) à \(clockTime)"
    }
}
