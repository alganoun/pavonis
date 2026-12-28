import Foundation

/// One line of the journal that the plugin of Pavonis writes. What comes from OpenCode is read here only.
public struct OpenCodeLine: JournalLine {
    enum Kind: Equatable, Sendable {
        /// The session on screen. Nil for the first page of OpenCode, which has none.
        case shown(String?, version: String?)
        /// All of a session follows.
        case again(folder: String?)
        case message(Message)
        case part(Part, of: String, index: Int)
        case more(String, of: String, index: Int)
        case state(isWorking: Bool, [Request])
        case did(String, error: String?)
        case failed(version: String?)
        /// It has the form of none of these.
        case unreadable
    }

    struct Message: Equatable, Sendable {
        enum Kind: Equatable, Sendable {
            case prompt(String, images: Int)
            case agent
            /// A command that the user ran.
            case shell(String, ToolResult, isRunning: Bool, isFailed: Bool)
            case notice(Conversation.Notice)
            case other
        }

        let id: String
        let kind: Kind
        let at: Date
        let isOver: Bool
    }

    enum Part: Equatable, Sendable {
        case text(String)
        case tool(Tool)
    }

    struct Tool: Equatable, Sendable {
        var call: ToolCall
        var state: Conversation.Tool.State
        var startedAt: Date?
        var endedAt: Date?
        /// Nil when it is too long to be allowed from here.
        var details: String?
    }

    enum Request: Equatable, Sendable {
        /// For the tool with this id.
        case permission(id: String, tool: String?)
        case form(id: String, FormQuestions?)
    }

    struct FormQuestions: Equatable, Sendable {
        struct Field: Equatable, Sendable {
            let key: String
            let question: ToolCall.Question
        }
        let fields: [Field]
    }

    let session: String?
    let kind: Kind

    public init?(line: String) {
        guard let said = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] else {
            return nil
        }
        session = said["session"] as? String
        let version = said["version"] as? String
        if said["shown"] != nil {
            kind = .shown(said["shown"] as? String, version: version)
        } else if said["failed"] != nil {
            kind = .failed(version: version)
        } else if let id = said["did"] as? String {
            kind = .did(id, error: said["error"] as? String)
        } else if said["again"] != nil {
            kind = .again(folder: said["folder"] as? String)
        } else if let message = said["message"] as? [String: Any] {
            kind = Message(message).map(Kind.message) ?? .unreadable
        } else if let of = said["of"] as? String, let index = said["index"] as? Int {
            if let more = said["more"] as? String {
                kind = .more(more, of: of, index: index)
            } else {
                kind =
                    (said["part"] as? [String: Any]).flatMap(Part.init).map { .part($0, of: of, index: index) }
                    ?? .unreadable
            }
        } else if let status = said["status"] as? String {
            let permissions = (said["permissions"] as? [[String: Any]] ?? []).map(Request.init(permission:))
            let forms = (said["forms"] as? [[String: Any]] ?? []).map(Request.init(form:))
            let all = permissions + forms
            kind = all.contains(nil) ? .unreadable : .state(isWorking: status != "idle", all.compactMap(\.self))
        } else {
            kind = .unreadable
        }
    }

    fileprivate static func date(_ time: Any?, _ key: String) -> Date? {
        ((time as? [String: Any])?[key] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) }
    }

    fileprivate static func text(of blocks: Any?) -> String {
        (blocks as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined(separator: "\n")
    }
}

extension OpenCodeLine.Message {
    init?(_ said: [String: Any]) {
        guard let id = said["id"] as? String, let type = said["type"] as? String,
            let at = OpenCodeLine.date(said["time"], "created")
        else { return nil }
        (self.id, self.at) = (id, at)
        isOver = OpenCodeLine.date(said["time"], "completed") != nil
        switch type {
        case "user":
            guard let text = said["text"] as? String else { return nil }
            kind = .prompt(text, images: said["images"] as? Int ?? 0)
        case "assistant": kind = .agent
        case "shell":
            var result = ToolResult()
            result.keep((said["output"] as? [String: Any])?["output"] as? String ?? "")
            kind = .shell(
                said["command"] as? String ?? "", result, isRunning: said["status"] as? String == "running",
                isFailed: said["exit"] as? Int ?? 0 != 0)
        case "compaction":
            kind = said["status"] as? String == "completed" ? .notice(.compacted) : .other
        case "idle":
            switch said["outcome"] as? String {
            case "failed":
                kind = .notice(.failed((said["error"] as? [String: Any])?["message"] as? String ?? "OpenCode"))
            case "interrupted": kind = .notice(.interrupted)
            default: kind = .other
            }
        default: kind = .other
        }
    }
}

