import Foundation
import Testing

@testable import AgentConversation

@Suite struct HooksTests {
    private let settings = "/tmp/Pavonis/hooks.json"

    private func arguments(_ argv: [String]) -> [String]? { ClaudeHooks.arguments(argv, settings: settings) }

    @Test func claudeCodeGetsTheSettingsBeforeItsOwnArguments() {
        #expect(arguments(["claude"]) == ["claude", "--settings", settings])
        #expect(
            arguments(["/opt/bin/claude-code", "--model", "sonnet", "--", "--settings is a word"])
                == ["/opt/bin/claude-code", "--settings", settings, "--model", "sonnet", "--", "--settings is a word"])
    }

    @Test func theSettingsOfTheUserWin() {
        #expect(arguments(["claude", "--settings", "mine.json"]) == nil)
        #expect(arguments(["claude", "--settings={}", "--", "go"]) == nil)
    }

    @Test func oneThatIsStartedAgainHasTheSettingsOnce() {
        #expect(
            arguments(["claude", "--settings", settings, "--", "go"]) == ["claude", "--settings", settings, "--", "go"])
        // With settings that the user added, ours go.
        #expect(arguments(["claude", "--settings", settings, "--settings", "mine.json"]) == nil)
    }

    @Test func anotherProgramIsLeftAlone() {
        #expect(arguments(["codex"]) == nil)
        #expect(arguments(["/bin/zsh", "-c", "claude"]) == nil)
        #expect(arguments([]) == nil)
    }

    @Test func theSettingsRunTheScriptAtEachEventAndOnlyTheLastOneAndQuestionsAreWaitedFor() throws {
        let object = try JSONSerialization.jsonObject(with: ClaudeHooks.settings) as? [String: Any]
        let hooks = try #require(object?["hooks"] as? [String: [[String: [[String: Any]]]]])
        #expect(Set(hooks.keys) == Set(ClaudeHooks.events) && !hooks.keys.contains("PreCompact"))
        for (event, matchers) in hooks {
            let hook = try #require(matchers.first?["hooks"]?.first)
            #expect(hook["command"] as? String == "/bin/zsh")
            #expect(hook["args"] as? [String] == ["-fc", ClaudeHooks.script])
            #expect(hook["timeout"] as? Int == 5)
            #expect((hook["async"] as? Bool ?? false) == (event != "SessionEnd"), "\(event)")
            // Only a question has a second one, which Claude Code listens to.
            let others = matchers.first?["hooks"]?.dropFirst().compactMap { $0["args"] as? [String] }
            #expect(others == (event == "PermissionRequest" ? [["-fc", ClaudeHooks.holdScript]] : []), "\(event)")
        }
    }

    /// Runs the hook as Claude Code does, and gives what it printed.
    private func hook(_ said: Data, journal: String) async throws -> (status: Int32, printed: Data) {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/zsh")
        process.arguments = ["-fc", ClaudeHooks.script]
        process.environment = [ClaudeHooks.journalVariable: journal]
        let (input, output) = (Pipe(), Pipe())
        process.standardInput = input
        process.standardOutput = output
        process.standardError = output
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        try process.run()
        return await withCheckedContinuation { finished in
            DispatchQueue.global().async {
                try? input.fileHandleForWriting.write(contentsOf: said)
                try? input.fileHandleForWriting.close()
                let printed = output.fileHandleForReading.readDataToEndOfFile()
                exited.wait()
                finished.resume(returning: (process.terminationStatus, printed))
            }
        }
    }

    @Test func hooksThatRunSideBySideWriteOneWholeLineEach() async throws {
        let journal = FileManager.default.temporaryDirectory.appending(path: "hooks-\(UUID().uuidString).jsonl")
        defer { try? FileManager.default.removeItem(at: journal) }
        let texts = (0..<10).map { String(repeating: "é€ \($0) ", count: 200_000 / 8) }
        try await withThrowingTaskGroup { group in
            for (index, text) in texts.enumerated() {
                let said = line("MessageDisplay", 0, ["message_id": "\(index)", "delta": text]).drop { $0 != "{" }
                group.addTask {
                    let run = try await hook(Data(said.utf8), journal: journal.path)
                    #expect(run.status == 0 && run.printed.isEmpty)
                }
            }
            try await group.waitForAll()
        }
        let lines = try String(contentsOf: journal, encoding: .utf8).split(separator: "\n")
        let read = lines.compactMap { JournalEvent(line: $0) }.compactMap { event -> (Int, String)? in
            guard case .text(let message, _, _, let delta) = event.kind, let index = Int(message) else { return nil }
            #expect(abs(event.at.timeIntervalSinceNow) < 60)
            return (index, delta)
        }
        #expect(lines.count == 10 && read.count == 10)
        #expect(read.allSatisfy { texts[$0.0] == $0.1 })
    }

    @Test func aJournalThatCannotBeWrittenBreaksNothing() async throws {
        let missing = "/nowhere-\(UUID().uuidString)/journal.jsonl"
        for journal in [missing, ""] {
            let run = try await hook(Data("{}".utf8), journal: journal)
            #expect(run.status == 0 && run.printed.isEmpty)
        }
    }
}
