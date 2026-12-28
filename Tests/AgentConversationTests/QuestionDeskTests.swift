import Foundation
import Testing

@testable import AgentConversation

/// The hook that waits, run as Claude Code runs it, with a desk in a folder of its own.
@Suite struct QuestionDeskTests {
    private let journal = UUID().uuidString.lowercased()

    /// Short: the path of a socket has 103 bytes at most.
    private func withFolder(_ body: (URL) async throws -> Void) async throws {
        let folder = URL(filePath: "/tmp/pavonis-desk-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try await body(folder)
    }

    /// Runs the hook until its end and gives what it printed.
    private func ask(_ name: String, _ input: [String: Any], in folder: URL, agent: String? = nil) throws
        -> Task<String, any Error>
    {
        var said: [String: Any] = ["session_id": "s", "tool_name": name, "tool_input": input]
        said["agent_id"] = agent
        let data = try JSONSerialization.data(withJSONObject: said)
        let process = Process()
        process.executableURL = URL(filePath: "/bin/zsh")
        process.arguments = ["-fc", ClaudeHooks.holdScript]
        process.environment = [ClaudeHooks.journalVariable: folder.appending(path: "\(journal).jsonl").path]
        let (given, printed) = (Pipe(), Pipe())
        (process.standardInput, process.standardOutput, process.standardError) = (given, printed, printed)
        try process.run()
        return Task {
            await withCheckedContinuation { done in
                DispatchQueue.global().async {
                    try? given.fileHandleForWriting.write(contentsOf: data)
                    try? given.fileHandleForWriting.close()
                    let text = String(decoding: printed.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                    done.resume(returning: text)
                }
            }
        }
    }

    private func decision(_ printed: String) throws -> [String: Any] {
        let object = try JSONSerialization.jsonObject(with: Data(printed.utf8)) as? [String: Any]
        let output = try #require(object?["hookSpecificOutput"] as? [String: Any])
        #expect(output["hookEventName"] as? String == "PermissionRequest")
        return try #require(output["decision"] as? [String: Any])
    }

    private func asked(_ event: QuestionDesk.Event?) throws -> HeldQuestion {
        guard case .asked(let question) = event else { throw CancellationError() }
        return question
    }

    private let question: [String: Any] = [
        "questions": [
            ["question": "Frais ?", "multiSelect": false, "options": [["label": "Oui, tous"], ["label": "Non"]]],
            ["question": "Cas ?", "multiSelect": true, "options": [["label": "Zéro"], ["label": "Trop, grand"]]],
        ]
    ]

    @Test func eachAnswerReachesItsOwnQuestion() async throws {
        try await withFolder { folder in
            let desk = try #require(QuestionDesk(in: folder))
            var events = desk.events.makeAsyncIterator()
            let first = try ask("Bash", ["command": "touch a"], in: folder)
            let one = try asked(await events.next())
            let second = try ask("Bash", ["command": "touch b"], in: folder)
            let two = try asked(await events.next())
            #expect((one.journal, one.session) == (journal, "s") && abs(one.at.timeIntervalSinceNow) < 60)
            #expect([one.details, two.details] == ["touch a", "touch b"])

            #expect(desk.answer(two, .refuse) && !desk.answer(two, .allow))
            let refused = try decision(try await second.value)
            #expect(refused["behavior"] as? String == "deny" && refused["interrupt"] as? Bool == true)
            #expect(await events.next() == .ended(two))
            #expect(desk.answer(one, .allow))
            #expect(try decision(try await first.value)["behavior"] as? String == "allow")
            #expect(await events.next() == .ended(one))
            #expect(!desk.answer(one, .allow))
        }
    }

    @Test func choicesAreGivenBackWithTheWholeQuestionAsTheTerminalDoes() async throws {
        try await withFolder { folder in
            let desk = try #require(QuestionDesk(in: folder))
            var events = desk.events.makeAsyncIterator()
            let hook = try ask("AskUserQuestion", question, in: folder)
            let held = try asked(await events.next())
            guard case .ask(let questions) = held.call.action else { throw CancellationError() }
            #expect(questions.map(\.allowsMany) == [false, true] && held.details == nil)

            // Not before each one has a choice.
            #expect(!desk.answer(held, .choices(["Frais ?": ["Non"]])))
            #expect(desk.answer(held, .choices(["Frais ?": ["Oui, tous"], "Cas ?": ["Zéro", "Trop, grand"]])))
            let given = try #require(try decision(try await hook.value)["updatedInput"] as? [String: Any])
            #expect(
                given["answers"] as? [String: String] == ["Frais ?": "Oui, tous", "Cas ?": "Zéro, \"Trop, grand\""])
            #expect((given["questions"] as? [Any])?.count == 2)
        }
    }

    @Test func whatThePageCannotAnswerIsLeftToTheTerminalAtOnce() async throws {
        try await withFolder { folder in
            let desk = try #require(QuestionDesk(in: folder))
            // The terminal shows nothing of a sub-agent while its hook runs.
            #expect(try await ask("Bash", ["command": "ls"], in: folder, agent: "a1").value.isEmpty)
            #expect(try await ask("ExitPlanMode", ["plan": "1. Lire"], in: folder).value.isEmpty)
            // Nobody would see its end.
            let long = String(repeating: "x", count: 10_001)
            #expect(try await ask("Write", ["file_path": "/a", "content": long], in: folder).value.isEmpty)
            desk.close()
            var events = desk.events.makeAsyncIterator()
            #expect(await events.next() == nil)
        }
    }

    @Test(.timeLimit(.minutes(1))) func aHookEndsWithoutAnAnswerWhenPavonisIsNotThereOrGoes() async throws {
        try await withFolder { folder in
            #expect(try await ask("Bash", ["command": "ls"], in: folder).value.isEmpty)

            let desk = try #require(QuestionDesk(in: folder))
            var events = desk.events.makeAsyncIterator()
            let left = try ask("Bash", ["command": "ls"], in: folder)
            desk.leave(try asked(await events.next()))
            #expect(try await left.value.isEmpty)

            // Another Pavonis on the same journals does not take its place.
            #expect(QuestionDesk(in: folder) == nil)
            let waiting = try ask("Bash", ["command": "ls"], in: folder)
            while case .ended = try #require(await events.next()) {}
            desk.close()
            #expect(try await waiting.value.isEmpty)
            // What it left there is no obstacle.
            #expect(QuestionDesk(in: folder) != nil)
        }
    }

    @Test func allThatAToolWouldDoIsShown() throws {
        func details(_ name: String, _ input: [String: Any]) throws -> String? {
            let said: [String: Any] = ["session_id": "s", "tool_name": name, "tool_input": input]
            let json = String(decoding: try JSONSerialization.data(withJSONObject: said), as: UTF8.self)
            return try #require(HeldQuestion(line: "1.5 \(journal) \(json)")).details
        }
        #expect(
            try details(
                "Edit", ["file_path": "/a/b.ts", "old_string": "un\ndeux", "new_string": "", "replace_all": false])
                == "/a/b.ts\n- un\n- deux\n+ ")
        #expect(try details("Write", ["file_path": "/a", "content": "x"]) == "/a\n+ x")
        #expect(
            try details("Bash", ["command": "ls", "description": "Lister", "dangerouslyDisableSandbox": true])
                == "ls\n{\n  \"dangerouslyDisableSandbox\" : true\n}")
        #expect(try details("mcp__x__send", ["to": "a/b"]) == "{\n  \"to\" : \"a/b\"\n}")
    }
}
