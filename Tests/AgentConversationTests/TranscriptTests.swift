import Foundation
import Testing

@testable import AgentConversation

@Suite struct TranscriptTests {
    // MARK: The place and the batches of a text

    @Test func aTextGoesBeforeTheToolsThatItAnnounces() {
        // Written after the start of its tools, the second one over already.
        let found = transcript([
            start(0), prompt(1), tool("PreToolUse", 2, "t1"), tool("PreToolUse", 2.001, "t2"),
            tool("PostToolUse", 2.002, "t2"), message(2.01, "m", "Je lis."),
        ]).current
        #expect(shape(found) == ["prompt Vas-y", "text Je lis.", "Read running", "Read done"])
    }

    @Test func aTextStaysAfterAToolThatWasOverOrLongStarted() {
        let over = transcript([
            start(0), tool("PreToolUse", 1, "t1"), tool("PostToolUse", 1.1, "t1"), message(1.5, "m", "Lu."),
        ]).current
        #expect(shape(over) == ["Read done", "text Lu."])
        let old = transcript([start(0), tool("PreToolUse", 1, "t1"), message(2.5, "m", "J’attends.")]).current
        #expect(shape(old) == ["Read running", "text J’attends."])
    }

    @Test func batchesAreJoinedByTheirPlaceAndOneThatNeverCameShows() {
        var found = transcript([
            start(0), prompt(1), message(3, "m", "deux\n", index: 1, final: false),
            message(3.1, "m", "un\n", index: 0, final: false),
        ])
        #expect(shape(found.current) == ["prompt Vas-y", "text un\ndeux\n"])
        found.apply(JournalEvent(at: Date(), session: "a", kind: .stopped))
        #expect(gaps(found.current) == [false])

        let holed = [start(0), prompt(1), message(2, "m", "un\n", final: false)]
        let third = message(3, "m", "trois\n", index: 2, final: false)
        #expect(gaps(transcript(holed + [third]).current) == [false], "it may still come")
        #expect(gaps(transcript(holed + [third, line("Stop", 4)]).current) == [true])
        #expect(gaps(transcript(holed + [message(3, "m", "", index: 2)]).current) == [true])
    }

    private func gaps(_ conversation: Conversation?) -> [Bool] {
        (conversation?.items ?? []).compactMap { if case .text(let text) = $0.content { text.hasGap } else { nil } }
    }

    @Test func aMessageQueuedWhileTheAgentWorksDoesNotCutTheOneBeingWritten() {
        let found = transcript([
            start(0), prompt(1, "long"), message(2, "m", "un\n", final: false), prompt(2.1, "bonjour"),
            message(2.2, "m", "deux\n", index: 1),
        ]).current
        #expect(shape(found) == ["prompt long", "text un\ndeux\n", "prompt bonjour"])
    }

    // MARK: Tools

    @Test func aToolThatEndsBeforeItStartsIsOneToolThatIsOver() {
        let found = transcript([start(0), tool("PostToolUse", 2, "t"), tool("PreToolUse", 1.9, "t")]).current
        #expect(shape(found) == ["Read done"])
        let asked = transcript([
            start(0), tool("PostToolUse", 2, "t", "AskUserQuestion", [:]),
            tool("PreToolUse", 1.9, "t", "AskUserQuestion", [:]),
        ]).current
        #expect(asked?.request == nil)
    }

    @Test func aToolThatFailsOrIsRefusedSaysWhy() {
        let found = transcript([
            start(0), tool("PreToolUse", 1, "f"),
            tool("PostToolUseFailure", 2, "f", said: ["error": "File does not exist"]),
            tool("PreToolUse", 3, "d"), tool("PermissionDenied", 4, "d", said: ["reason": "Destructive"]),
        ]).current
        #expect(tools(found).map(\.state) == [.failed("File does not exist"), .denied("Destructive")])
    }

    // MARK: Requests

    private let question: [String: Any] = [
        "questions": [["question": "Lequel ?", "options": [["label": "Le premier", "description": "Le plus vieux"]]]]
    ]

