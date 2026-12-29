import GitLab

/// What went wrong with GitLab, and what to do about it.
extension GitLabProblem {
    var title: String {
        switch self {
        case .noToken: translated(french: "aucun token", english: "no token")
        case .tokenRefused: translated(french: "token refusé", english: "token refused")
        case .notAllowed: translated(french: "accès refusé", english: "access denied")
        case .projectNotFound: translated(french: "projet introuvable", english: "project not found")
        case .moved: translated(french: "adresse changée", english: "address changed")
        case .noNetwork: translated(french: "pas de réseau", english: "no network")
        case .unreachable: translated(french: "injoignable", english: "unreachable")
        case .notTrusted: translated(french: "connexion non sûre", english: "connection not secure")
        case .tooManyRequests: translated(french: "trop de demandes", english: "too many requests")
        case .serverFailed: translated(french: "en panne", english: "server error")
        case .notUnderstood: translated(french: "réponse inattendue", english: "unexpected answer")
        case .keychain: translated(french: "Trousseau fermé", english: "Keychain closed")
        }
    }

    var advice: String {
        switch self {
        case .noToken:
            translated(
                french: "Ajoute un token GitLab avec le droit « read_api ».",
                english: "Add a GitLab token with the “read_api” scope.")
        case .tokenRefused:
            translated(
                french: "Il a expiré ou a été révoqué. Crées-en un dans GitLab avec le droit « read_api », "
                    + "puis remplace-le.",
                english: "It has expired or was revoked. Create one in GitLab with the “read_api” scope, "
                    + "then replace it.")
        case .notAllowed:
            translated(
                french:
                    "Il faut un token avec le droit « read_api », et un compte qui peut voir les tickets du projet.",
                english:
                    "It takes a token with the “read_api” scope, and an account that can see the project’s tickets.")
        case .projectNotFound:
            translated(
                french: "Vérifie le chemin du projet, et que ton compte peut le voir.",
                english: "Check the path of the project, and that your account can see it.")
        case .moved: Self.movedAdvice
        case .noNetwork:
            translated(
                french: "Vérifie ta connexion, puis actualise.", english: "Check your connection, then refresh.")
        case .unreachable:
            translated(
                french: "Vérifie l’hôte, et ton VPN s’il en faut un, puis actualise.",
                english: "Check the host, and your VPN if it needs one, then refresh.")
        case .notTrusted:
            translated(
                french: "Le certificat du serveur n’est pas reconnu par macOS. Rien ne lui a été envoyé.",
                english: "macOS does not trust the certificate of the server. Nothing was sent to it.")
        case .tooManyRequests(let until?): Self.waitAdvice(until: until.clockTime)
        case .tooManyRequests:
            translated(
                french: "GitLab demande d’attendre. Actualise dans quelques minutes.",
                english: "GitLab asks you to wait. Refresh in a few minutes.")
        case .serverFailed(let status):
            translated(
                french: "Le serveur a répondu par l’erreur \(status). Actualise plus tard.",
                english: "The server answered with error \(status). Refresh later.")
        case .notUnderstood:
            translated(
                french: "Ce serveur ne répond pas comme un GitLab. Vérifie l’hôte.",
                english: "This server does not answer like GitLab. Check the host.")
        case .keychain(let status):
            translated(
                french: "macOS n’a pas laissé Pavonis utiliser le Trousseau (erreur \(status)). "
                    + "Actualise, puis accepte sa demande.",
                english: "macOS did not let Pavonis use the Keychain (error \(status)). "
                    + "Refresh, then accept its request.")
        }
    }

    /// What to say when something could not be sent. After a lost answer, never that nothing changed.
    var writeMessage: String {
        guard !mayHaveBeenReceived else {
            return translated(
                french: "Pas de réponse de GitLab : il l’a peut-être reçu. Vérifie avant de réessayer.",
                english: "No answer from GitLab: it may have received it. Check before you try again.")
        }
        return translated(french: "\(refusal) Rien n’a été changé.", english: "\(refusal) Nothing was changed.")
    }

    /// The same for a new ticket, which the list shows if it was made.
    var creationMessage: String {
        guard mayHaveBeenReceived else { return writeMessage }
        return translated(
            french: "Pas de réponse de GitLab : il l’a peut-être reçu. Regarde dans la liste avant de réessayer.",
            english: "No answer from GitLab: it may have received it. Look in the list before you try again.")
    }

    private var refusal: String {
        switch self {
        case .noToken:
            translated(
                french: "Ajoute un token GitLab avec le droit « api ».",
                english: "Add a GitLab token with the “api” scope.")
        case .tokenRefused:
            translated(
                french: "Token refusé : il a expiré ou a été révoqué. Crées-en un dans GitLab avec le droit « api ».",
                english: "Token refused: it has expired or was revoked. Create one in GitLab with the “api” scope.")
        case .notAllowed:
            translated(
                french: "Accès refusé : il faut un token avec le droit « api », et un rôle dans le projet "
                    + "qui le permet.",
                english: "Access denied: it takes a token with the “api” scope, and a role in the project "
                    + "that allows it.")
        case .projectNotFound:
            translated(
                french: "GitLab ne le trouve pas. Actualise les tickets, et vérifie que ton rôle permet de le changer.",
                english: "GitLab does not find it. Refresh the tickets, and check that your role lets you change it.")
        case .moved: Self.movedAdvice
        case .notTrusted:
            translated(
                french: "Le certificat du serveur n’est pas reconnu par macOS.",
                english: "macOS does not trust the certificate of the server.")
        case .tooManyRequests(let until?): Self.waitAdvice(until: until.clockTime)
        case .tooManyRequests:
            translated(
                french: "GitLab demande d’attendre quelques minutes.", english: "GitLab asks you to wait a few minutes."
            )
        case .serverFailed(let status):
            translated(french: "GitLab l’a refusé (erreur \(status)).", english: "GitLab refused it (error \(status)).")
        case .keychain(let status):
            translated(
                french: "macOS n’a pas laissé Pavonis utiliser le Trousseau (erreur \(status)). Accepte sa demande.",
                english: "macOS did not let Pavonis use the Keychain (error \(status)). Accept its request.")
        // Their answer is lost, so they are not refusals.
        case .noNetwork, .unreachable, .notUnderstood: GitLabTexts.problem(title) + "."
        }
    }

    private static var movedAdvice: String {
        translated(
            french: "Le projet ou le serveur a changé d’adresse. Vérifie l’hôte et le chemin.",
            english: "The project or the server has a new address. Check the host and the path.")
    }
    private static func waitAdvice(until time: String) -> String {
        translated(
            french: "GitLab demande d’attendre jusqu’à \(time).", english: "GitLab asks you to wait until \(time).")
    }

    /// Whether the settings of the project are the place to repair it.
    var isInSettings: Bool {
        switch self {
        case .noToken, .tokenRefused, .notAllowed, .projectNotFound, .moved, .unreachable, .notUnderstood: true
        case .noNetwork, .notTrusted, .tooManyRequests, .serverFailed, .keychain: false
        }
    }
}
