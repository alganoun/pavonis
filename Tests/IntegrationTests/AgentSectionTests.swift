import Foundation
import HerdrCore
import Testing

@testable import Pavonis

/// Agents and terminals in their two sections, as a real core tells them.
extension AppModelTests {
    /// Says what it is sent: `state working` reports it, `quiet` takes the report back, `end` ends it.
    private var speaker: String {
        #"""
        while read -r word rest; do case "$word" in
        state) printf '\033]7501;state=%s\007' "$rest";; title) printf '\033]0;%s\007' "$rest";; end) exit;;
        esac; done
        """#
    }

    private func say(_ core: TestCore, _ address: String, _ text: String) async throws {
        try await core.hc("send", "--force", address, text)
    }

    @Test func anAgentInAShellChangesSectionAndStaysSelected() async throws {
        try await TestCore.with { core in
            let agent = try await core.run(speaker)
            try await withModel(of: core) { model in
                try await say(core, agent, "state idle")
                try await eventually("an agent") { model.current?.agents == [agent] }
                for count in 1...2 {
                    try await model.start(in: nil)
                    try await eventually("a new terminal") { model.current?.terminals.count == count }
                }
                let terminals = try #require(model.current?.terminals)
                let (shell, other) = (terminals[0], terminals[1])
                #expect(model.items[shell]?.isAgent == false)

                try await show(shell, in: model)
                try await startTyping(in: model)
                let view = view(of: model)
                try type("printf '\\033]7501;state=working\\007'; cat\r", in: view)
                try await eventually("among the agents") { model.current?.agents == [agent, shell] }
                #expect(model.current?.terminals == [other])
                #expect(model.selection == shell && model.host.access == .typing && self.view(of: model) === view)

                // End of input: `cat` ends and the shell is back, which clears the status.
                try type("\u{4}", in: view)
                try await eventually("a terminal again, last") { model.current?.terminals == [other, shell] }
                #expect(model.current?.agents == [agent])
                #expect(model.selection == shell && model.host.access == .typing && self.view(of: model) === view)
            }
        }
    }

    @Test func anAgentStartedInPavonisIsNeverAmongTheTerminals() async throws {
        try await TestCore.with { core in
            try await withModel(of: core) { model in
                try await eventually("online") { isOnline(model) }
                try await model.start(["/bin/sh", "-c", "read line"], in: nil)
                try await eventually("the agent") { model.current?.sessions.count == 1 }
                #expect(model.current?.agents.count == 1)
            }
        }
    }

    @Test func anAgentThatEndsKeepsItsPlace() async throws {
        try await TestCore.with { core in
            let (one, two) = (try await core.run(speaker), try await core.run(speaker))
            try await withModel(of: core) { model in
                for address in [one, two] { try await say(core, address, "state working") }
                try await eventually("two agents") { model.current?.agents.count == 2 }
                let order = model.current?.agents
                try await say(core, one, "end")
                try await eventually("ended") { model.items[one]?.isLive == false }
                #expect(model.current?.agents == order && model.current?.terminals == [])
            }
        }
    }

    @Test func theOrderSurvivesALostConnection() async throws {
        try await TestCore.with { core in
            let (one, two) = (try await core.run(speaker), try await core.run(speaker))
            try await withModel(of: core) { model in
                try await say(core, two, "state idle")
                try await eventually("the second one first") { model.current?.agents == [two] }
                try await say(core, one, "state idle")
                try await eventually("then the first one") { model.current?.agents == [two, one] }

                try await core.hc("server", "restart")
                try await eventually("the change made after it") {
                    try await say(core, one, "title Back")
                    return isOnline(model) && model.items[one]?.title == "Back"
                }
                #expect(model.current?.agents == [two, one])
            }
        }
    }
}
