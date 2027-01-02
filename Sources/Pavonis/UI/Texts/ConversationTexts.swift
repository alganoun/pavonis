import AgentConversation
import Foundation

/// The conversation of an agent, without the card of its question nor the field of the message.
enum ConversationTexts {
    static var cannotBeReadHere: String {
        translated(french: "Conversation illisible ici", english: "Conversation cannot be read here")
    }
    static var beganBefore: String {
        translated(
            french: "Cette conversation a commencé avant son journal. Le début est dans le terminal.",
            english: "This conversation began before its journal. The start is in the terminal.")
    }
    static var nothingSaidYet: String {
        translated(french: "Rien n’a encore été dit.", english: "Nothing has been said yet.")
    }
    static var showEarlier: String { translated(french: "Afficher ce qui précède", english: "Show what came before") }
    static var messageHasGap: String {
        translated(
            french: "Il manque une partie de ce message : elle est dans le terminal.",
            english: "A part of this message is missing: it is in the terminal.")
    }
    static func images(_ count: Int) -> String {
        translatedPlural(
            count: count, french: (singular: "\(count) image", plural: "\(count) images"),
            english: (singular: "\(count) image", plural: "\(count) images"))
    }
    static var isCut: String { translated(french: "coupé", english: "cut") }

    static func viewFile(_ name: String) -> String { translated(french: "Voir \(name)", english: "View \(name)") }
    static var reviewDiff: String { translated(french: "Examiner le diff", english: "Review the diff") }
}

/// What a tool did, in its row. The names of files, commands and addresses stay as the agent gave them.
enum ToolTexts {
    static func read(_ name: String) -> String { translated(french: "Lire \(name)", english: "Read \(name)") }
    static func edit(_ name: String) -> String { translated(french: "Modifier \(name)", english: "Edit \(name)") }
    static func write(_ name: String) -> String { translated(french: "Écrire \(name)", english: "Write \(name)") }
    static func delete(_ name: String) -> String { translated(french: "Supprimer \(name)", english: "Delete \(name)") }
    static func search(_ text: String) -> String {
        translated(french: "Chercher « \(text) »", english: "Search for “\(text)”")
    }
    static func subagent(_ description: String) -> String {
        translated(french: "Sous-agent : \(description)", english: "Subagent: \(description)")
    }
    static func ask(_ question: String) -> String {
        translated(french: "Demander : \(question)", english: "Ask: \(question)")
    }
    static var plan: String { translated(french: "Plan", english: "Plan") }

    static var isRunning: String { translated(french: "En cours", english: "Running") }
    static var hasFailed: String { translated(french: "Échec", english: "Failed") }
    static var wasInterrupted: String { translated(french: "Interrompu", english: "Interrupted") }
    static var wasDenied: String { translated(french: "Refusé", english: "Denied") }

    static func tools(_ count: Int) -> String {
        translatedPlural(
            count: count, french: (singular: "\(count) outil", plural: "\(count) outils"),
            english: (singular: "\(count) tool", plural: "\(count) tools"))
    }
    static func lines(_ count: Int) -> String {
        translatedPlural(
            count: count, french: (singular: "\(count) ligne", plural: "\(count) lignes"),
            english: (singular: "\(count) line", plural: "\(count) lines"))
    }
    static func files(_ count: Int) -> String {
        translatedPlural(
            count: count, french: (singular: "\(count) fichier", plural: "\(count) fichiers"),
            english: (singular: "\(count) file", plural: "\(count) files"))
    }
}

extension ToolCall {
    var title: String {
        func name(_ path: String) -> String { (path as NSString).lastPathComponent }
        return switch action {
        case .read(let path): ToolTexts.read(name(path))
        case .edit(let path): ToolTexts.edit(name(path))
        case .write(let path): ToolTexts.write(name(path))
        case .delete(let path): ToolTexts.delete(name(path))
        case .run(let command, let description):
            description ?? command.split(whereSeparator: \.isNewline).joined(separator: " ")
        case .search(let text): ToolTexts.search(text)
        case .web(let text): text.hasPrefix("http") ? ToolTexts.read(text) : ToolTexts.search(text)
        case .delegate(let description, _): ToolTexts.subagent(description)
        case .ask(let questions): ToolTexts.ask(questions.first?.text ?? "")
        case .plan: ToolTexts.plan
        case .other(let name): name
        }
    }