extension OpenCodeLine.Part {
    init?(_ said: [String: Any]) {
        switch said["type"] as? String {
        case "text":
            guard let text = said["text"] as? String else { return nil }
            self = .text(text)
        case "tool":
            guard let tool = OpenCodeLine.Tool(said) else { return nil }
            self = .tool(tool)
        default: return nil
        }
    }
}

extension OpenCodeLine.Tool {
    init?(_ said: [String: Any]) {
        guard let id = said["id"] as? String, let name = said["name"] as? String,
            let given = said["state"] as? [String: Any], let status = given["status"] as? String
        else { return nil }
        // Its input is a text while the model writes it.
        let input = given["input"] as? [String: Any] ?? [:]
        call = ToolCall(id: id, name: name, action: Self.action(name, input))
        startedAt = OpenCodeLine.date(said["time"], "created")
        endedAt = OpenCodeLine.date(said["time"], "completed")
        details = HeldQuestion.whole(call.action, input)
        let metadata = given["metadata"] as? [String: Any] ?? [:]
        var result = ToolResult()
        result.keep(OpenCodeLine.text(of: given["content"]))
        switch status {
        case "completed":
            let files = metadata["files"] as? [[String: Any]] ?? []
            if !files.isEmpty {
                result.added = files.compactMap { $0["additions"] as? Int }.reduce(0, +)
                result.removed = files.compactMap { $0["deletions"] as? Int }.reduce(0, +)
                let patches = files.compactMap { $0["patch"] as? String }
                if !patches.isEmpty { result.keep(patches.joined(separator: "\n")) }
            }
            if case .ask(let questions) = call.action, let answers = metadata["answers"] as? [[String]] {
                result.answers = zip(questions, answers).map {
                    .init(question: $0.text, answer: $1.joined(separator: ", "))
                }
            }
            let isFailed = metadata["exit"] as? Int ?? 0 != 0
            state = isFailed ? .failed(result.output ?? "") : .done(result)
        case "error":
            let error = given["error"] as? [String: Any]
            let message = error?["message"] as? String ?? ""
            state = error?["type"] as? String == "aborted" ? .denied(message) : .failed(message)
        default: state = .running
        }
    }

    private static func action(_ name: String, _ input: [String: Any]) -> ToolCall.Action {
        func text(_ keys: String...) -> String { keys.lazy.compactMap { input[$0] as? String }.first ?? "" }
        switch name {
        case "read": return .read(text("path", "filePath"))
        case "edit": return .edit(text("path", "filePath"))
        case "write": return .write(text("path", "filePath"))
        case "shell", "bash": return .run(command: text("command"), description: input["description"] as? String)
        case "glob", "grep": return .search(text("pattern"))
        case "webfetch": return .web(text("url"))
        case "websearch": return .web(text("query"))
        case "task", "subagent":
            return .delegate(description: text("description"), type: input["subagent_type"] as? String)
        case "question":
            let asked = input["questions"] as? [[String: Any]] ?? []
            return .ask(
                asked.map { question in
                    ToolCall.Question(
                        question["question"] as? String ?? "", options: options(question["options"]),
                        allowsMany: question["multiple"] as? Bool == true)
                })
        default: return .other(name)
        }
    }

    fileprivate static func options(_ said: Any?) -> [ToolCall.Question.Option] {
        (said as? [[String: Any]] ?? []).compactMap { option in
            (option["label"] as? String).map { .init($0, description: option["description"] as? String) }
        }
    }
}

extension OpenCodeLine.Request {
    init?(permission said: [String: Any]) {
        guard let id = said["id"] as? String else { return nil }
        let source = said["source"] as? [String: Any]
        self = .permission(id: id, tool: source?["id"] as? String)
    }

