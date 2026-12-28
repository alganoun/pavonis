import Foundation

/// A message for the agent of a session, written under its conversation.
struct MessageDraft: Equatable {
    /// Why the agent did not get it. The notes on the changes have the same ones.
    enum Problem: Error, Equatable {
        /// Something is typed in the terminal and not sent, or its field was not found.
        case halfTyped
        /// It could answer the question of the agent.
        case waiting
        /// A command of its terminal, such as `/new`.
        case command
        case disconnected
        case other(String)
    }

    enum Step: Equatable { case writing, sending, failed(Problem) }

    var text = ""
    var step = Step.writing

    var canSend: Bool { step != .sending && !text.allSatisfy(\.isWhitespace) }
}
