import AgentConversation
import Foundation

/// What the conversation page draws, one under the other.
struct ConversationBlock: Identifiable, Equatable {
    struct Row: Identifiable, Equatable {
        let id: Int
        let tool: Conversation.Tool
    }

    enum Content: Equatable {
        case prompt(String, images: Int)
        /// Who talks, and since when: once in each turn.
        case agent(Date)
        case text(Conversation.Message)
        /// Tools that follow each other.
        case tools([Row])
        case notice(Conversation.Notice)
    }

    let id: Int
    var content: Content

    static func all(_ items: [Conversation.Item]) -> [ConversationBlock] {
        var blocks: [ConversationBlock] = []
        var isNamed = false
        /// The line of the agent, before the first thing that it does in a turn. Items are numbered from 1.
        func name(before item: Conversation.Item) {
            if !isNamed { blocks.append(ConversationBlock(id: -item.id, content: .agent(item.at))) }
            isNamed = true
        }
        for item in items {
            switch item.content {
            case .prompt(let text, let images):
                isNamed = false
                blocks.append(ConversationBlock(id: item.id, content: .prompt(text, images: images)))
            case .notice(let notice):
                if case .task = notice { isNamed = false }
                blocks.append(ConversationBlock(id: item.id, content: .notice(notice)))
            case .text(let message):
                // The last batch of a message can be empty, and come first.
                guard !message.text.isEmpty else { continue }
                name(before: item)
                blocks.append(ConversationBlock(id: item.id, content: .text(message)))
            case .tool(let tool):
                name(before: item)
                let row = Row(id: item.id, tool: tool)
                if let last = blocks.indices.last, case .tools(let rows) = blocks[last].content {
                    blocks[last].content = .tools(rows + [row])
                } else {
                    blocks.append(ConversationBlock(id: item.id, content: .tools([row])))
                }
            }
        }
        return blocks
    }

    /// The files that changed since the last message of the user, the last one changed first.
    static func changedFiles(_ items: [Conversation.Item]) -> [String] {
        var files: [String] = []
        for item in items.reversed() {
            if case .prompt = item.content { break }
            guard case .tool(let tool) = item.content, case .done = tool.state else { continue }
            switch tool.call.action {
            case .edit(let file), .write(let file): if !files.contains(file) { files.append(file) }
            default: break
            }
        }
        return files
    }
}