    init?(form said: [String: Any]) {
        guard let id = said["id"] as? String, let fields = said["fields"] as? [[String: Any]] else { return nil }
        let asked = fields.compactMap { field -> OpenCodeLine.FormQuestions.Field? in
            guard let key = field["key"] as? String, let type = field["type"] as? String,
                ["string", "multiselect"].contains(type), field["when"] == nil, field["hidden"] as? Bool != true,
                let text = (field["description"] ?? field["title"]) as? String
            else { return nil }
            // An answer gives back the value: the page shows the label.
            let given = field["options"] as? [[String: Any]] ?? []
            guard !given.isEmpty, given.allSatisfy({ $0["value"] as? String == $0["label"] as? String }) else {
                return nil
            }
            let options = OpenCodeLine.Tool.options(given)
            return .init(key: key, question: .init(text, options: options, allowsMany: type == "multiselect"))
        }
        // Answers go by the text of their question. Any other form is only in the terminal.
        let isKnown =
            !fields.isEmpty && asked.count == fields.count && Set(asked.map(\.question.text)).count == asked.count
        self = .form(id: id, isKnown ? .init(fields: asked) : nil)
    }
}

/// The conversation of a terminal of OpenCode, made from its journal.
public struct OpenCodeTranscript: Equatable, Sendable {
    private var shown: String?
    private var version: String?
    private var folder: String?
    private var conversation: Conversation?
    private var messages: [String: OpenCodeLine.Message] = [:]
    /// The tools that can ask for a permission, by their id.
    private var tools: [String: OpenCodeLine.Tool] = [:]
    private var requests: [OpenCodeLine.Request] = []
    private var problem: ConversationProblem?
    /// What OpenCode was asked and has answered, by its id.
    public private(set) var done: [String: Outcome] = [:]

    public enum Outcome: Equatable, Sendable { case taken, refused(String) }

    public init() {}

    public var state: ConversationState {
        var state = ConversationState()
        state.conversation = conversation
        state.problem = problem
        state.isRead = true
        state.question = question
        return state
    }

    /// The first thing that it asks, when the page can answer it.
    private var question: PendingQuestion? {
        switch requests.first {
        case .permission(let id, let tool):
            guard let tool = tool.flatMap({ tools[$0] }), let details = tool.details else { return nil }
            return PendingQuestion(id: id, call: tool.call, details: details)
        case .form(let id, let asked):
            guard let asked else { return nil }
            let call = ToolCall(id: nil, name: "question", action: .ask(asked.fields.map(\.question)))
            return PendingQuestion(id: id, call: call, details: nil)
        case nil: return nil
        }
    }

    public mutating func apply(_ line: OpenCodeLine) {
        switch line.kind {
        case .shown(let session, let version):
            (shown, self.version) = (session, version)
            clear()
            return
        case .failed(let version):
            problem = .changed(version: version ?? self.version)
            return
        case .unreadable:
            problem = .changed(version: version)
            return
        case .did(let id, let error):
            done[id] = error.map(Outcome.refused) ?? .taken
            return
        default: break
        }
        // The end of what was written for the session before.
        guard line.session == shown else { return }
        switch line.kind {
        case .again(let folder):
            clear()
            self.folder = folder
        case .message(let message): put(message)
        case .part(let part, let of, let index): put(part, of, index)
        case .more(let more, let of, let index):
            guard case .text(let message) = conversation?.content("\(of) \(index)") else { return }
            put(.text(message.text + more), of, index)
        case .state(let isWorking, let requests):
            conversation?.isWorking = isWorking
            self.requests = requests
        default: break
        }
    }

    private mutating func clear() {
        conversation = shown.map { Conversation(id: $0) }
        (messages, tools, requests, problem) = ([:], [:], [], nil)
    }

