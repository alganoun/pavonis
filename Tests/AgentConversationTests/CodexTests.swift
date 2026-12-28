import Foundation
import Testing

@testable import AgentConversation

@Suite struct CodexTests {
    private func json(_ text: String) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    }

    /// What the server says of a turn, as Codex 0.180.0 did for a made-up model.
    private func turn(_ items: String, status: String = "completed", error: String = "null") throws -> [String: Any] {
        try json(
            """
            {"id":"turn","itemsView":"full","status":"\(status)","error":\(error),"startedAt":1000,"completedAt":1010,
            "items":[\(items)]}
            """)
    }

    private let prompt = #"{"type":"userMessage","id":"u","content":[{"type":"text","text":"Vas-y"}]}"#

    private func command(_ status: String, _ command: String, _ action: String, output: String = "ok") -> String {
        """
        {"type":"commandExecution","id":"c","command":\(command),"status":"\(status)","commandActions":[\(action)],
        "aggregatedOutput":"\(output)","exitCode":0,"startedAtMs":1001000,"completedAtMs":1002000}
        """
    }

    @Test func theHistoryIsReadWhole() throws {
        var thread = CodexThread(id: "t")
        let change = """
            {"type":"fileChange","id":"f","status":"completed","changes":[
            {"path":"/w/a.ts","kind":{"type":"update","move_path":null},"diff":"@@ -1 +1,2 @@\\n-un\\n+deux\\n+trois\\n"},
            {"path":"/w/b.ts","kind":{"type":"add"},"diff":"un\\ndeux\\n"},
            {"path":"/w/c.ts","kind":{"type":"delete"},"diff":"un\\n"}]}
            """
        try thread.add(turns: [
            turn(
                [
                    prompt, #"{"type":"reasoning","id":"r","summary":[],"content":[]}"#,
                    command(
                        "completed", #""/bin/zsh -lc 'cat a.ts'""#,
                        #"{"type":"read","command":"cat a.ts","path":"/w/a.ts"}"#),
                    change, #"{"type":"agentMessage","id":"m","text":"C’est **fait**."}"#,
                    #"{"type":"contextCompaction","id":"z"}"#,
                ].joined(separator: ","))
        ])
        #expect(
            shape(thread.conversation) == [
                "prompt Vas-y", "shell done", "apply_patch done", "apply_patch done", "apply_patch done",
                "text C’est **fait**.", "compacted",
            ])
        let tools = thread.conversation.items.compactMap { if case .tool(let tool) = $0.content { tool } else { nil } }
        #expect(
            tools.map(\.call.action) == [.read("/w/a.ts"), .edit("/w/a.ts"), .write("/w/b.ts"), .delete("/w/c.ts")])
        let lines = tools.dropFirst().map { tool -> [Int?] in
            guard case .done(let result) = tool.state else { return [] }
            return [result.added, result.removed]
        }
        #expect(lines == [[2, 1], [2, 0], [0, 1]])
        #expect(!thread.conversation.isWorking && thread.turn == nil)
    }

    @Test func aTurnIsReadAsItComes() throws {
        var thread = CodexThread(id: "t")
        try thread.apply("turn/started", json(#"{"threadId":"t","turn":{"id":"turn"}}"#))
        #expect(thread.conversation.isWorking && thread.turn == "turn")
        try thread.apply("item/completed", ["item": json(prompt)])
        try thread.apply("item/started", json(#"{"item":{"type":"agentMessage","id":"m","text":""}}"#))
        #expect(shape(thread.conversation) == ["prompt Vas-y"])
        for piece in ["Je ", "lis."] { try thread.apply("item/agentMessage/delta", ["itemId": "m", "delta": piece]) }
        #expect(shape(thread.conversation) == ["prompt Vas-y", "text Je lis."])
        try thread.apply("item/completed", json(#"{"item":{"type":"agentMessage","id":"m","text":"Je lis."}}"#))
        let running = command("inProgress", #""ls -l""#, #"{"type":"unknown","command":"ls -l"}"#)
        // Said twice, as when the page joins a turn that goes on.
        for _ in 1...2 { try thread.apply("item/started", ["item": json(running)]) }
        #expect(shape(thread.conversation).suffix(2) == ["text Je lis.", "shell running"])
        try thread.apply(
            "turn/completed", ["turn": turn("", status: "interrupted")])
        #expect(shape(thread.conversation).suffix(2) == ["shell stopped", "interrupted"])
        #expect(!thread.conversation.isWorking && thread.turn == nil)
    }

    @Test func aTurnThatFailedSaysWhy() throws {
        var thread = CodexThread(id: "t")
        try thread.add(turns: [turn(prompt, status: "failed", error: #"{"message":"Quota atteint"}"#)])
        #expect(thread.conversation.items.last?.content == .notice(.failed("Quota atteint")))
    }

    @Test func aPermissionIsAnsweredWithWhatItWasAskedFor() throws {
        var thread = CodexThread(id: "t")
        let asked = try json(
            """
            {"itemId":"c","command":"/bin/zsh -lc \\"echo 'a b' && rm x\\"","reason":"Hors du dossier",
            "commandActions":[{"type":"unknown","command":"echo 'a b'"},{"type":"unknown","command":"rm x"}],
            "availableDecisions":["accept",{"acceptWithExecpolicyAmendment":{}},"cancel"],"networkApprovalContext":null}
            """)
        for _ in 1...2 { try thread.ask(0, "item/commandExecution/requestApproval", asked) }
        #expect(thread.requests.count == 1)
        let request = try #require(thread.requests.first)
        #expect(request.question?.call.action == .run(command: "echo 'a b' && rm x", description: nil))
        #expect(request.question?.details == "echo 'a b' && rm x")
        #expect(request.question?.reason == "Hors du dossier")
        #expect(request.result(.allow)?["decision"] as? String == "accept")
        #expect(request.result(.refuse)?["decision"] as? String == "cancel")
        #expect(request.result(.choices([:])) == nil)
        try thread.apply("serverRequest/resolved", ["requestId": 0])
        #expect(thread.requests.isEmpty)
    }

    @Test func aChangeOfFilesShowsAllOfIt() throws {
        var thread = CodexThread(id: "t")
        let item =
            #"{"item":{"type":"fileChange","id":"f","status":"inProgress","changes":[{"path":"/w/a","kind":{"type":"add"},"diff":"un\n"}]}}"#
        try thread.apply("item/started", json(item))
        try thread.ask("a", "item/fileChange/requestApproval", ["itemId": "f"])
        #expect(thread.requests.first?.question?.details == "/w/a\nun\n")
        #expect(thread.requests.first?.question?.call.action == .write("/w/a"))
    }

    @Test func theChoicesGoToTheirQuestion() throws {
        var thread = CodexThread(id: "t")
        let asked = try json(
            """
            {"itemId":"q","questions":[{"id":"frais","question":"Garder ?","isSecret":false,
            "options":[{"label":"Oui","description":"Toujours"},{"label":"Non","description":""}]}]}
            """)
        try thread.ask(3, "item/tool/requestUserInput", asked)
        let request = try #require(thread.requests.first)
        #expect(
            request.question?.call.action
                == .ask([
                    .init("Garder ?", options: [.init("Oui", description: "Toujours"), .init("Non", description: "")])
                ]))
        let answers = request.result(.choices(["Garder ?": ["Non"]]))?["answers"] as? [String: [String: [String]]]
        #expect(answers == ["frais": ["answers": ["Non"]]])
        #expect(request.result(.choices([:])) == nil && request.result(.allow) == nil)
    }

    @Test(arguments: [
        (
            "item/commandExecution/requestApproval",
            #"{"itemId":"c","command":"curl x","networkApprovalContext":{"host":"x"}}"#
        ),
        ("item/fileChange/requestApproval", #"{"itemId":"unknown"}"#),
        (
            "item/tool/requestUserInput",
            #"{"questions":[{"id":"a","question":"Clé ?","isSecret":true,"options":[{"label":"x"}]}]}"#
        ),
        ("mcpServer/elicitation/request", #"{}"#),
    ])
    func whatThePageCannotShowIsForTheTerminal(_ method: String, _ said: String) throws {
        var thread = CodexThread(id: "t")
        try thread.ask(1, method, json(said))
        #expect(thread.requests.count == 1 && thread.requests.first?.question == nil)
    }

    @Test func aCodexThatChangedIsNotReadByHalves() throws {
        var thread = CodexThread(id: "t")
        #expect(throws: CodexThread.Unreadable.self) { try thread.add(turns: [["id": "x"]]) }
        #expect(throws: CodexThread.Unreadable.self) {
            try thread.apply("item/completed", ["item": ["type": "agentMessage", "id": "m", "body": "?"]])
        }
        // Another kind of item is only a tool without a name that we know.
        try thread.apply("item/completed", ["item": ["type": "hologram", "id": "h"]])
        #expect(shape(thread.conversation) == ["hologram done"])
    }

    // MARK: Which conversation

    @Test func theConversationOnScreenIsTheLastOneThatTheTerminalOpened() {
        var threads = CodexThreads()
        let isRoot = threads.add(["id": "a", "ephemeral": false, "parentThreadId": NSNull()])
        #expect(isRoot)
        threads.show("a")
        for other in [["id": "title", "ephemeral": true], ["id": "child", "parentThreadId": "a"]] as [[String: Any]] {
            let isRoot = threads.add(other)
            #expect(!isRoot)
        }
        threads.show("child")
        #expect(threads.shown == "a")
        threads.add(["id": "b"])
        threads.show("b")
        #expect(threads.shown == "b")
        threads.close("a")
        #expect(threads.shown == "b")
    }

    @Test func amongSeveralNoneIsGuessed() {
        var threads = CodexThreads()
        for id in ["a", "b"] { threads.add(["id": id]) }
        threads.settle()
        #expect(threads.shown == nil && threads.isUnsure)
        threads.close("a")
        #expect(threads.shown == "b" && !threads.isUnsure)
    }

    // MARK: Its launch

    private func arguments(_ argv: String...) -> [String]? { CodexLaunch.arguments(argv, script: "/p/codex") }

    @Test func codexIsStartedByTheScript() {
        #expect(arguments("codex") == ["/p/codex", "codex"])
        #expect(
            arguments("/o/codex", "-m", "x", "--no-daemon", "--", "--no-daemon") == [
                "/p/codex", "/o/codex", "-m", "x", "--", "--no-daemon",
            ])
        #expect(arguments("codex", "resume", "--last") == ["/p/codex", "codex", "resume", "--last"])
        #expect(arguments("codex", "corrige les frais") == ["/p/codex", "codex", "corrige les frais"])
        #expect(CodexLaunch.original(["/p/codex", "codex", "-m"], script: "/p/codex") == ["codex", "-m"])
        #expect(CodexLaunch.original(["codex"], script: "/p/codex") == ["codex"])
    }

    @Test func whatAnotherServerCannotDoStaysAsItIs() {
        #expect(arguments("claude") == nil)
        #expect(arguments("codex", "exec", "go") == nil)
        #expect(arguments("codex", "--remote", "ws://x") == nil)
        #expect(arguments("codex", "--remote=ws://x") == nil)
        #expect(arguments("codex", "--add-dir", "/tmp") == nil)
        #expect(arguments("codex", "-p", "work") == nil)
        #expect(arguments("codex", "-m", "x", "exec", "go") == nil)
    }

    @Test func aCommandIsReadAsAShellDoes() {
        #expect(ShellWords.split(#"/bin/zsh -lc 'it'\''s "x"'"#) == ["/bin/zsh", "-lc", #"it's "x""#])
        #expect(ShellWords.split(#"sh -c "a \"b\" \n""#) == ["sh", "-c", #"a "b" \n"#])
        #expect(ShellWords.split("a  '' b") == ["a", "", "b"])
    }

    // MARK: Its socket

    @Test func messagesAreWholeWhateverThePiecesTheyComeIn() throws {
        let long = String(repeating: "é", count: 40_000)
        func frame(_ first: UInt8, _ text: String) -> Data {
            let data = Data(text.utf8)
            var frame = Data([first])
            switch data.count {
            case ...125: frame.append(UInt8(data.count))
            case ...0xFFFF: frame.append(contentsOf: [126, UInt8(data.count >> 8), UInt8(data.count & 0xFF)])
            default:
                frame.append(127)
                withUnsafeBytes(of: UInt64(data.count).bigEndian) { frame.append(contentsOf: $0) }
            }
            return frame + data
        }
        let all =
            frame(0x81, "un") + frame(0x01, "de") + frame(0x89, "?") + frame(0x80, "ux") + frame(0x81, long)
            + frame(0x81, String(repeating: "a", count: 300))
        for size in [1, 7, 65_536] {
            var frames = WebSocketFrames()
            var found: [String] = []
            var pings = 0
            for start in stride(from: 0, to: all.count, by: size) {
                frames.add(all[start..<min(start + size, all.count)])
                let messages = frames.next()
                for message in try #require(messages) {
                    if message.kind == .ping {
                        pings += 1
                    } else {
                        found.append(String(decoding: message.data, as: UTF8.self))
                    }
                }
            }
            #expect(found == ["un", "deux", long, String(repeating: "a", count: 300)] && pings == 1)
        }
        var other = WebSocketFrames()
        other.add(Data([0x83, 0]))
        let read = other.next()
        #expect(read == nil)
    }

    @Test(arguments: [0, 125, 126, 65_535, 65_536]) func whatIsSentIsHiddenByItsMask(_ size: Int) {
        let data = Data((0..<size).map { UInt8($0 % 251) })
        let frame = [UInt8](WebSocketFrames.frame(.text, data))
        let header = size < 126 ? 2 : size < 65_536 ? 4 : 10
        #expect(frame[0] == 0x81 && frame[1] & 0x80 != 0 && frame.count == header + 4 + size)
        let mask = frame[header..<(header + 4)].map { $0 }
        #expect(Data(frame[(header + 4)...].enumerated().map { $1 ^ mask[$0 % 4] }) == data)
    }
}
