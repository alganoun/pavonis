import Foundation

/// The conversations of one journal. `/clear`, `/resume` and `/branch` change which one is in the terminal.
public struct Transcript: Equatable, Sendable {
    private var conversations: [String: Conversation] = [:]
    /// Those that said how they started.
    private var started: Set<String> = []
    /// Copies that `/fork` runs in the background: the terminal never shows them.
    private var ignored: Set<String> = []
    private var shown: String?

    /// The one in the terminal.
    public var current: Conversation? { shown.flatMap { conversations[$0] } }

    public init() {}

    public mutating func apply(_ event: JournalEvent) {
        let id = event.session
        guard !ignored.contains(id) else { return }
        if case .started(let source) = event.kind { return start(id, source, at: event.at) }
        // Before its start is written, or without it.
        if conversations[id] == nil {
            conversations[id] = Conversation(id: id, beganBefore: true)
            if shown == nil { shown = id }
        }
        conversations[id]?.apply(event)
    }

    private mutating func start(_ id: String, _ source: JournalEvent.Source, at: Date) {
        var conversation = conversations[id] ?? Conversation(id: id, beganBefore: true)
        switch source {
        case .startup, .clear: conversation.beganBefore = false
        case .resume:
            if started.contains(id) {
                conversation.add(.resumed, at: at)
                conversation.hasEnded = false
            }
        case .fork:
            if let shown, shown != id, let previous = conversations[shown] {
                // Without the end of the one before, the terminal stays on it.
                guard previous.hasEnded else {
                    ignored.insert(id)
                    conversations[id] = nil
                    return
                }
                conversation = previous.forked(to: conversation)
            }
        case .compact: conversation.add(.compacted, at: at)
        }
        started.insert(id)
        conversations[id] = conversation
        if source != .compact || shown == nil { shown = id }
    }
}
