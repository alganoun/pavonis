import Foundation
import Testing

@testable import AgentConversation

/// A journal line, as the hooks write it: the time, then what Claude Code said.
func line(_ event: String, _ at: Double, session: String = "a", _ said: [String: Any] = [:]) -> String {
    var object = said
    object["session_id"] = session
    object["hook_event_name"] = event
    let data = (try? JSONSerialization.data(withJSONObject: object, options: .sortedKeys)) ?? Data()
    return "\(at) \(String(decoding: data, as: UTF8.self))"
}

/// What a transcript makes of some lines, all of which must be readable.
func transcript(_ lines: [String], sourceLocation: SourceLocation = #_sourceLocation) -> Transcript {
    var transcript = Transcript()
    for line in lines {
        if let event = JournalEvent(line: line) {
            transcript.apply(event)
        } else {
            Issue.record("not read: \(line)", sourceLocation: sourceLocation)
        }
    }
    return transcript
}

func start(_ at: Double, _ source: String = "startup", session: String = "a") -> String {
    line("SessionStart", at, session: session, ["source": source])
}

func prompt(_ at: Double, _ text: String = "Vas-y", session: String = "a") -> String {
    line("UserPromptSubmit", at, session: session, ["prompt": text])
}

func message(
    _ at: Double, _ id: String, _ delta: String, index: Int = 0, final: Bool = true, session: String = "a"
) -> String {
    line("MessageDisplay", at, session: session, ["message_id": id, "index": index, "final": final, "delta": delta])
}

func tool(
    _ event: String, _ at: Double, _ id: String?, _ name: String = "Read",
    _ input: [String: Any] = ["file_path": "/atelier/refund.ts"], session: String = "a", said more: [String: Any] = [:]
) -> String {
    var said: [String: Any] = ["tool_name": name, "tool_input": input]
    said["tool_use_id"] = id
    return line(event, at, session: session, said.merging(more) { $1 })
}

/// The items in a few letters: what a test expects to see, in its order.
func shape(_ conversation: Conversation?) -> [String] {
    (conversation?.items ?? []).map { item in
        switch item.content {
        case .prompt(let text, _): "prompt \(text)"
        case .text(let message): "text \(message.text)"
        case .tool(let tool):
            switch tool.state {
            case .running: "\(tool.call.name) running"
            case .done: "\(tool.call.name) done"
            case .failed: "\(tool.call.name) failed"
            case .stopped: "\(tool.call.name) stopped"
            case .denied: "\(tool.call.name) denied"
            }
        case .notice(let notice):
            switch notice {
            case .compacted: "compacted"
            case .resumed: "resumed"
            case .interrupted: "interrupted"
            case .failed(let error): "failed \(error)"
            case .task(let summary): "task \(summary)"
            }
        }
    }
}

func tools(_ conversation: Conversation?) -> [Conversation.Tool] {
    (conversation?.items ?? []).compactMap { if case .tool(let tool) = $0.content { tool } else { nil } }
}

func results(_ conversation: Conversation?) -> [ToolResult] {
    tools(conversation).compactMap { if case .done(let result) = $0.state { result } else { nil } }
}
