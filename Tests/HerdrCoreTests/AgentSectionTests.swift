import Foundation
import Testing

@testable import HerdrCore

private func terminal(_ address: String, _ argv: [String] = ["/bin/zsh", "-l"]) -> TerminalRecord {
    TerminalRecord(address: address, argv: argv, cwd: "/", state: "live", cols: 80, rows: 24, labels: [:])
}

@Suite struct AgentTests {
    private let working = ProgramStatus(state: "working")

    @Test func aProgramThatSaysNothingIsATerminal() {
        #expect(!terminal("t1").isAgent)
        #expect(!terminal("t1", []).isAgent)
        #expect(!terminal("t1", ["htop"]).isAgent)
    }

    @Test func aProgramThatReportsIsAnAgentUntilItIsRemoved() {
        var agent = terminal("t1", ["claude"])
        agent.reported = true
        agent.status = working
        #expect(agent.isAgent)
        agent.status = nil
        #expect(agent.isAgent, "it quits: the status goes before the end")
        agent.state = "finished"
        #expect(agent.isAgent)
    }

    @Test func aQuestionAskedBesideTheStatusCounts() {
        var shell = terminal("t1")
        shell.records = ["startup/trust": ProgramStatus(state: "blocked")]
        #expect(shell.isAgent)
        shell.records = [:]
        #expect(!shell.isAgent)
    }

    @Test func aMessageIsForAnAgentThatIsThereAndNeverForAShell() {
        func runs(_ name: String) -> Foreground { Foreground(pid: 1, name: name, argv: [name], cwd: "/") }
        var agent = terminal("t1", ["claude"])
        #expect(!agent.takesMessages, "a program that nobody called an agent")
        agent.labels = [TerminalRecord.agentLabel: "yes"]
        #expect(agent.takesMessages)
        // The shell that comes in place of a lost agent keeps its labels.
        agent.foreground = runs("zsh")
        agent.records = ["startup/trust": working]
        #expect(!agent.takesMessages)
        agent.foreground = runs("claude")
        #expect(agent.takesMessages)
        agent.state = "finished"
        #expect(!agent.takesMessages)

        var shell = terminal("t2")
        #expect(!shell.takesMessages)
        shell.status = working
        #expect(shell.takesMessages, "an agent reports from it")
    }

    @Test(arguments: [[], ["/bin/zsh"], ["/bin/zsh", "-il"], ["fish"]])
    func aShellIsAnAgentOnlyWhileOneRunsInIt(argv: [String]) {
        var shell = terminal("t1", argv)
        shell.reported = true
        shell.status = working
        #expect(shell.isAgent)
        shell.status = nil
        #expect(!shell.isAgent)
    }

    @Test func aShellThatRunsACommandIsThatCommand() {
        var wrapper = terminal("t1", ["/bin/sh", "-c", "claude"])
        #expect(!wrapper.isAgent)
        wrapper.reported = true
        #expect(wrapper.isAgent)
    }

    @Test func whatIsStartedAsAnAgentIsOneBeforeItSpeaks() {
        var agent = terminal("t1", ["aider"])
        agent.labels[TerminalRecord.agentLabel] = "yes"
        #expect(agent.isAgent)
        agent.labels[TerminalRecord.agentLabel] = ""
        #expect(!agent.isAgent)
    }
}

@Suite struct StableOrderTests {
    private func sections(_ terminals: [TerminalRecord], after previous: [SpaceList.Section] = []) -> SpaceList.Section
    {
        SpaceList().sections(of: terminals, after: previous).first ?? SpaceList.Section(space: nil)
    }

    @Test func aSessionThatChangesSectionGoesLastAndTheOthersStay() {
        var all = ["t1", "t2", "t3", "t4"].map { terminal($0) }
        for i in [2, 3] { all[i].status = ProgramStatus(state: "idle") }
        let before = sections(all)
        #expect(before.agents == ["t3", "t4"] && before.terminals == ["t1", "t2"])

        all[0].status = ProgramStatus(state: "working")
        let during = sections(all, after: [before])
        #expect(during.agents == ["t3", "t4", "t1"] && during.terminals == ["t2"])

        all[0].status = nil
        let after = sections(all, after: [during])
        #expect(after.agents == ["t3", "t4"] && after.terminals == ["t2", "t1"])
    }

    @Test func aSessionThatComesFromAnotherSpaceGoesLast() {
        var spaces = SpaceList()
        spaces.add(Space(id: "a", name: "A", folder: "/"))
        spaces.add(Space(id: "b", name: "B", folder: "/"))
        var all = ["t1", "t2", "t3"].map { terminal($0) }
        for (i, space) in ["a", "b", "b"].enumerated() { all[i].labels = [SpaceList.label: space] }
        let before = spaces.sections(of: all)
        all[0].labels = [SpaceList.label: "b"]
        #expect(spaces.sections(of: all, after: before).map(\.sessions) == [[], ["t2", "t3", "t1"]])
    }

    /// 30 sessions of every kind, whose titles and statuses change all the time, while some come and go.
    @Test(arguments: 1...20 as ClosedRange<UInt64>)
    func noRowMovesByItself(seed: UInt64) throws {
        var random = Seeded(state: seed)
        var state = SessionState()
        var (seq, last) = (UInt64(0), 0)
        func apply(_ address: String, _ change: CoreEvent.Change) {
            seq += 1
            state.apply(.change(seq: seq, terminal: address, change))
        }
        func create() {
            last += 1
            apply("t\(last)", .created(terminal("t\(last)", last.isMultiple(of: 3) ? ["/bin/zsh"] : ["claude"])))
        }
        for _ in 1...30 { create() }
        var shown = sections(Array(state.terminals.values))
        var changes = 0

        for _ in 0..<500 {
            let address = try #require(state.terminals.keys.sorted().randomElement(using: &random))
            switch Int.random(in: 0..<20, using: &random) {
            case 0: create()
            case 1: apply(address, .removed)
            case 2...9: apply(address, .title("title \(seq)"))
            default:
                let word = ["idle", "working", "blocked", "done", "error", nil].randomElement(using: &random) ?? nil
                let asks = Int.random(in: 0..<4, using: &random) == 0
                let records = asks ? ["question": ProgramStatus(state: "blocked")] : nil
                let status = word.map { ProgramStatus(state: $0) }
                apply(address, .status(status, records: records, reported: true, status_ms: nil))
            }
            let next = sections(state.terminals.values.shuffled(using: &random), after: [shown])
            for (old, new) in [(shown.agents, next.agents), (shown.terminals, next.terminals)] {
                let stayed = old.filter(new.contains)
                #expect(
                    Array(new.prefix(stayed.count)) == stayed, "those that stay keep their order, new ones are last")
            }
            #expect(Set(next.sessions) == Set(state.terminals.keys) && next.sessions.count == state.terminals.count)
            if next != shown { changes += 1 }
            shown = next
        }
        #expect(changes > 20, "sessions did come, go and change section")
    }

    private struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
}
