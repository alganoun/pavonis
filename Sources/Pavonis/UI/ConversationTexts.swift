import AgentConversation
import Foundation

/// The words of the conversation page.
extension ToolCall {
    var title: String {
        func name(_ path: String) -> String { (path as NSString).lastPathComponent }
        return switch action {
        case .read(let path): "Lire \(name(path))"
        case .edit(let path): "Modifier \(name(path))"
        case .write(let path): "Écrire \(name(path))"
        case .delete(let path): "Supprimer \(name(path))"
        case .run(let command, let description):
            description ?? command.split(whereSeparator: \.isNewline).joined(separator: " ")
        case .search(let text): "Chercher « \(text) »"
        case .web(let text): text.hasPrefix("http") ? "Lire \(text)" : "Chercher « \(text) »"
        case .delegate(let description, _): "Sous-agent : \(description)"
        case .ask(let questions): "Demander : \(questions.first?.text ?? "")"
        case .plan: "Plan"
        case .other(let name): name
        }
    }

    /// What allowing it is asked with.
    var permission: String { "Autoriser : \(title) ?" }
}

extension Conversation.Tool {
    /// What the right of its row says.
    var side: String? {
        let used = steps == 0 ? nil : "\(steps) outil\(steps > 1 ? "s" : "")"
        switch state {
        case .running: return used ?? "En cours"
        case .failed: return "Échec"
        case .stopped: return "Interrompu"
        case .denied: return "Refusé"
        case .done(let result):
            if let used { return used }
            if let added = result.added, let removed = result.removed, added + removed > 0 {
                return "+\(added) −\(removed)"
            }
            if let lines = result.linesRead { return "\(lines) ligne\(lines > 1 ? "s" : "")" }
            if let files = result.filesFound { return "\(files) fichier\(files > 1 ? "s" : "")" }
            return result.isImage ? "1 image" : nil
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
        case .compacted: return "Conversation compactée"
        case .resumed: return "Conversation reprise"
        case .interrupted: return "Interrompu"
        case .failed(let error): return error
        case .task(let summary):
            // Claude Code writes it in English. Other tasks than sub-agents give one too.
            guard let agent = summary.firstMatch(of: /^Agent "(.*)" (?:finished|completed)/) else { return summary }
            return "Sous-agent terminé : \(agent.1)"
        }
    }
}

extension ConversationProblem {
    /// What the page says in place of a conversation that it cannot read.
    func words(for program: String) -> String {
        switch self {
        case .changed(let version):
            let name = [program, version].compactMap(\.self).joined(separator: " ")
            return "\(name) ne répond pas comme prévu, peut-être depuis une mise à jour. Tout est dans son terminal."
        case .notStarted: return "Le serveur de \(program) n’a pas démarré. Tout est dans son terminal."
        case .silent:
            return "\(program) n’a rien dit à Pavonis, peut-être depuis une mise à jour. Tout est dans son terminal."
        case .unsure:
            return "Ce terminal a plusieurs conversations ouvertes, et \(program) ne dit pas laquelle est à l’écran. "
                + "Elle s’affichera ici après son prochain message."
        case .ended: return "\(program) s’est arrêté avant que Pavonis lise la conversation."
        }
    }
}
