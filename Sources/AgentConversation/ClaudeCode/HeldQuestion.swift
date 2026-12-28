import Foundation

/// A question of Claude Code whose hook waits for an answer. The terminal shows it too, and the first answer counts.
public struct HeldQuestion: Equatable, Identifiable, Sendable {
    public enum Answer: Equatable, Sendable {
        case allow
        /// Stops the turn, as « No » does in the terminal.
        case refuse
        /// The labels that were chosen, by the text of their question.
        case choices([String: [String]])
    }

    public let id: UUID
    /// When Claude Code asked.
    public let at: Date
    public let journal: String
    /// The conversation that it is in.
    public let session: String
    public let call: ToolCall
    /// All that a tool would do, to read before allowing it. Nil for a question with options.
    public let details: String?
    /// What the tool was given, as JSON: an answer gives it back whole.
    private let input: Data

    /// Nil when the page cannot answer it. While its hook runs, the terminal does not show what a sub-agent asks. The
    /// answer to a plan also chooses a mode, which only the terminal offers. What is too long to show whole is not
    /// allowed from here.
    init?(line: some StringProtocol) {
        let parts = line.split(separator: " ", maxSplits: 2)
        guard parts.count == 3, let time = Double(parts[0]), UUID(uuidString: String(parts[1])) != nil,
            let said = (try? JSONSerialization.jsonObject(with: Data(parts[2].utf8))) as? [String: Any],
            let session = said["session_id"] as? String, let name = said["tool_name"] as? String,
            said["agent_id"] == nil
        else { return nil }
        let given = said["tool_input"] as? [String: Any] ?? [:]
        let call = ToolCall(id: nil, name: name, input: given)
        switch call.action {
        case .plan: return nil
        case .ask(let questions):
            // Answers go by the text of their question.
            guard !questions.isEmpty, Set(questions.map(\.text)).count == questions.count,
                questions.allSatisfy({ !$0.options.isEmpty })
            else { return nil }
            details = nil
        default:
            guard let whole = Self.whole(call.action, given) else { return nil }
            details = whole
        }
        guard let input = try? JSONSerialization.data(withJSONObject: given) else { return nil }
        id = UUID()
        at = Date(timeIntervalSince1970: time)
        (journal, self.session, self.call, self.input) = (String(parts[1]), session, call, input)
    }

    /// All that a tool was given. Nil when it is too long to show whole.
    static func whole(_ action: ToolCall.Action, _ given: [String: Any]) -> String? {
        let (text, isCut) = ToolResult.cut(details(of: action, given))
        return isCut ? nil : text
    }

    /// The part that matters most as it was written, then the rest, so that nothing is allowed unseen.
    private static func details(of action: ToolCall.Action, _ given: [String: Any]) -> String {
        var rest = given
        func take(_ key: String) -> String? { rest.removeValue(forKey: key) as? String }
        func signed(_ text: String, _ sign: String) -> String {
            text.split(separator: "\n", omittingEmptySubsequences: false).map { sign + $0 }.joined(separator: "\n")
        }
        /// OpenCode can name the same file twice.
        func path() -> String? {
            let (path, same) = (rest["path"] as? String, rest["filePath"] as? String)
            guard path == nil || same == nil || path == same else { return nil }
            (rest["path"], rest["filePath"]) = (nil, nil)
            return path ?? same
        }
        var parts: [String?] = []
        switch action {
        case .run:
            rest["description"] = nil
            parts = [take("command")]
        case .edit:
            parts = [
                take("file_path") ?? take("notebook_path") ?? path(),
                (take("old_string") ?? take("oldString")).map { signed($0, "- ") },
                (take("new_string") ?? take("newString")).map { signed($0, "+ ") },
            ]
            for key in ["replace_all", "replaceAll"] where rest[key] as? Bool == false { rest[key] = nil }
        case .write: parts = [take("file_path") ?? path(), take("content").map { signed($0, "+ ") }]
        default: break
        }
        if !rest.isEmpty,
            let json = try? JSONSerialization.data(
                withJSONObject: rest, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        {
            parts.append(String(decoding: json, as: UTF8.self))
        }
        return parts.compactMap(\.self).joined(separator: "\n")
    }

    /// What the hook prints. Nil when a question has no choice.
    func output(_ answer: Answer) -> Data? {
        let decision: [String: Any]
        switch answer {
        case .allow: decision = ["behavior": "allow"]
        case .refuse: decision = ["behavior": "deny", "message": "The user refused.", "interrupt": true]
        case .choices(let chosen):
            guard case .ask(let questions) = call.action,
                questions.allSatisfy({ chosen[$0.text]?.isEmpty == false }),
                var given = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any]
            else { return nil }
            // As the terminal joins them.
            given["answers"] = chosen.mapValues { labels in
                labels.count == 1
                    ? labels[0] : labels.map { $0.contains(",") ? "\"\($0)\"" : $0 }.joined(separator: ", ")
            }
            decision = ["behavior": "allow", "updatedInput": given]
        }
        let output: [String: Any] = ["hookEventName": "PermissionRequest", "decision": decision]
        return try? JSONSerialization.data(withJSONObject: ["hookSpecificOutput": output])
    }
}
