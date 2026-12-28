import Foundation

/// One conversation of Codex, made from what its server says of it. Each item comes whole, by its id, so what is said
/// twice changes nothing. What comes from Codex is read here only.
struct CodexThread: Equatable, Sendable {
    /// Something that Pavonis needs is missing from what Codex said.
    struct Unreadable: Error {}

    /// What Codex waits for the user to say.
    struct Request: Equatable, Sendable {
        /// As the server wrote it, a number or a text.
        let id: String
        let isNumber: Bool
        /// Nil when only the terminal can answer.
        let question: PendingQuestion?
        /// What refuses it: « cancel » also stops the turn.
        var refusal = "cancel"
        /// The ids of its questions, by their text.
        var names: [String: String] = [:]
        /// The conversation can only be allowed something with a decision.
        var isDecision = true
    }

    private(set) var conversation: Conversation
    private(set) var requests: [Request] = []
    /// The turn that is going on.
    private(set) var turn: String?
    /// The changes that wait to be allowed, by their item.
    private var changes: [String: [Change]] = [:]

    private struct Change: Equatable, Sendable {
        let path: String
        let kind: String
        let diff: String
    }

    init(id: String) { conversation = Conversation(id: id) }

    /// The turns of a page of the history, the oldest first.
    mutating func add(turns: [[String: Any]]) throws {
        for said in turns {
            guard let id = said["id"] as? String, let items = said["items"] as? [[String: Any]] else {
                throw Unreadable()
            }
            let at = Self.date(said["startedAt"], perSecond: 1) ?? .now
            for item in items { try put(item, at: at) }
            if said["status"] as? String == "inProgress" {
                start(id)
            } else {
                try end(said, at: Self.date(said["completedAt"], perSecond: 1) ?? at)
            }
        }
    }

    mutating func apply(_ method: String, _ said: [String: Any], at: Date = .now) throws {
        switch method {
        case "turn/started":
            guard let id = (said["turn"] as? [String: Any])?["id"] as? String else { throw Unreadable() }
            start(id)
        case "turn/completed":
            guard let turn = said["turn"] as? [String: Any] else { throw Unreadable() }
            try end(turn, at: at)
        case "item/started", "item/completed":
            guard let item = said["item"] as? [String: Any] else { throw Unreadable() }
            try put(item, at: at)
        case "item/agentMessage/delta":
            guard let id = said["itemId"] as? String, let delta = said["delta"] as? String else { throw Unreadable() }
            var text = ""
            if case .text(let message) = conversation.content(id) { text = message.text }
            conversation.put(.text(.init(id: id, text: text + delta, isOver: false)), as: id, at: at)
        case "serverRequest/resolved":
            guard let id = Self.id(said["requestId"])?.id else { throw Unreadable() }
            requests.removeAll { $0.id == id }
        default: break
        }
    }

    /// Something that the server asks of the user.
    mutating func ask(_ id: Any?, _ method: String, _ said: [String: Any]) throws {
        guard let (id, isNumber) = Self.id(id) else { throw Unreadable() }
        guard !requests.contains(where: { $0.id == id }) else { return }
        func request(_ call: ToolCall, _ details: String?) -> Request {
            let question = PendingQuestion(id: id, call: call, details: details, reason: said["reason"] as? String)
            return Request(id: id, isNumber: isNumber, question: question)
        }
        var asked = Request(id: id, isNumber: isNumber, question: nil)
        switch method {
        case "item/commandExecution/requestApproval":
            // What the network or more rights are asked for is only in the terminal.
            if let command = said["command"] as? String, Self.isEmpty(said["networkApprovalContext"]),
                Self.isEmpty(said["additionalPermissions"]),
                Self.decisions(said).map({ $0.contains("accept") }) ?? true
            {
                let text = Self.command(command, said["commandActions"])
                if !ToolResult.cut(text).isCut {
                    asked = request(
                        ToolCall(id: nil, name: "shell", action: .run(command: text, description: nil)), text)
                    if Self.decisions(said).map({ $0.contains("cancel") }) == false { asked.refusal = "decline" }
                }
            }
        case "item/fileChange/requestApproval":
            if let item = said["itemId"] as? String, let changes = changes[item], let first = changes.first,
                Self.isEmpty(said["grantRoot"])
            {
                let details = changes.map { "\($0.path)\n\($0.diff)" }.joined(separator: "\n\n")
                if !ToolResult.cut(details).isCut { asked = request(Self.call(item, first), details) }
            }
        case "item/tool/requestUserInput":
            guard let given = said["questions"] as? [[String: Any]] else { throw Unreadable() }
            var questions: [ToolCall.Question] = []
            for question in given {
                guard let text = question["question"] as? String, let name = question["id"] as? String,
                    question["isSecret"] as? Bool != true
                else { continue }
                let options = (question["options"] as? [[String: Any]] ?? []).compactMap { option in
                    (option["label"] as? String).map {
                        ToolCall.Question.Option($0, description: option["description"] as? String)
                    }
                }
                guard !options.isEmpty else { continue }
                questions.append(.init(text, options: options))
                asked.names[text] = name
            }
            asked.isDecision = false
            // Answers go by the text of their question.
            if !given.isEmpty, asked.names.count == given.count {
                let names = asked.names
                asked = request(ToolCall(id: nil, name: "request_user_input", action: .ask(questions)), nil)
                (asked.names, asked.isDecision) = (names, false)
            }
        default: break
        }
        requests.append(asked)
    }

