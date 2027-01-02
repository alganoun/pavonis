import CloudAgents
import Foundation
import SwiftUI

/// The field that answers a cloud agent, what it will send, and why it was not sent.
enum CloudAnswerTexts {
    static var answerOnGitLab: String { translated(french: "Répondre sur GitLab", english: "Answer on GitLab") }
    static var continueWithCursor: String {
        translated(french: "Continuer avec Cursor", english: "Continue with Cursor")
    }
    static func allowChangesToAnswer(in project: String) -> String {
        translated(
            french: "Pour répondre d’ici, ouvre « Projet GitLab… » dans le menu d’un espace de \(project) "
                + "et autorise les changements.",
            english: "To answer from here, open “GitLab project…” in the menu of a space of \(project) "
                + "and allow changes.")
    }
    static var answerSent: String {
        translated(
            french: "Réponse envoyée. L’agent est relancé.", english: "Answer sent. The agent was started again.")
    }
    static var messageSent: String {
        translated(
            french: "Message envoyé. L’agent est relancé.", english: "Message sent. The agent was started again.")
    }

    static var answerInTicket: String {
        translated(french: "Répondre dans le ticket…", english: "Answer in the ticket…")
    }
    static var whatNext: String { translated(french: "Que faire ensuite ?", english: "What to do next?") }
    static var spokenAnswer: String { translated(french: "Réponse", english: "Answer") }
    static var spokenMessage: String { translated(french: "Message", english: "Message") }

    static var startAgentAgain: String { translated(french: "Relancer l’agent", english: "Start the agent again") }
    static var commentAndStartAgain: String {
        translated(french: "Commenter et relancer", english: "Comment and start again")
    }
    static var sendAndStartAgain: String {
        translated(french: "Envoyer et relancer", english: "Send and start again")
    }

    // MARK: What the button will send

    static func firstPublishComment(on ticket: String) -> String {
        translated(french: "1. Publier un commentaire sur #\(ticket).", english: "1. Post a comment on #\(ticket).")
    }
    static func thenAddLabelAgain(_ label: Text) -> LocalizedStringKey {
        translated(
            french: "2. Reposer le label \(label) pour relancer le bot.",
            english: "2. Add the label \(label) again to restart the bot.")
    }
    static var goesOnInCursor: String {
        translated(
            french: "L’agent reprend dans Cursor, avec ta clé. Rien n’est écrit dans le ticket.",
            english: "The agent goes on in Cursor, with your key. Nothing is written in the ticket.")
    }
}

extension CloudAgentError {
    /// Why an agent was not started or answered, and what is left to do. A second try never sends the same thing twice.
    func sendingMessage(to service: CloudService) -> String {
        let name = service.words
        switch (self, service) {
        case (.notAllowed, .gitLab):
            return translated(
                french:
                    "Accès refusé : il faut un token avec le droit « api », et un rôle dans le projet qui le permet.",
                english:
                    "Access denied: it takes a token with the “api” scope, and a role in the project that allows it.")
        case (.notAllowed, .cursor):
            return translated(
                french: "Cursor refuse la clé, ou il n’y en a pas dans le Trousseau.",
                english: "Cursor refuses the key, or there is none in the Keychain.")
        case (.notFound, .gitLab):
            return translated(
                french: "GitLab ne trouve pas ce ticket, ou ton agent n’y est plus.",
                english: "GitLab does not find this ticket, or your agent is no longer on it.")
        case (.notFound, .cursor):
            return translated(
                french: "Cursor ne trouve plus cet agent.", english: "Cursor no longer finds this agent.")
        case (.unsupported, .gitLab):
            return translated(
                french: "Les changements dans GitLab ne sont plus autorisés pour ce projet.",
                english: "Changes in GitLab are no longer allowed for this project.")
        case (.unsupported, .cursor):
            return translated(
                french: "Les réglages n’ont plus Cursor pour ce dépôt.",
                english: "The settings no longer have Cursor for this repository.")
        case (.unreachable, _), (.badAnswer, _):
            return translated(
                french: "\(name) n’a pas confirmé : il l’a peut-être reçu. Réessaie, rien ne sera envoyé deux fois.",
                english: "\(name) did not confirm: it may have received it. Try again, nothing will be sent twice.")
        case (.tooManyRequests(let until?), _) where until.timeIntervalSinceNow <= 86400:
            return CloudListTexts.asksToWait(name, until: until.clockTime)
        case (.tooManyRequests, _):
            return translated(
                french: "\(name) demande d’attendre quelques minutes.",
                english: "\(name) asks you to wait a few minutes.")
        case (.refused(let words), _):
            return translated(
                french: "\(name) a refusé. Il dit : \(words)", english: "\(name) refused. It says: \(words)")
        case (.busy, _):
            return translated(
                french: "L’agent cloud de quelqu’un d’autre travaille déjà sur ce ticket. Rien n’a été lancé.",
                english: "Someone else’s cloud agent already works on this ticket. Nothing was started.")
        case (.changed, _):
            return translated(
                french: "L’agent a changé depuis. Rien n’est parti : relis avant de renvoyer.",
                english: "The agent has changed since. Nothing was sent: read it again before you send.")
        case (.onlyPublished(let reason), _):
            let reason = reason.sendingMessage(to: service)
            return translated(
                french: "Ton commentaire est publié, mais l’agent n’est pas relancé. \(reason)",
                english: "Your comment is posted, but the agent was not started again. \(reason)")
        }
    }
}
