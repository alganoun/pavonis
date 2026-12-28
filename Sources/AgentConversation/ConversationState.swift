import Foundation

/// The programs whose sessions are read as conversations.
public enum ConversationProgram: String, CaseIterable, Sendable {
    case claudeCode, codex, openCode

    /// The one that a command starts.
    public init?(_ argv: [String]) {
        switch argv.first.map({ ($0 as NSString).lastPathComponent }) {
        case "claude", "claude-code": self = .claudeCode
        case "codex": self = .codex
        case "opencode": self = .openCode
        default: return nil
        }
    }
}

/// Why a session cannot be read as a conversation. Its terminal always can.
public enum ConversationProblem: Equatable, Sendable {
    /// The program gave something else than what Pavonis knows, maybe since an update. Its version, when it said it.
    case changed(version: String?)
    /// The part of it that Pavonis talks to did not start.
    case notStarted
    /// It has said nothing to Pavonis since its start.
    case silent
    /// Its terminal has several conversations, and the program does not say which one is on screen.
    case unsure
    /// It ended before its conversation was read.
    case ended
}

/// What an agent asks, with an answer that the page can give.
public struct PendingQuestion: Equatable, Identifiable, Sendable {
    public let id: String
    public let call: ToolCall
    /// All that a tool would do, to read before allowing it. Nil for a question with options.
    public let details: String?
    /// Why the agent asks, in its words.
    public let reason: String?

    public init(id: String, call: ToolCall, details: String?, reason: String? = nil) {
        (self.id, self.call, self.details, self.reason) = (id, call, details, reason)
    }
}

/// The conversation in a terminal, as its program says it now.
public struct ConversationState: Equatable, Sendable {
    public var conversation: Conversation?
    public var question: PendingQuestion?
    public var problem: ConversationProblem?
    /// False until it was read once.
    public var isRead = false

    public init() {}
}

/// Why a program did not take what the page gave it.
public enum DeliveryProblem: Error, Equatable {
    /// It did not say whether it took it.
    case noAnswer
    case refused(String)
}

/// Text as a shell reads it.
enum ShellWords {
    /// The words of a command without variables, as `/bin/zsh -lc 'ls -l'`.
    static func split(_ command: String) -> [String] {
        var words: [String] = []
        var word: String?
        var quote: Character?
        var isEscaped = false
        for character in command {
            if isEscaped {
                // Between double quotes, a backslash stays before what it does not change.
                if quote == "\"", !"\"\\$`".contains(character) { word = (word ?? "") + "\\" }
                word = (word ?? "") + String(character)
                isEscaped = false
            } else if character == "\\", quote != "'" {
                isEscaped = true
            } else if character == quote {
                quote = nil
            } else if quote == nil, character == "'" || character == "\"" {
                (quote, word) = (character, word ?? "")
            } else if quote == nil, character.isWhitespace {
                if let done = word { words.append(done) }
                word = nil
            } else {
                word = (word ?? "") + String(character)
            }
        }
        return words + (word.map { [$0] } ?? [])
    }
}
