import Foundation
import Testing

@testable import AgentConversation

@Suite struct OpenCodeTests {
    /// Lines that the plugin wrote with OpenCode 2.6.6 and a made-up model, without what is not read.
    private func transcript(_ lines: [String]) -> OpenCodeTranscript {
        var transcript = OpenCodeTranscript()
        for line in lines { if let line = OpenCodeLine(line: line) { transcript.apply(line) } }
        return transcript
    }

    private let start = [
        #"{"shown":null,"version":"2.6.6"}"#, #"{"shown":"s","version":"2.6.6"}"#,
        #"{"session":"s","again":true,"folder":"/w"}"#,
        #"{"session":"s","message":{"id":"m1","type":"user","text":"Vas-y","time":{"created":1000},"images":1}}"#,
    ]
    private let answer = #"{"session":"s","message":{"id":"m2","type":"assistant","time":{"created":2000},"images":0}}"#

    private func text(_ text: String, _ message: String = "m2", _ index: Int = 0) -> String {
        #"{"session":"s","of":"\#(message)","index":\#(index),"part":{"type":"text","text":"\#(text)"}}"#
    }

    private func tool(_ name: String, _ index: Int, _ state: String) -> String {
        #"{"session":"s","of":"m2","index":\#(index),"part":{"type":"tool","id":"t\#(index)","name":"\#(name)","time":{"created":2100},"state":\#(state)}}"#
    }

    private func now(_ status: String, permissions: String = "", forms: String = "") -> String {
        #"{"session":"s","status":"\#(status)","permissions":[\#(permissions)],"forms":[\#(forms)]}"#
    }

