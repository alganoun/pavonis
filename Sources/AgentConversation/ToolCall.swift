import Foundation

/// A tool that an agent uses.
public struct ToolCall: Equatable, Sendable {
    public struct Question: Equatable, Sendable {
        public struct Option: Equatable, Sendable {
            public var label: String
            public var description: String?

            public init(_ label: String, description: String? = nil) {
                (self.label, self.description) = (label, description)
            }
        }

        public var text: String
        public var options: [Option]
        /// Several options can be chosen.
        public var allowsMany: Bool

        public init(_ text: String, options: [Option], allowsMany: Bool = false) {
            (self.text, self.options, self.allowsMany) = (text, options, allowsMany)
        }
    }

    public enum Action: Equatable, Sendable {
        case read(String), edit(String), write(String), delete(String)
        case run(command: String, description: String?)
        case search(String)
        /// An address or a search.
        case web(String)
        case delegate(description: String, type: String?)
        case ask([Question])
        case plan(String)
        case other(String)
    }

    /// Nil when it asks for a permission, which does not say which call it is.
    public var id: String?
    public var name: String
    public var action: Action

    public init(id: String?, name: String, action: Action) {
        (self.id, self.name, self.action) = (id, name, action)
    }

    init(id: String?, name: String, input: [String: Any]) {
        func text(_ key: String) -> String { input[key] as? String ?? "" }
        let action: Action
        switch name {
        case "Read": action = .read(text("file_path"))
        case "Edit", "MultiEdit": action = .edit(text("file_path"))
        case "NotebookEdit": action = .edit(text("notebook_path"))
        case "Write": action = .write(text("file_path"))
        case "Bash": action = .run(command: text("command"), description: input["description"] as? String)
        case "Grep", "Glob": action = .search(text("pattern"))
        case "WebFetch": action = .web(text("url"))
        case "WebSearch": action = .web(text("query"))
        case "Agent", "Task":
            action = .delegate(description: text("description"), type: input["subagent_type"] as? String)
        case "AskUserQuestion":
            let asked = input["questions"] as? [[String: Any]] ?? []
            action = .ask(
                asked.map { question in
                    let options = (question["options"] as? [[String: Any]] ?? []).compactMap { option in
                        (option["label"] as? String).map {
                            Question.Option($0, description: option["description"] as? String)
                        }
                    }
                    return Question(
                        question["question"] as? String ?? "", options: options,
                        allowsMany: question["multiSelect"] as? Bool == true)
                })
        case "ExitPlanMode": action = .plan(text("plan"))
        default: action = .other(name)
        }
        self.init(id: id, name: name, action: action)
    }

    /// The same tool on the same thing, whatever their ids.
    func isSame(as other: ToolCall) -> Bool { name == other.name && action == other.action }
}

/// What a tool gave. Its shapes are not documented: each field can be missing.
public struct ToolResult: Equatable, Sendable {
    public struct Answer: Equatable, Sendable {
        public var question: String
        public var answer: String
    }

    /// The most that is kept of what a tool said.
    static let longest = 10_000

    public var added: Int?
    public var removed: Int?
    public var linesRead: Int?
    public var filesFound: Int?
    public var isImage = false
    public var answers: [Answer] = []
    public var output: String?
    /// `output` is only its start.
    public var isCut = false
    /// The sub-agent that it started.
    public var agent: String?
    /// The sub-agent goes on after the tool.
    public var goesOn = false

    public init() {}

    init(_ response: Any?) {
        if let text = response as? String { keep(text) }
        if let blocks = response as? [[String: Any]] { keep(Self.text(of: blocks)) }
        guard let response = response as? [String: Any] else { return }
        let patch = response["structuredPatch"] as? [[String: Any]] ?? []
        let lines = patch.flatMap { $0["lines"] as? [String] ?? [] }
        if !lines.isEmpty {
            added = lines.count { $0.hasPrefix("+") }
            removed = lines.count { $0.hasPrefix("-") }
        } else if response["type"] as? String == "create", let content = response["content"] as? String {
            added = Self.lineCount(content)
            removed = 0
        }
        linesRead = (response["file"] as? [String: Any])?["numLines"] as? Int
        // A search that shows lines counts no file.
        if response["mode"] as? String != "content" { filesFound = response["numFiles"] as? Int }
        isImage = response["type"] as? String == "image" || response["isImage"] as? Bool == true
        answers = (response["answers"] as? [String: Any] ?? [:])
            .compactMap { question, answer in
                (answer as? String).map { Answer(question: question, answer: $0) }
            }
            .sorted { $0.question < $1.question }
        agent = response["agentId"] as? String
        goesOn = response["isAsync"] as? Bool == true
        // An agent that goes on has said nothing yet.
        guard !goesOn else { return }

        let printed = [response["stdout"], response["stderr"]].compactMap { $0 as? String }.filter { !$0.isEmpty }
        if !printed.isEmpty {
            keep(printed.joined(separator: "\n"))
        } else if let found = response["filenames"] as? [String], !found.isEmpty {
            keep(found.joined(separator: "\n"))
        } else if response["mode"] as? String == "content", let content = response["content"] as? String {
            keep(content)
        } else if let blocks = response["content"] as? [[String: Any]] {
            keep(Self.text(of: blocks))
        } else if let result = response["result"] as? String {
            keep(result)
        }
    }

    mutating func keep(_ text: String) {
        guard !text.isEmpty else { return }
        (output, isCut) = Self.cut(text)
    }

    static func cut(_ text: String) -> (text: String, isCut: Bool) {
        // The count of the bytes first: that of the characters reads them all.
        guard text.utf8.count > longest, text.count > longest else { return (text, false) }
        return (String(text.prefix(longest)), true)
    }

    private static func text(of blocks: [[String: Any]]) -> String {
        blocks.compactMap { $0["text"] as? String }.joined(separator: "\n")
    }

    private static func lineCount(_ text: String) -> Int {
        let breaks = text.utf8.count { $0 == UInt8(ascii: "\n") }
        return text.isEmpty || text.hasSuffix("\n") ? breaks : breaks + 1
    }
}
