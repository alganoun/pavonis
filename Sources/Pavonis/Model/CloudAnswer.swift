import CloudAgents
import Foundation

/// What the user writes to a cloud agent that waits for an answer.
struct AnswerDraft: Equatable {
    enum Step: Equatable {
        case ready, running
        case failed(CloudAgentError)
        case sent
    }

    /// The agent as it was when the answer was sent.
    struct Asked: Equatable {
        let message: CloudAgent.Message?
        let since: Date?
        let startedAt: Date?

        init(_ agent: CloudAgent) {
            (message, since, startedAt) = (agent.lastMessage, agent.history.last?.date, agent.startedAt)
        }
    }

    var text = ""
    var step = Step.ready
    var asked: Asked?
    /// When it was sent without being confirmed. A later try that fails for sure says nothing of these.
    var unconfirmed: [Date] = []

    /// Once the comment is published, its text stays as it is: only the label is missing.
    var isPublished: Bool { if case .failed(.onlyPublished) = step { true } else { false } }

    var canEdit: Bool { step != .running && step != .sent && !isPublished }

    var canSend: Bool {
        step != .running && step != .sent && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// What is left of it now that the agent is so. An answer that went through leaves the room to the next one.
    func now(for agent: CloudAgent) -> AnswerDraft {
        guard let asked else { return self }
        switch step {
        case .ready, .running, .failed(.changed): return self
        // The agent may have gone on without the label, for someone else. The comment is not for what it asks now.
        case .failed(.onlyPublished) where agent.lastMessage != asked.message: return AnswerDraft()
        case .failed where agent.startedAt == asked.startedAt: return self
        case .failed:
            // The user started it again since: the answer to the last try was lost, not the try. At Cursor anything can
            // start a run, so the text goes only if one came when it was sent.
            guard agent.id.service == .cursor else { return AnswerDraft() }
            let since = asked.since ?? .distantPast
            let hasArrived = agent.history.contains { step in
                step.date > since && unconfirmed.contains { CursorProvider.isAnswer(step.date, sentAt: $0) }
            }
            return hasArrived ? AnswerDraft() : self
        case .sent:
            let now = Asked(agent)
            return now.message == asked.message && now.since == asked.since ? self : AnswerDraft()
        }
    }
}
