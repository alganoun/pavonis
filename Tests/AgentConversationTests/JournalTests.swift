import Foundation
import Testing

@testable import AgentConversation

@Suite struct JournalTests {
    @Test func aLineThatCannotBeReadOrAnUnknownEventIsLeftOut() {
        for text in [
            "", "1.0", "1.0 {", "soon {\"session_id\":\"a\",\"hook_event_name\":\"Stop\"}",
            line("PreCompact", 1), line("SessionStart", 1, ["source": "later"]), line("PreToolUse", 1),
            "1.0 {\"hook_event_name\":\"Stop\"}",
        ] {
            #expect(JournalEvent(line: text) == nil, "\(text)")
        }
    }

    @Test func whatWasPastedComesWithoutItsMarksAndImagesAreCounted() {
        let said: [String: Any] = [
            "prompt": "Lis\n<pasted_content id=\"1\">\nune trace\n</pasted_content id=\"1\">\nmerci",
            "attachments": [["type": "image"], ["type": "document"], ["type": "image"]],
        ]
        let event = JournalEvent(line: line("UserPromptSubmit", 1, said))
        #expect(event?.kind == .prompt("Lis\nune trace\nmerci", images: 2))
    }

    @Test func theEndOfASubAgentIsNotAWordOfTheUser() {
        let notice = "<task-notification>\n<status>completed</status>\n<summary>Agent \"Chercher\" finished</summary>\n"
        #expect(
            JournalEvent(line: line("UserPromptSubmit", 1, ["prompt": notice]))?.kind
                == .task(summary: "Agent \"Chercher\" finished"))
    }

    @Test func aResultKeepsWhatItsShapeSays() {
        func result(_ response: Any) -> ToolResult? { results(transcript([end(response)]).current).first }
        func end(_ response: Any) -> String { tool("PostToolUse", 1, "t", ["tool_response": response]) }
        func tool(_ event: String, _ at: Double, _ id: String, _ more: [String: Any]) -> String {
            line(event, at, more.merging(["tool_name": "Read", "tool_use_id": id]) { $1 })
        }

        let patch = [["lines": ["+a", "+", " b", "-c", "+d"]]]
        let edit = result(["structuredPatch": patch])
        #expect(edit?.added == 3 && edit?.removed == 1 && edit?.output == nil)
        let made = result(["type": "create", "content": "one\ntwo\n", "structuredPatch": [Any]()])
        #expect(made?.added == 2 && made?.removed == 0)
        #expect(result(["type": "text", "file": ["numLines": 12, "content": "…"]])?.linesRead == 12)
        #expect(result(["mode": "files_with_matches", "numFiles": 2, "filenames": ["a", "b"]])?.filesFound == 2)
        let shown = result(["mode": "content", "numFiles": 0, "content": "a:1"])
        #expect(shown?.filesFound == nil && shown?.output == "a:1")
        #expect(result(["type": "image"])?.isImage == true)
        #expect(result(["stdout": "out", "stderr": "err"])?.output == "out\nerr")
        #expect(result(["answers": ["Lequel ?": "Le premier"]])?.answers.map(\.answer) == ["Le premier"])
        #expect(result([["type": "text", "text": "from a server"]])?.output == "from a server")
        let long = result(String(repeating: "é", count: 10_001))
        #expect(long?.output?.count == 10_000 && long?.isCut == true)
        #expect(result(String(repeating: "é", count: 10_000))?.isCut == false)
        // Nothing of it is needed.
        #expect(result(["new": ["shape"]]) == ToolResult())
        #expect(results(transcript([tool("PostToolUse", 1, "t", [:])]).current) == [ToolResult()])
    }

    @Test func theReaderGivesWholeLinesOnlyAndStartsAgainOnAShorterFile() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "journal-\(UUID().uuidString).jsonl")
        defer { try? FileManager.default.removeItem(at: file) }
        let reader = JournalReader<JournalEvent>(file)
        var read = await reader.read()
        #expect(read.events.isEmpty && !read.isAgain)

        let stop = line("Stop", 1)
        let half = String(prompt(2, "été").dropLast(4))
        try Data("\(stop)\nnot a line\n\(half)".utf8).write(to: file)
        read = await reader.read()
        #expect(read.events.map(\.kind) == [.stopped] && !read.isAgain)

        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("\(prompt(2, "été").suffix(4))\n".utf8))
        try handle.close()
        read = await reader.read()
        #expect(read.events.map(\.kind) == [.prompt("été", images: 0)])
        #expect(await reader.read().events.isEmpty)

        try Data("\(stop)\n".utf8).write(to: file)
        read = await reader.read()
        #expect(read.events.map(\.kind) == [.stopped] && read.isAgain)
    }
}