    @Test func aQuestionIsARequestUntilItsToolEnds() {
        let asked = [start(0), prompt(1), tool("PreToolUse", 2, "q", "AskUserQuestion", question)]
        let request = transcript(asked).current?.request
        #expect(
            request?.call.action
                == .ask([.init("Lequel ?", options: [.init("Le premier", description: "Le plus vieux")])]))
        var answered = question
        answered["answers"] = ["Lequel ?": "Le premier"]
        let after =
            asked + [
                tool("PermissionRequest", 2.01, nil, "AskUserQuestion", question),
                tool("PostToolUse", 5, "q", "AskUserQuestion", answered),
            ]
        #expect(transcript(after).current?.request == nil)
    }

    @Test func aPermissionIsARequestUntilItsToolOrTheTurnEnds() {
        let input = ["command": "touch published"]
        let asked = [
            start(0), prompt(1), tool("PermissionRequest", 2, nil, "Bash", input),
            tool("PreToolUse", 2.01, "b", "Bash", input),
        ]
        #expect(transcript(asked).current?.request?.call.action == .run(command: "touch published", description: nil))
        // Another tool that ends says nothing of it.
        #expect(transcript(asked + [tool("PostToolUse", 3, "r")]).current?.request != nil)
        for end in [
            tool("PostToolUse", 3, "b", "Bash", input), tool("PostToolUseFailure", 3, "b", "Bash", input),
            prompt(3), line("Stop", 3), line("StopFailure", 3), line("Interrupt", 3), line("SessionEnd", 3),
        ] {
            #expect(transcript(asked + [end]).current?.request == nil, "\(end)")
        }
        // Allowed at once, its end can be written before what asked for it.
        let swapped = [
            start(0), tool("PreToolUse", 2, "b", "Bash", input), tool("PostToolUse", 2.05, "b", "Bash", input),
            tool("PermissionRequest", 2.01, nil, "Bash", input),
        ]
        #expect(transcript(swapped).current?.request == nil)
    }

    // MARK: Turns

    @Test func theEndOfATurnStopsWhatRanAndSaysWhatBrokeIt() {
        let running = [start(0), prompt(1), tool("PreToolUse", 2, "t")]
        #expect(transcript(running).current?.isWorking == true)
        for (end, notice) in [
            (line("Stop", 3), [String]()), (line("SessionEnd", 3), []), (line("Interrupt", 3), ["interrupted"]),
            (
                line("StopFailure", 3, ["error": "unknown", "last_assistant_message": "API Error: 400"]),
                ["failed API Error: 400"]
            ),
        ] {
            let found = transcript(running + [end]).current
            #expect(shape(found) == ["prompt Vas-y", "Read stopped"] + notice)
            #expect(found?.isWorking == false)
        }
    }

    // MARK: Sub-agents

    private let delegated: [String: Any] = ["description": "Chercher", "subagent_type": "Explore"]

    private func inside(_ event: String, _ at: Double, _ id: String?, _ name: String = "Read") -> String {
        tool(event, at, id, name, ["command": "ls"], said: ["agent_id": "sub", "agent_type": "Explore"])
    }

    @Test func theToolsOfASubAgentAreOnlyCountedAndCanAsk() {
        let working = [
            start(0), prompt(1), tool("PreToolUse", 2, "a", "Agent", delegated),
            inside("PreToolUse", 3, "s1"), inside("PostToolUse", 3.1, "s1"), inside("PreToolUse", 4, "s2", "Bash"),
            inside("PermissionRequest", 4.1, nil, "Bash"),
        ]
        let asking = transcript(working).current
        #expect(shape(asking) == ["prompt Vas-y", "Agent running"])
        #expect(asking?.request?.agentType == "Explore")
        let found = transcript(
            working + [
                inside("PostToolUse", 5, "s2", "Bash"),
                tool("PostToolUse", 6, "a", "Agent", delegated, said: ["tool_response": ["agentId": "sub"]]),
            ]
        ).current
        #expect(found?.request == nil)
        #expect(tools(found).map(\.steps) == [2])
        #expect(shape(found) == ["prompt Vas-y", "Agent done"])
    }

    @Test func aDelegatedToolThatGoesOnRunsUntilItsSubAgentStops() {
        let launched = [
            start(0), prompt(1), tool("PreToolUse", 2, "a", "Agent", delegated),
            tool(
                "PostToolUse", 2.1, "a", "Agent", delegated,
                said: ["tool_response": ["isAsync": true, "agentId": "sub"]]),
            line("Stop", 3), inside("PreToolUse", 4, "s1"),
        ]
        let found = transcript(launched)
        #expect(shape(found.current) == ["prompt Vas-y", "Agent running"])
        #expect(tools(found.current).map(\.steps) == [1] && found.current?.isWorking == false)
        let answer = transcript(launched + [message(2.5, "m", "Il cherche.")]).current
        #expect(shape(answer) == ["prompt Vas-y", "Agent running", "text Il cherche."], "its call is over")
        let stop = line("SubagentStop", 5, ["agent_id": "sub", "agent_type": "Explore"])
        #expect(shape(transcript(launched + [stop]).current) == ["prompt Vas-y", "Agent done"])
        // Written the other way round.
        var swapped = launched
        swapped.insert(stop, at: 3)
        #expect(shape(transcript(swapped).current) == ["prompt Vas-y", "Agent done"])
    }

    // MARK: Sessions

    private let old = [start(0), prompt(1, "avant"), message(2, "m", "Oui."), line("SessionEnd", 3)]

    @Test func clearAndStartupBeginAKnownConversation() {
        let found = transcript(old + [start(4, "clear", session: "b"), prompt(5, "après", session: "b")]).current
        #expect(shape(found) == ["prompt après"] && found?.beganBefore == false)
        // What was written before its start is in it.
        let early = transcript([prompt(1, session: "b"), start(0.9, session: "b")]).current
        #expect(shape(early) == ["prompt Vas-y"] && early?.beganBefore == false)
    }

    @Test func aResumedConversationGoesOnWhenThisJournalHasIt() {
        let cleared = old + [start(4, "clear", session: "b"), line("SessionEnd", 5, session: "b")]
        let again = transcript(cleared + [start(6, "resume")]).current
        #expect(shape(again) == ["prompt avant", "text Oui.", "resumed"] && again?.beganBefore == false)
        let unknown = transcript(cleared + [start(6, "resume", session: "c")]).current
        #expect(shape(unknown) == [] && unknown?.beganBefore == true)
    }

    @Test func aBranchGoesOnFromTheConversationThatItLeft() {
        let branch = transcript(old + [start(4, "fork", session: "b"), prompt(5, "ici", session: "b")]).current
        #expect(shape(branch) == ["prompt avant", "text Oui.", "prompt ici"] && branch?.beganBefore == false)
        let unknown = transcript([start(4, "fork", session: "b")]).current
        #expect(unknown?.beganBefore == true)
    }

    @Test func aCopyThatWorksInTheBackgroundIsNeverShown() {
        let found = transcript([
            start(0), prompt(1), start(2, "fork", session: "b"), prompt(3, "au fond", session: "b"),
            message(4, "n", "Fait.", session: "b"), message(5, "m", "Ici."),
        ]).current
        #expect(found?.id == "a" && shape(found) == ["prompt Vas-y", "text Ici."])
        // Its events written before its start.
        let early = transcript([
            start(0), prompt(1), prompt(2, "au fond", session: "b"), start(2, "fork", session: "b"),
        ])
        #expect(early.current?.id == "a")
    }

    @Test func aJournalThatStartsOnTheWaySaysSo() {
        let found = transcript([message(1, "m", "Suite."), line("Stop", 2)]).current
        #expect(shape(found) == ["text Suite."] && found?.beganBefore == true)
    }

    @Test func compactingIsSaid() {
        let found = transcript([start(0), prompt(1), start(2, "compact")]).current
        #expect(shape(found) == ["prompt Vas-y", "compacted"] && found?.beganBefore == false)
    }
}
