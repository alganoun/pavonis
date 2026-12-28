import Foundation

/// What was said and done in one session of an agent. The hooks of Claude Code run side by side, so each of their events
/// is safe out of order. Codex and OpenCode give each item whole, by its name.
public struct Conversation: Equatable, Sendable {
    public struct Message: Equatable, Sendable {
        public let id: String
        /// Its lines, by the place of their batch.
        var parts: [Int: String] = [:]
        /// No more of it is coming.
        var isOver = false

        public var text: String { parts.sorted { $0.key < $1.key }.map(\.value).joined() }
        /// Some of it was never written.
        public var hasGap: Bool { isOver && parts.keys.max().map { $0 + 1 != parts.count } == true }

        init(id: String, parts: [Int: String] = [:], isOver: Bool = false) {
            (self.id, self.parts, self.isOver) = (id, parts, isOver)
        }

        init(id: String, text: String, isOver: Bool) { self.init(id: id, parts: [0: text], isOver: isOver) }
    }

    public struct Tool: Equatable, Sendable {
        public enum State: Equatable, Sendable {
            case running
            case done(ToolResult)
            case failed(String)
            /// It was interrupted before its end.
            case stopped
            case denied(String)
        }

        public internal(set) var call: ToolCall
        public internal(set) var state = State.running
        /// How many tools its sub-agent used.
        public internal(set) var steps = 0
        var agent: String?
        /// Its sub-agent goes on after it.
        var goesOn = false
        var startedAt: Date
        var endedAt: Date?

        public func with(_ state: State) -> Tool {
            var tool = self
            tool.state = state
            return tool
        }
    }

    public enum Notice: Equatable, Sendable {
        case compacted, resumed, interrupted
        case failed(String)
        case task(summary: String)
    }

    public enum Content: Equatable, Sendable {
        case prompt(String, images: Int)
        case text(Message)
        case tool(Tool)
        case notice(Notice)
    }

    public struct Item: Equatable, Identifiable, Sendable {
        public let id: Int
        public let at: Date
        public internal(set) var content: Content
    }

    /// What it waits for the user to say.
    public struct Request: Equatable, Sendable {
        public var call: ToolCall
        /// The kind of sub-agent that asks.
        public var agentType: String?
        var agent: String?
    }

    public let id: String
    public private(set) var items: [Item] = []
    public internal(set) var isWorking = false
    public private(set) var request: Request?
    /// It started before its journal, which does not have it all.
    public internal(set) var beganBefore = false
    var hasEnded = false
    private var made = 0
    /// The tools of each sub-agent.
    private var steps: [String: Set<String>] = [:]
    private var stoppedAgents: Set<String> = []
    /// The items that have a name, and the group of each.
    private var named: [String: Int] = [:]
    private var groups: [Int: String] = [:]

    init(id: String, beganBefore: Bool = false) {
        (self.id, self.beganBefore) = (id, beganBefore)
    }

    /// This conversation as the new one `id`, which goes on from it, then with what `other` has of it already.
    func forked(to other: Conversation) -> Conversation {
        var copy = Conversation(id: other.id, beganBefore: beganBefore)
        (copy.items, copy.made, copy.steps, copy.stoppedAgents) = (items, made, steps, stoppedAgents)
        for item in other.items { copy.append(item.content, at: item.at) }
        (copy.isWorking, copy.request) = (other.isWorking, other.request)
        return copy
    }

    /// Puts an item in the place of the one with the same name, else at the end of its group, else at the end.
    mutating func put(_ content: Content, as name: String, in group: String? = nil, at: Date) {
        if let id = named[name], let index = items.lastIndex(where: { $0.id == id }) {
            items[index].content = content
            return
        }
        made += 1
        named[name] = made
        let last = group.flatMap { group in items.lastIndex { groups[$0.id] == group } }
        if let group { groups[made] = group }
        items.insert(Item(id: made, at: at, content: content), at: last.map { $0 + 1 } ?? items.count)
    }

    /// What was put with this name.
    func content(_ name: String) -> Content? {
        named[name].flatMap { id in items.last { $0.id == id }?.content }
    }

    mutating func add(_ notice: Notice, at: Date) { append(.notice(notice), at: at) }

    mutating func apply(_ event: JournalEvent) {
        switch event.kind {
        case .started: break
        case .ended:
            hasEnded = true
            endTurn()
            changeTools { if $0.goesOn { ($0.goesOn, $0.state) = (false, .stopped) } }
        case .prompt(let text, let images):
            append(.prompt(text, images: images), at: event.at)
            (isWorking, request) = (true, nil)
        case .task(let summary):
            add(.task(summary: summary), at: event.at)
            (isWorking, request) = (true, nil)
        case .text(let message, let index, let isFinal, let delta):
            receive(delta, of: message, at: index, isFinal: isFinal, when: event.at)
        case .toolStarted(let call): start(call, event)
        case .toolEnded(let call, let outcome): end(call, outcome, event)
        case .permissionRequested(let call): ask(call, event)
        case .subagentStopped: stopAgent(event.agent)
        case .stopped: endTurn()
        case .failed(let error):
            endTurn()
            add(.failed(error), at: event.at)
        case .interrupted:
            endTurn()
            add(.interrupted, at: event.at)
        }
    }