    /// The connection is new: what waits for an answer is said again on it.
    mutating func forgetRequests() { requests = [] }

    // MARK: Turns

    private mutating func start(_ id: String) {
        turn = id
        conversation.isWorking = true
    }

    private mutating func end(_ said: [String: Any], at: Date) throws {
        guard let id = said["id"] as? String, let status = said["status"] as? String else { throw Unreadable() }
        if turn == id || turn == nil {
            turn = nil
            conversation.isWorking = false
            requests = []
            changes = [:]
            conversation.stopWhatRuns()
        }
        switch status {
        case "failed":
            let error = (said["error"] as? [String: Any])?["message"] as? String ?? "Codex"
            conversation.put(.notice(.failed(error)), as: "end of \(id)", at: at)
        case "interrupted": conversation.put(.notice(.interrupted), as: "end of \(id)", at: at)
        default: break
        }
    }

    // MARK: Items

    private mutating func put(_ item: [String: Any], at turnStart: Date) throws {
        guard let id = item["id"] as? String, let type = item["type"] as? String else { throw Unreadable() }
        let at = Self.date(item["startedAtMs"], perSecond: 1000) ?? turnStart
        func tool(_ call: ToolCall, _ result: ToolResult = ToolResult(), error: String? = nil) {
            var tool = Conversation.Tool(call: call, startedAt: at)
            tool.endedAt = Self.date(item["completedAtMs"], perSecond: 1000)
            switch item["status"] as? String {
            case "inProgress": tool.state = .running
            case "failed": tool.state = .failed(error ?? result.output ?? "")
            case "declined": tool.state = .denied("")
            default: tool.state = .done(result)
            }
            conversation.put(.tool(tool), as: id, at: at)
        }
        switch type {
        case "userMessage":
            guard let content = item["content"] as? [[String: Any]] else { throw Unreadable() }
            let text = content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
            let images = content.count { ["image", "localImage"].contains($0["type"] as? String) }
            conversation.put(.prompt(text.joined(separator: "\n"), images: images), as: id, at: at)
        case "agentMessage":
            guard let text = item["text"] as? String else { throw Unreadable() }
            // Its start says nothing yet.
            let isOver = !text.isEmpty
            if isOver || conversation.content(id) != nil {
                conversation.put(.text(.init(id: id, text: text, isOver: isOver)), as: id, at: at)
            }
        case "commandExecution":
            guard let command = item["command"] as? String else { throw Unreadable() }
            var result = ToolResult()
            result.keep(item["aggregatedOutput"] as? String ?? "")
            tool(
                ToolCall(id: id, name: "shell", action: Self.action(command, item["commandActions"])), result,
                error: result.output ?? (item["exitCode"] as? Int).map { "exit \($0)" })
        case "fileChange":
            guard let said = item["changes"] as? [[String: Any]] else { throw Unreadable() }
            let changes = try said.map { change in
                guard let path = change["path"] as? String, let diff = change["diff"] as? String,
                    let kind = (change["kind"] as? [String: Any])?["type"] as? String
                else { throw Unreadable() }
                return Change(path: path, kind: kind, diff: diff)
            }
            self.changes[id] = changes
            for (index, change) in changes.enumerated() {
                var done = Conversation.Tool(call: Self.call("\(id) \(index)", change), startedAt: at)
                switch item["status"] as? String {
                case "inProgress": done.state = .running
                case "failed": done.state = .failed("")
                case "declined": done.state = .denied("")
                default: done.state = .done(Self.result(of: change))
                }
                conversation.put(.tool(done), as: "\(id) \(index)", at: at)
            }
        case "mcpToolCall":
            let name = [item["server"], item["tool"]].compactMap { $0 as? String }.joined(separator: " · ")
            let blocks = (item["result"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
            var result = ToolResult()
            result.keep(blocks.compactMap { $0["text"] as? String }.joined(separator: "\n"))
            tool(
                ToolCall(id: id, name: name, action: .other(name)), result,
                error: (item["error"] as? [String: Any])?["message"] as? String)
        case "dynamicToolCall":
            let name = item["tool"] as? String ?? type
            tool(ToolCall(id: id, name: name, action: .other(name)))
        case "collabAgentToolCall":
            let name = item["tool"] as? String ?? type
            let task = (item["prompt"] as? String)?.split(whereSeparator: \.isNewline).first.map(String.init)
            let action = name == "spawnAgent" ? task.map { ToolCall.Action.delegate(description: $0, type: nil) } : nil
            tool(ToolCall(id: id, name: name, action: action ?? .other(name)))
        case "webSearch":
            tool(ToolCall(id: id, name: type, action: .web(item["query"] as? String ?? "")))
        case "imageView":
            tool(ToolCall(id: id, name: type, action: .read(item["path"] as? String ?? "")))
        case "plan": tool(ToolCall(id: id, name: type, action: .plan(item["text"] as? String ?? "")))
        case "contextCompaction": conversation.put(.notice(.compacted), as: id, at: at)
        // Its thoughts, and what it tells itself, are not what was said.
        case "reasoning", "hookPrompt", "functionCallOutput", "subAgentActivity", "exitedReviewMode", "sleep": break
        default: tool(ToolCall(id: id, name: type, action: .other(type)))
        }
    }

    private static func call(_ id: String, _ change: Change) -> ToolCall {
        let action: ToolCall.Action =
            switch change.kind {
            case "add": .write(change.path)
            case "delete": .delete(change.path)
            default: .edit(change.path)
            }
        return ToolCall(id: id, name: "apply_patch", action: action)
    }

    /// The diff of a new or removed file is its text.
    private static func result(of change: Change) -> ToolResult {
        var result = ToolResult()
        let lines = change.diff.split(separator: "\n", omittingEmptySubsequences: false)
        let count = lines.count - (change.diff.hasSuffix("\n") || change.diff.isEmpty ? 1 : 0)
        switch change.kind {
        case "add": (result.added, result.removed) = (count, 0)
        case "delete": (result.added, result.removed) = (0, count)
        default:
            result.added = lines.count { $0.hasPrefix("+") && !$0.hasPrefix("+++") }
            result.removed = lines.count { $0.hasPrefix("-") && !$0.hasPrefix("---") }
        }
        result.keep(change.diff)
        return result
    }

    /// What a command does, when Codex says that it only reads.
    private static func action(_ command: String, _ actions: Any?) -> ToolCall.Action {
        let known = actions as? [[String: Any]] ?? []
        if known.count == 1 {
            switch known[0]["type"] as? String {
            case "read": if let path = known[0]["path"] as? String { return .read(path) }
            case "search": if let query = known[0]["query"] as? String { return .search(query) }
            default: break
            }
        }
        return .run(command: Self.command(command, actions), description: nil)
    }

    /// The command without the shell that runs it.
    private static func command(_ command: String, _ actions: Any?) -> String {
        let words = ShellWords.split(command)
        let isShell = words.count == 3 && words[0].hasSuffix("sh") && ["-c", "-lc"].contains(words[1])
        return isShell ? words[2] : command
    }

    // MARK: Values

    private static func date(_ value: Any?, perSecond: Double) -> Date? {
        (value as? Double).map { Date(timeIntervalSince1970: $0 / perSecond) }
    }

    private static func id(_ value: Any?) -> (id: String, isNumber: Bool)? {
        if let text = value as? String { return (text, false) }
        return (value as? Int).map { (String($0), true) }
    }

    private static func isEmpty(_ value: Any?) -> Bool { value == nil || value is NSNull }

    /// Those with details are objects, which the page does not offer.
    private static func decisions(_ said: [String: Any]) -> [String]? {
        (said["availableDecisions"] as? [Any])?.compactMap { $0 as? String }
    }
}

extension CodexThread.Request {
    /// What the server is told. Nil for an answer that does not fit the question.
    func result(_ answer: HeldQuestion.Answer) -> [String: Any]? {
        switch answer {
        case .allow: return isDecision ? ["decision": "accept"] : nil
        case .refuse: return isDecision ? ["decision": refusal] : nil
        case .choices(let chosen):
            guard !isDecision, names.keys.allSatisfy({ chosen[$0]?.isEmpty == false }) else { return nil }
            var answers: [String: Any] = [:]
            for (text, name) in names { answers[name] = ["answers": chosen[text] ?? []] }
            return ["answers": answers]
        }
    }
}

/// Which conversations a server of Codex has open, and the one that its terminal shows. The server does not say it: it
/// is what the terminal starts, takes up again or marks as read.
struct CodexThreads: Equatable, Sendable {
    private(set) var roots: Set<String> = []
    private(set) var shown: String?
    /// Those of sub-agents and of Codex itself.
    private var others: Set<String> = []

    /// Several are open and nothing says which one is on screen.
    var isUnsure: Bool { shown == nil && roots.count > 1 }

    func knows(_ id: String) -> Bool { roots.contains(id) || others.contains(id) }

    /// As the server describes it. False when it is not the one of a user.
    @discardableResult mutating func add(_ thread: [String: Any]) -> Bool {
        guard let id = thread["id"] as? String else { return false }
        let hasParent = thread["parentThreadId"] is String
        guard thread["ephemeral"] as? Bool != true, !hasParent else {
            others.insert(id)
            return false
        }
        roots.insert(id)
        return true
    }

    mutating func show(_ id: String) { if roots.contains(id) { shown = id } }

    mutating func close(_ id: String) {
        roots.remove(id)
        others.remove(id)
        if shown == id { shown = nil }
        settle()
    }

    /// The only one that is open is the one on screen.
    mutating func settle() { if shown == nil, roots.count == 1 { shown = roots.first } }
}