    @Test func aTurnIsReadAsItComes() {
        let found = transcript(
            start + [
                answer, text("Je "), #"{"session":"s","of":"m2","index":0,"more":"lis."}"#, now("running"),
                tool("read", 1, #"{"status":"running","input":{"filePath":"a.ts"}}"#),
                // Written while the agent works: its parts stay together.
                #"{"session":"s","message":{"id":"m3","type":"user","text":"Et les frais","time":{"created":3000}}}"#,
                tool(
                    "read", 1, #"{"status":"completed","input":{"path":"a.ts"},"content":[{"type":"text","text":"x"}]}"#
                ),
                tool(
                    "edit", 2,
                    #"{"status":"completed","input":{"path":"a.ts"},"metadata":{"files":[{"patch":"-a\n+b","additions":1,"deletions":1}]}}"#
                ),
                tool(
                    "shell", 3,
                    #"{"status":"completed","input":{"command":"x"},"metadata":{"exit":1},"content":[{"type":"text","text":"raté"}]}"#
                ),
                tool("shell", 4, #"{"status":"error","input":{},"error":{"type":"aborted","message":"Refusé"}}"#),
            ]
        ).state
        #expect(
            shape(found.conversation) == [
                "prompt Vas-y", "text Je lis.", "read done", "edit done", "shell failed", "shell denied",
                "prompt Et les frais",
            ])
        #expect(found.conversation?.isWorking == true && found.problem == nil && found.isRead)
        guard case .tool(let edit) = found.conversation?.items[3].content, case .done(let result) = edit.state else {
            Issue.record("no edit")
            return
        }
        #expect(edit.call.action == .edit("/w/a.ts") && result.added == 1 && result.removed == 1)
    }

    @Test func theEndOfATurnSaysHowItEnded() {
        func end(_ outcome: String) -> Conversation.Content? {
            transcript(
                start + [
                    now("idle"),
                    #"{"session":"s","message":{"id":"i","type":"idle","time":{"created":1},\#(outcome)}}"#,
                ]
            ).state.conversation?.items.last?.content
        }
        #expect(end(#""outcome":"interrupted""#) == .notice(.interrupted))
        #expect(end(#""outcome":"failed","error":{"message":"Quota"}"#) == .notice(.failed("Quota")))
        #expect(end(#""outcome":"succeeded""#) == .prompt("Vas-y", images: 1))
    }

    @Test func thePageFollowsTheSessionOnScreen() {
        var found = transcript(start + [answer, text("Un.")])
        for line in [
            #"{"shown":"other"}"#, text("Trop tard.", "m2", 1), #"{"session":"other","again":true}"#,
            #"{"session":"other","message":{"id":"o","type":"user","text":"Ailleurs","time":{"created":1}}}"#,
        ] { if let line = OpenCodeLine(line: line) { found.apply(line) } }
        #expect(found.state.conversation?.id == "other" && shape(found.state.conversation) == ["prompt Ailleurs"])
        if let home = OpenCodeLine(line: #"{"shown":null}"#) { found.apply(home) }
        #expect(found.state.conversation == nil)
    }

    @Test func aPermissionShowsAllThatItsToolWouldDo() throws {
        let asked = #"{"id":"p","action":"shell","resources":["rm x"],"source":{"type":"tool","id":"t0"}}"#
        let shell = tool("shell", 0, #"{"status":"running","input":{"command":"ls; rm x","description":"Range"}}"#)
        let found = transcript(start + [answer, shell, now("running", permissions: asked)])
        let question = try #require(found.state.question)
        #expect(
            question.details == "ls; rm x" && question.call.action == .run(command: "ls; rm x", description: "Range"))
        #expect(
            found.command(question, .allow) as? [String: String] == [
                "session": "s", "permission": "p", "answer": "once",
            ])
        #expect(found.command(question, .refuse)?["answer"] as? String == "reject")
        #expect(found.command(question, .choices([:])) == nil)

        // Without its tool, nothing says what it would do.
        #expect(transcript(start + [now("running", permissions: asked)]).state.question == nil)
        // Once it is over, it cannot be answered.
        #expect(transcript(start + [answer, shell, now("running")]).command(question, .allow) == nil)
    }

    @Test func anEditIsShownAsItsChange() {
        let edit = tool(
            "edit", 0, #"{"status":"running","input":{"path":"a","filePath":"a","oldString":"x","newString":"y"}}"#)
        let asked = #"{"id":"p","source":{"id":"t0"}}"#
        #expect(
            transcript(start + [answer, edit, now("running", permissions: asked)]).state.question?.details
                == "a\n- x\n+ y")
    }

    @Test func theChoicesGoToTheirField() throws {
        func form(_ type: String, _ more: String = "") -> String {
            #"{"id":"f","fields":[{"key":"q0","type":"\#(type)","title":"Frais","description":"Garder ?","options":[{"value":"Oui","label":"Oui"},{"value":"Non","label":"Non"}]\#(more)}]}"#
        }
        let one = transcript(start + [now("running", forms: form("string"))])
        let question = try #require(one.state.question)
        #expect(question.call.action == .ask([.init("Garder ?", options: [.init("Oui"), .init("Non")])]))
        let command = one.command(question, .choices(["Garder ?": ["Non"]]))
        #expect(command?["form"] as? String == "f" && command?["answer"] as? [String: String] == ["q0": "Non"])
        #expect(one.command(question, .choices([:])) == nil)

        let many = transcript(start + [now("running", forms: form("multiselect"))])
        let both = many.command(try #require(many.state.question), .choices(["Garder ?": ["Oui", "Non"]]))
        #expect(both?["answer"] as? [String: [String]] == ["q0": ["Oui", "Non"]])

        for other in [form("number"), form("string", #","when":[]"#)] {
            #expect(transcript(start + [now("running", forms: other)]).state.question == nil)
        }
    }

    @Test(arguments: [
        #"{"failed":"x is not a function","version":"3.0.0"}"#,
        #"{"session":"s","message":{"uid":"m","kind":"user"}}"#,
        #"{"session":"s","of":"m2","index":0,"part":{"type":"tool","name":"x"}}"#,
        #"{"session":"s","status":"running","permissions":[{}],"forms":[]}"#,
    ])
    func anOpenCodeThatChangedIsSaid(_ line: String) {
        let version = line.contains("3.0.0") ? "3.0.0" : "2.6.6"
        #expect(transcript(start + [line]).state.problem == .changed(version: version))
        #expect(transcript(start + [line, #"{"session":"s","again":true}"#]).state.problem == nil)
    }

    @Test func whatOpenCodeDidIsKnown() {
        let found = transcript([#"{"did":"a"}"#, #"{"did":"b","error":"Non"}"#])
        #expect(found.done == ["a": .taken, "b": .refused("Non")])
    }

    // MARK: Its launch

    @Test func thePluginIsForItsTerminalOnly() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "opencode-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appending(path: ".config/opencode")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func settings(_ argv: String..., more: [String: String] = [:]) -> String? {
            OpenCodeLaunch.settings(argv, ["HOME": home.path].merging(more) { $1 }, plugin: "/p a/opencode")
        }
        let ours = #"{"plugins":["/p a/opencode"]}"#
        #expect(settings("opencode") == ours && settings("/o/opencode", "--prompt=run", "web") == ours)
        #expect(settings("claude") == nil && settings("opencode", "run", "go") == nil)
        #expect(settings("opencode", more: [OpenCodeLaunch.settingsVariable: "{}"]) == nil)

        func write(_ text: String) throws {
            try text.write(to: folder.appending(path: "cli.json"), atomically: true, encoding: .utf8)
        }
        try write("{ // mine\n \"theme\": \"x\", }")
        #expect(settings("opencode") == ours)
        try write(#"{"plugins":["./status"]}"#)
        #expect(settings("opencode") == nil)
        #expect(settings("opencode", more: ["XDG_CONFIG_HOME": "/nowhere"]) == ours)
        try write("not json")
        #expect(settings("opencode") == nil)
    }
}