    private mutating func put(_ message: OpenCodeLine.Message) {
        messages[message.id] = message
        switch message.kind {
        case .prompt(let text, let images):
            conversation?.put(.prompt(text, images: images), as: message.id, in: message.id, at: message.at)
        case .notice(let notice):
            conversation?.put(.notice(notice), as: message.id, in: message.id, at: message.at)
        case .shell(let command, let result, let isRunning, let isFailed):
            let call = ToolCall(id: message.id, name: "shell", action: .run(command: command, description: nil))
            var tool = Conversation.Tool(call: call, startedAt: message.at)
            tool.state = isRunning ? .running : isFailed ? .failed(result.output ?? "") : .done(result)
            conversation?.put(.tool(tool), as: message.id, in: message.id, at: message.at)
        case .agent, .other: break
        }
    }

    private mutating func put(_ part: OpenCodeLine.Part, _ of: String, _ index: Int) {
        let name = "\(of) \(index)"
        let message = messages[of]
        switch part {
        case .text(let text):
            guard !text.isEmpty else { return }
            let content = Conversation.Message(id: name, text: text, isOver: message?.isOver == true)
            conversation?.put(.text(content), as: name, in: of, at: message?.at ?? .now)
        case .tool(var said):
            said.call.action = whole(said.call.action)
            if let id = said.call.id { tools[id] = said }
            let at = said.startedAt ?? message?.at ?? .now
            var tool = Conversation.Tool(call: said.call, startedAt: at)
            (tool.state, tool.endedAt) = (said.state, said.endedAt)
            conversation?.put(.tool(tool), as: name, in: of, at: at)
        }
    }

    /// OpenCode names a file from the folder of its session.
    private func whole(_ action: ToolCall.Action) -> ToolCall.Action {
        func path(_ path: String) -> String {
            guard let folder, !path.isEmpty, !path.hasPrefix("/") else { return path }
            return URL(filePath: path, relativeTo: URL(filePath: folder, directoryHint: .isDirectory)).path
        }
        return switch action {
        case .read(let file): .read(path(file))
        case .edit(let file): .edit(path(file))
        case .write(let file): .write(path(file))
        default: action
        }
    }

    // MARK: What it is told

    /// The command that gives an answer. Nil for one that does not fit what is asked.
    func command(_ question: PendingQuestion, _ answer: HeldQuestion.Answer) -> [String: Any]? {
        guard let shown, self.question?.id == question.id else { return nil }
        switch (requests.first, answer) {
        case (.permission(let id, _), .allow):
            return ["session": shown, "permission": id, "answer": "once"]
        case (.permission(let id, _), .refuse):
            return ["session": shown, "permission": id, "answer": "reject"]
        case (.form(let id, let asked?), .choices(let chosen)):
            var answers: [String: Any] = [:]
            for field in asked.fields {
                guard let labels = chosen[field.question.text], let first = labels.first else { return nil }
                answers[field.key] = field.question.allowsMany ? labels as Any : first
            }
            return ["session": shown, "form": id, "answer": answers]
        default: return nil
        }
    }

}

/// The file where Pavonis writes what OpenCode has to do. The plugin makes it, and removes it at the end.
public struct OpenCodeCommands: Sendable {
    private let file: URL

    public init(_ file: URL) { self.file = file }

    /// Gives the id that the journal says when it is done. Nil when no plugin is there to read it.
    private func write(_ command: [String: Any]?) -> String? {
        let id = UUID().uuidString
        guard var command else { return nil }
        command["id"] = id
        guard var data = try? JSONSerialization.data(withJSONObject: command),
            let handle = try? FileHandle(forWritingTo: file)
        else { return nil }
        defer { try? handle.close() }
        data.append(UInt8(ascii: "\n"))
        guard (try? handle.seekToEnd()) != nil, (try? handle.write(contentsOf: data)) != nil else { return nil }
        return id
    }

    public func answer(_ question: PendingQuestion, _ answer: HeldQuestion.Answer, in transcript: OpenCodeTranscript)
        -> String?
    { write(transcript.command(question, answer)) }

    /// It is refused when something is typed in the terminal, or when its field is not there.
    public func checkField() -> String? { write(["field": true]) }

    /// Stops the work of the session on screen. As with Esc in its terminal, a message sent meanwhile is then read,
    /// unless all of it has to end.
    public func stop(all: Bool = false) -> String? { write(all ? [:] : ["resume": true]) }
}