    // MARK: Text

    private mutating func receive(_ delta: String, of id: String, at index: Int, isFinal: Bool, when: Date) {
        let found = items.lastIndex { if case .text(let message) = $0.content { message.id == id } else { false } }
        if let found, case .text(var message) = items[found].content {
            message.parts[index] = delta
            if isFinal { message.isOver = true }
            items[found].content = .text(message)
        } else {
            // Its place: a tool that it announces can be written before it, by 11 ms at most when it was tried. An answer
            // to a tool takes far longer to come.
            var place = items.count
            while place > 0, case .tool(let tool) = items[place - 1].content,
                when.timeIntervalSince(tool.startedAt) <= 1,
                tool.endedAt.map({ when.timeIntervalSince($0) < 0.05 }) ?? true
            {
                place -= 1
            }
            made += 1
            let message = Message(id: id, parts: [index: delta], isOver: isFinal)
            items.insert(Item(id: made, at: when, content: .text(message)), at: place)
        }
    }

    // MARK: Tools

    private func place(of call: ToolCall) -> Int? {
        items.lastIndex { if case .tool(let tool) = $0.content { tool.call.id == call.id } else { false } }
    }

    private mutating func start(_ call: ToolCall, _ event: JournalEvent) {
        let ended: Bool
        if let agent = event.agent {
            ended = false
            count(call, of: agent)
        } else if let index = place(of: call), case .tool(var tool) = items[index].content {
            ended = tool.endedAt != nil
            tool.startedAt = min(tool.startedAt, event.at)
            items[index].content = .tool(tool)
        } else {
            ended = false
            append(.tool(Tool(call: call, startedAt: event.at)), at: event.at)
            isWorking = true
        }
        if case .ask = call.action, !ended { ask(call, event) }
    }

    private mutating func end(_ call: ToolCall, _ outcome: JournalEvent.Outcome, _ event: JournalEvent) {
        if let request, request.agent == event.agent, request.call.isSame(as: call) { self.request = nil }
        if let agent = event.agent { return count(call, of: agent) }
        let index = place(of: call)
        var tool = Tool(call: call, startedAt: event.at)
        if let index, case .tool(let found) = items[index].content { tool = found }
        (tool.call, tool.endedAt) = (call, event.at)
        switch outcome {
        case .done(let result):
            tool.agent = result.agent
            tool.goesOn = result.goesOn && !(result.agent.map(stoppedAgents.contains) ?? false)
            tool.state = tool.goesOn ? .running : .done(result)
        case .failed(let error): tool.state = .failed(error)
        case .denied(let reason): tool.state = .denied(reason)
        }
        tool.steps = tool.agent.flatMap { steps[$0]?.count } ?? 0
        if let index { items[index].content = .tool(tool) } else { append(.tool(tool), at: event.at) }
    }

    private mutating func count(_ call: ToolCall, of agent: String) {
        guard let id = call.id else { return }
        steps[agent, default: []].insert(id)
        let count = steps[agent]?.count ?? 0
        changeTools { if $0.agent == agent { $0.steps = count } }
    }

    private mutating func stopAgent(_ agent: String?) {
        guard let agent else { return }
        stoppedAgents.insert(agent)
        if request?.agent == agent { request = nil }
        changeTools { tool in
            guard tool.agent == agent, tool.goesOn else { return }
            var result = ToolResult()
            result.agent = agent
            (tool.goesOn, tool.state) = (false, .done(result))
        }
    }

    private mutating func ask(_ call: ToolCall, _ event: JournalEvent) {
        // Allowed at once by a hook of the user, its end can be written first.
        let same = items.reversed().lazy.compactMap { if case .tool(let tool) = $0.content { tool } else { nil } }
            .first { $0.call.isSame(as: call) }
        let isOver = same?.endedAt.map { event.at.timeIntervalSince($0) < 0.1 } == true
        if !isOver { request = Request(call: call, agentType: event.agentType, agent: event.agent) }
    }

    // MARK: Turns

    private mutating func endTurn() {
        (isWorking, request) = (false, nil)
        stopWhatRuns()
    }

    /// Nothing goes on after the end of a turn, but the sub-agents that were let go.
    mutating func stopWhatRuns() {
        for index in items.indices {
            switch items[index].content {
            case .tool(var tool) where tool.state == .running && !tool.goesOn:
                tool.state = .stopped
                items[index].content = .tool(tool)
            case .text(var message) where !message.isOver:
                message.isOver = true
                items[index].content = .text(message)
            default: break
            }
        }
    }

    private mutating func changeTools(_ change: (inout Tool) -> Void) {
        for index in items.indices {
            guard case .tool(var tool) = items[index].content else { continue }
            change(&tool)
            if items[index].content != .tool(tool) { items[index].content = .tool(tool) }
        }
    }

    private mutating func append(_ content: Content, at: Date) {
        made += 1
        items.append(Item(id: made, at: at, content: content))
    }
}
