import Foundation

/// One line of a journal: the time, then what a hook was told. What comes from Claude Code is read here only.
public struct JournalEvent: Equatable, Sendable {
    public enum Source: String, Sendable { case startup, resume, clear, compact, fork }

    public enum Outcome: Equatable, Sendable {
        case done(ToolResult)
        case failed(String)
        /// Refused without asking the user, with the reason.
        case denied(String)
    }

    public enum Kind: Equatable, Sendable {
        case started(Source)
        case ended
        case prompt(String, images: Int)
        /// A task that was going on has ended. Claude Code gives it as a prompt.
        case task(summary: String)
        /// Some whole lines of a message.
        case text(message: String, index: Int, isFinal: Bool, delta: String)
        case toolStarted(ToolCall)
        case toolEnded(ToolCall, Outcome)
        case permissionRequested(ToolCall)
        case subagentStopped
        case stopped
        /// The API gave an error.
        case failed(String)
        case interrupted
    }

    public var at: Date
    public var session: String
    /// The sub-agent that it happens in, and what kind it is.
    public var agent: String?
    public var agentType: String?
    public var kind: Kind

    public init(at: Date, session: String, agent: String? = nil, agentType: String? = nil, kind: Kind) {
        (self.at, self.session, self.agent, self.agentType, self.kind) = (at, session, agent, agentType, kind)
    }

    /// Nil for a line that cannot be read and for an event that is not known.
    public init?(line: some StringProtocol) {
        guard let space = line.firstIndex(of: " "), let time = Double(line[..<space]),
            let data = line[line.index(after: space)...].data(using: .utf8),
            let said = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            let session = said["session_id"] as? String, let name = said["hook_event_name"] as? String,
            let kind = Self.kind(of: name, said)
        else { return nil }
        self.init(
            at: Date(timeIntervalSince1970: time), session: session, agent: said["agent_id"] as? String,
            agentType: said["agent_type"] as? String, kind: kind)
    }

    private static func kind(of name: String, _ said: [String: Any]) -> Kind? {
        func text(_ key: String) -> String { said[key] as? String ?? "" }
        func call(id: String?) -> ToolCall? {
            (said["tool_name"] as? String).map {
                ToolCall(id: id, name: $0, input: said["tool_input"] as? [String: Any] ?? [:])
            }
        }
        /// A call that started and ends has an id, which pairs them.
        var paired: ToolCall? { (said["tool_use_id"] as? String).flatMap { call(id: $0) } }

        switch name {
        case "SessionStart": return Source(rawValue: text("source")).map(Kind.started)
        case "SessionEnd": return .ended
        case "UserPromptSubmit":
            let prompt = text("prompt")
            if prompt.hasPrefix("<task-notification>") {
                let summary = prompt.firstMatch(of: /<summary>(.*?)<\/summary>/.dotMatchesNewlines())
                return .task(summary: summary.map { String($0.1) } ?? "")
            }
            let attachments = said["attachments"] as? [[String: Any]] ?? []
            return .prompt(typed(prompt), images: attachments.count { $0["type"] as? String == "image" })
        case "MessageDisplay":
            return (said["message_id"] as? String).map {
                .text(
                    message: $0, index: said["index"] as? Int ?? 0, isFinal: said["final"] as? Bool == true,
                    delta: text("delta"))
            }
        case "PreToolUse": return paired.map(Kind.toolStarted)
        case "PostToolUse": return paired.map { .toolEnded($0, .done(ToolResult(said["tool_response"]))) }
        case "PostToolUseFailure": return paired.map { .toolEnded($0, .failed(ToolResult.cut(text("error")).text)) }
        case "PermissionDenied": return paired.map { .toolEnded($0, .denied(text("reason"))) }
        case "PermissionRequest": return call(id: nil).map(Kind.permissionRequested)
        case "SubagentStop": return said["agent_id"] is String ? .subagentStopped : nil
        case "Stop": return .stopped
        case "StopFailure":
            return .failed(said["last_assistant_message"] as? String ?? text("error"))
        case "Interrupt": return .interrupted
        default: return nil
        }
    }

    /// Without the lines that Claude Code puts around what was pasted.
    private static func typed(_ prompt: String) -> String {
        guard prompt.contains("pasted_content") else { return prompt }
        return prompt.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { $0.wholeMatch(of: /<\/?pasted_content id="[^"]*">/) == nil }
            .joined(separator: "\n")
    }
}
