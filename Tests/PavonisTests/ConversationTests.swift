import AgentConversation
import Foundation
import GitLab
import SwiftUI
import Testing

@testable import Pavonis

@Suite struct ConversationTests {
    /// What a journal with these events gives.
    private func items(_ kinds: [JournalEvent.Kind]) -> [Conversation.Item] {
        var transcript = Transcript()
        for (second, kind) in ([.started(.startup)] + kinds).enumerated() {
            transcript.apply(JournalEvent(at: Date(timeIntervalSince1970: Double(second)), session: "s", kind: kind))
        }
        return transcript.current?.items ?? []
    }

    private func text(_ id: String, _ text: String) -> JournalEvent.Kind {
        .text(message: id, index: 0, isFinal: true, delta: text)
    }

    private func call(_ id: String, _ action: ToolCall.Action) -> ToolCall {
        ToolCall(id: id, name: "Tool", action: action)
    }

    private func done(_ id: String, _ action: ToolCall.Action) -> [JournalEvent.Kind] {
        [.toolStarted(call(id, action)), .toolEnded(call(id, action), .done(ToolResult()))]
    }

    @Test func theAgentIsNamedOnceInATurnAndToolsThatFollowEachOtherAreOneBlock() {
        var events: [JournalEvent.Kind] = [.prompt("Un", images: 0), text("m1", "Je lis.")]
        events += done("a", .read("/a")) + done("b", .read("/b"))
        events += [text("empty", "")] + done("c", .read("/c"))
        events += [text("m2", "Fini."), .started(.compact)] + done("d", .read("/d"))
        events += [.task(summary: "Agent \"Tests\" finished"), text("m3", "Bien.")]
        let blocks = ConversationBlock.all(items(events))
        let shape = blocks.map { block in
            switch block.content {
            case .prompt(let text, _): text
            case .agent: "agent"
            case .text(let message): message.text
            case .tools(let rows): "tools \(rows.compactMap(\.tool.call.id).joined())"
            case .notice: "notice"
            }
        }
        #expect(
            shape == [
                "Un", "agent", "Je lis.", "tools abc", "Fini.", "notice", "tools d", "notice", "agent", "Bien.",
            ])
        #expect(Set(blocks.map(\.id)).count == blocks.count)
    }

    @Test func theFilesOfTheLastTurnThatWereChangedLastComeFirst() {
        var events: [JournalEvent.Kind] = [.prompt("Un", images: 0)] + done("1", .edit("/old"))
        events += [.prompt("Deux", images: 0)] + done("2", .edit("/a")) + done("3", .write("/b"))
        events += done("4", .edit("/a")) + done("5", .read("/c"))
        events += [.toolStarted(call("6", .edit("/d"))), .toolEnded(call("6", .edit("/d")), .failed("No"))]
        #expect(ConversationBlock.changedFiles(items(events)) == ["/a", "/b"])
    }

    /// The row of a tool, as it is after its end if it has one.
    private func row(_ action: ToolCall.Action, _ outcome: JournalEvent.Outcome? = nil) throws -> Conversation.Tool {
        let events: [JournalEvent.Kind] =
            [.toolStarted(call("t", action))] + (outcome.map { [.toolEnded(call("t", action), $0)] } ?? [])
        guard case .tool(let tool) = items(events).last?.content else { throw CancellationError() }
        return tool
    }

    @Test func aRowSaysWhatItDidAndOpensOnWhatItSaid() throws {
        var result = ToolResult()
        (result.added, result.removed, result.output) = (3, 1, "ok")
        let edit = try row(.edit("/web/refund.ts"), .done(result))
        #expect(edit.call.title == "Modifier refund.ts" && edit.side == "+3 −1" && edit.detail?.text == "ok")
        let run = try row(.run(command: "npm test\n  --watch", description: nil))
        #expect(run.call.title == "npm test   --watch" && run.side == "En cours" && run.detail == nil)
        let failed = try row(.search("frais"), .failed("Rien"))
        #expect(failed.side == "Échec" && failed.detail?.text == "Rien")
        #expect(try row(.plan("Le plan")).with(.stopped).detail?.text == "Le plan")
        var lines = ToolResult()
        lines.linesRead = 1
        #expect(try row(.read("/a"), .done(lines)).side == "1 ligne")
    }

    @Test func theEndOfASubAgentIsSaidInFrench() {
        #expect(Conversation.Notice.task(summary: "Agent \"Tests\" finished").words == "Sous-agent terminé : Tests")
        #expect(Conversation.Notice.task(summary: "Background command done").words == "Background command done")
    }

    @Test func inEnglishARowSaysWhatItDid() throws {
        try AppLanguage.$current.withValue(.english) {
            let edit = try row(.edit("/web/refund.ts"))
            #expect(edit.call.title == "Edit refund.ts" && edit.side == "Running")
            #expect(edit.call.permission == "Allow: Edit refund.ts?")
            #expect(edit.with(.stopped).side == "Interrupted")
            #expect(try row(.search("frais"), .failed("Rien")).side == "Failed")
            #expect(try row(.read("/a"), .denied("No")).side == "Denied")
            #expect(try row(.write("/a")).call.title == "Write a")
            #expect(try row(.delete("/a")).call.title == "Delete a")
            #expect(try row(.search("frais")).call.title == "Search for “frais”")
            #expect(try row(.delegate(description: "Tests", type: nil)).call.title == "Subagent: Tests")
            for (count, words) in [(0, "0 files"), (1, "1 file"), (2, "2 files")] {
                var result = ToolResult()
                result.filesFound = count
                #expect(try row(.search("frais"), .done(result)).side == words)
            }
        }
    }

    @Test func theEndOfASubAgentIsSaidInEnglish() {
        AppLanguage.$current.withValue(.english) {
            #expect(Conversation.Notice.task(summary: "Agent \"Tests\" finished").words == "Subagent done: Tests")
        }
    }

    @Test func aLinkOfTheAgentOpensAWebPageOrAFileThatExists() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appending(path: "src"), withIntermediateDirectories: true)
        try Data().write(to: folder.appending(path: "src/a b.ts"))
        let root = folder.path
        /// The link as the page gets it from the Markdown.
        func follow(_ written: String) throws -> ConversationLink? {
            let blocks = Markdown("[x](\(written))", page: ConversationLink.project).blocks
            guard case .text(let text) = blocks.first, let url = text.runs.compactMap(\.link).first else { return nil }
            return ConversationLink(url, root: root)
        }
        #expect(
            try follow("https://example.com/a") == .web(try #require(URL(string: "https://example.com/a"))))
        for written in ["src/a%20b.ts", "./src/a%20b.ts", "\(root)/src/a%20b.ts"] {
            guard case .file(let path) = try follow(written) else {
                Issue.record("\(written) opens nothing")
                continue
            }
            #expect(path.hasSuffix("/src/a b.ts"))
        }
        for written in ["src", "gone.ts", "file:///etc/hosts", "#titre", "ssh://example.com"] {
            #expect(try follow(written) == nil, "\(written)")
        }
        let number = Markdown("Voir #12", page: ConversationLink.project).blocks
        guard case .text(let text) = number.first, let url = text.runs.compactMap(\.link).first else { return }
        #expect(ConversationLink(url, root: root) == nil)
    }

    /// The page of a text that grows at its end.
    @MainActor @Test func thePageStaysAtTheEndForWhoIsThereAndLeavesTheOthersWhereTheyRead() {
        let scroll = PageScroll()
        func move(offset: CGFloat, content: CGFloat) -> CGFloat? {
            scroll.move(to: PageScroll.Place(offset: offset, height: 500, content: content), followsEnd: true)
        }
        #expect(move(offset: 0, content: 1000) == 500, "a new page opens at its end")
        #expect(move(offset: 500, content: 1000) == nil)
        #expect(move(offset: 500, content: 1200) == 700)
        #expect(move(offset: 700, content: 1200) == nil)
        #expect(move(offset: 100, content: 1200) == nil, "the reader goes up")
        #expect(move(offset: 100, content: 1400) == nil)
        scroll.addAbove()
        #expect(move(offset: 100, content: 2050) == 750, "the same lines stay in sight")
    }
}
