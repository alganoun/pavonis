import Foundation
import GitLab

/// The inbox: what happened in GitLab, and the agents that wait.
enum InboxTexts {
    static var inbox: String { translated(french: "Inbox", english: "Inbox") }
    static var nothingWaits: String { translated(french: "Rien ne t’attend.", english: "Nothing is waiting for you.") }
    static var mayBeIncomplete: String {
        translated(french: "Cette liste peut être incomplète.", english: "This list may be incomplete.")
    }
    static var notShown: String {
        translated(
            french: "GitLab ne montre pas tes notifications à ce token.",
            english: "GitLab does not show your notifications to this token.")
    }

    static var unread: String { translated(french: "Non lu", english: "Unread") }
    static func unread(_ count: Int) -> String {
        count == 1
            ? translated(french: "1 non lu", english: "1 unread")
            : translated(french: "\(count) non lus", english: "\(count) unread")
    }
    static var markAsRead: String { translated(french: "Marquer comme lu", english: "Mark as read") }
    static var markAsUnread: String { translated(french: "Marquer comme non lu", english: "Mark as unread") }
    static var markAllAsRead: String { translated(french: "Tout marquer comme lu", english: "Mark all as read") }

    static var viewTicket: String { translated(french: "Voir le ticket", english: "View the ticket") }
    static var viewRequest: String { translated(french: "Voir la merge request", english: "View the merge request") }
    static var viewAgent: String { translated(french: "Voir l’agent", english: "View the agent") }
    static var answerAgent: String { translated(french: "Répondre à l’agent", english: "Answer the agent") }
}

extension InboxEntry {
    /// What happened, in the list.
    var headline: String {
        switch kind {
        case .comment: body.flatMap(Markdown.firstLine) ?? CommentTexts.comment
        case .mentioned: translated(french: "Tu as été mentionné", english: "You were mentioned")
        case .reviewRequested: translated(french: "Review demandée", english: "Review requested")
        case .assigned(isRequest: true):
            translated(french: "Merge request assignée", english: "Merge request assigned")
        case .assigned(isRequest: false): translated(french: "Ticket assigné", english: "Ticket assigned")
        case .buildFailed: translated(french: "Pipeline en échec", english: "Pipeline failed")
        case .pipelinePassed: translated(french: "Pipeline terminé", english: "Pipeline finished")
        case .approvalRequired: translated(french: "Approbation demandée", english: "Approval requested")
        case .unmergeable: translated(french: "Conflit à résoudre", english: "Conflict to resolve")
        case .reviewSubmitted: translated(french: "Review reçue", english: "Review received")
        case .reviewApproved: translated(french: "Merge request approuvée", english: "Merge request approved")
        case .changesRequested: translated(french: "Changements demandés", english: "Changes requested")
        case .marked: translated(french: "Ajouté à ta liste", english: "Added to your list")
        case .other: translated(french: "À voir dans GitLab", english: "To see in GitLab")
        }
    }

    /// Said where nobody wrote a text.
    var sentence: String {
        switch kind {
        case .comment: translated(french: "Ce commentaire est vide.", english: "This comment is empty.")
        case .mentioned:
            translated(
                french: "GitLab ne donne pas de texte avec cette mention.",
                english: "GitLab gives no text with this mention.")
        case .reviewRequested:
            translated(
                french: "Ta review de cette merge request est attendue.",
                english: "Your review of this merge request is expected.")
        case .assigned(isRequest: true):
            translated(
                french: "Cette merge request t’a été assignée.", english: "This merge request was assigned to you.")
        case .assigned(isRequest: false):
            translated(french: "Ce ticket t’a été assigné.", english: "This ticket was assigned to you.")
        case .buildFailed:
            translated(
                french: "Le pipeline de cette merge request a échoué.",
                english: "The pipeline of this merge request failed.")
        case .pipelinePassed:
            translated(
                french: "Le pipeline de ta merge request a réussi.",
                english: "The pipeline of your merge request passed.")
        case .approvalRequired:
            translated(french: "Ton approbation est attendue.", english: "Your approval is expected.")
        case .unmergeable:
            translated(
                french: "Un conflit empêche de fusionner cette merge request.",
                english: "A conflict prevents the merge of this merge request.")
        case .reviewSubmitted:
            translated(
                french: "Une review de ta merge request a été envoyée.",
                english: "A review of your merge request was sent.")
        case .reviewApproved:
            translated(french: "Cette merge request a été approuvée.", english: "This merge request was approved.")
        case .changesRequested:
            translated(french: "Une review demande des changements.", english: "A review requests changes.")
        case .marked:
            translated(
                french: "Tu l’as ajouté à ta liste dans GitLab.", english: "You added it to your list in GitLab.")
        case .other:
            translated(french: "GitLab en dit plus sur sa page.", english: "GitLab says more on its page.")
        }
    }

    /// The CI is nobody.
    var senderName: String {
        if let person { return person.name }
        return kind == .pipelinePassed || kind == .buildFailed ? "CI" : "GitLab"
    }

    /// The first name only.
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