    /// What allowing it is asked with.
    var permission: String { QuestionTexts.allow(title) }
}

extension Conversation.Tool {
    /// What the right of its row says.
    var side: String? {
        let used = steps == 0 ? nil : ToolTexts.tools(steps)
        switch state {
        case .running: return used ?? ToolTexts.isRunning
        case .failed: return ToolTexts.hasFailed
        case .stopped: return ToolTexts.wasInterrupted
        case .denied: return ToolTexts.wasDenied
        case .done(let result):
            if let used { return used }
            if let added = result.added, let removed = result.removed, added + removed > 0 {
                return "+\(added) −\(removed)"
            }
            if let lines = result.linesRead { return ToolTexts.lines(lines) }
            if let files = result.filesFound { return ToolTexts.files(files) }
            return result.isImage ? ConversationTexts.images(1) : nil
        }
    }

    /// What its row opens on, and whether it is only the start of it. Nil when there is nothing more to see.
    var detail: (text: String, isCut: Bool)? {
        var text = ""
        var isCut = false
        switch state {
        case .failed(let error): text = error
        case .denied(let reason): text = reason
        case .done(let result):
            if !result.answers.isEmpty {
                text = result.answers.map { "\($0.question)\n→ \($0.answer)" }.joined(separator: "\n")
            } else {
                (text, isCut) = (result.output ?? "", result.isCut)
            }
        case .running, .stopped: break
        }
        if case .plan(let plan) = call.action, text.isEmpty { text = plan }
        return text.isEmpty ? nil : (text, isCut)
    }
}

extension Conversation.Notice {
    var words: String {
        switch self {
        case .compacted: return translated(french: "Conversation compactée", english: "Conversation compacted")
        case .resumed: return translated(french: "Conversation reprise", english: "Conversation resumed")
        case .interrupted: return ToolTexts.wasInterrupted
        case .failed(let error): return error
        case .task(let summary):
            // Claude Code writes it in English. Other tasks than sub-agents give one too.
            guard let agent = summary.firstMatch(of: /^Agent "(.*)" (?:finished|completed)/) else { return summary }
            let name = agent.1
            return translated(french: "Sous-agent terminé : \(name)", english: "Subagent done: \(name)")
        }
    }
}

extension ConversationProblem {
    /// What the page says in place of a conversation that it cannot read.
    func words(for program: String) -> String {
        switch self {
        case .changed(let version):
            let name = [program, version].compactMap(\.self).joined(separator: " ")
            return translated(
                french:
                    "\(name) ne répond pas comme prévu, peut-être depuis une mise à jour. Tout est dans son terminal.",
                english: "\(name) does not answer as expected, maybe since an update. Everything is in its terminal.")
        case .notStarted:
            return translated(
                french: "Le serveur de \(program) n’a pas démarré. Tout est dans son terminal.",
                english: "The server of \(program) did not start. Everything is in its terminal.")
        case .silent:
            return translated(
                french:
                    "\(program) n’a rien dit à Pavonis, peut-être depuis une mise à jour. Tout est dans son terminal.",
                english: "\(program) said nothing to Pavonis, maybe since an update. Everything is in its terminal.")
        case .unsure:
            return translated(
                french:
                    "Ce terminal a plusieurs conversations ouvertes, et \(program) ne dit pas laquelle est à l’écran. "
                    + "Elle s’affichera ici après son prochain message.",
                english:
                    "This terminal has several open conversations, and \(program) does not say which one is on screen. "
                    + "It will show here after its next message.")
        case .ended:
            return translated(
                french: "\(program) s’est arrêté avant que Pavonis lise la conversation.",
                english: "\(program) stopped before Pavonis read the conversation.")
        }
    }
}
