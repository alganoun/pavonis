import AppKit
import HerdrCore
import SwiftUI
import Testing

@testable import Pavonis

/// The quota at the bottom of the sidebar, said by scripts that play the agents: no real one is ever started.
extension AppModelTests {
    /// A home folder whose PATH holds only these scripts.
    private struct QuotaAgents {
        let home = "/private" + NSTemporaryDirectory() + "pavonis-quota-\(UUID().uuidString.prefix(8))"
        var shell: LoginShell { LoginShell(path: "/bin/sh", from: ["HOME": home]) }

        /// It keeps how it was asked, then answers as `claude -p /usage` does.
        private static let claude = """
            #!/bin/sh
            printf '%s\\n' "$@" > "$HOME/claude.arguments"
            { echo "$DISABLE_AUTOUPDATER"; pwd; } > "$HOME/claude.place"
            cat "$HOME/claude.answer"
            """

        /// As `codex app-server`: it answers only if its input is still open once it has read the three messages, and
        /// ends when it closes.
        private static let codex = """
            #!/bin/sh
            printf '%s\\n' "$@" > "$HOME/codex.arguments"
            read -r one; read -r two; read -r three
            printf '%s\\n' "$one" "$two" "$three" > "$HOME/codex.asked"
            /usr/bin/perl -e 'vec($in, 0, 1) = 1; exit(select($in, undef, undef, 0.3) ? 1 : 0)' || exit 1
            echo '{"id":1,"result":{}}'
            echo '{"method":"account/updated","params":{}}'
            cat "$HOME/codex.answer"
            cat > /dev/null
            echo closed > "$HOME/codex.closed"
            """

        func make() throws {
            let files = FileManager.default
            try files.createDirectory(atPath: home + "/bin", withIntermediateDirectories: true)
            try write("export PATH=\"$HOME/bin:/usr/bin:/bin\"\n", to: ".profile")
            for (name, script) in [("claude", Self.claude), ("codex", Self.codex)] {
                try write(script, to: "bin/\(name)")
                try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: home + "/bin/\(name)")
            }
            try write(
                "{\"type\":\"assistant\",\"usage_report\":{\"rate_limits\":{\"limits\":["
                    + "{\"kind\":\"session\",\"percent\":34},{\"kind\":\"weekly_all\",\"percent\":12}]}}}\n",
                to: "claude.answer")
            try write(
                "{\"id\":2,\"result\":{\"rateLimits\":{\"primary\":{\"usedPercent\":91,\"windowDurationMins\":300}}}}\n",
                to: "codex.answer")
        }

        func write(_ text: String, to file: String) throws {
            try text.write(toFile: "\(home)/\(file)", atomically: true, encoding: .utf8)
        }

        func read(_ file: String) throws -> String { try String(contentsOfFile: "\(home)/\(file)", encoding: .utf8) }
        func exists(_ file: String) -> Bool { FileManager.default.fileExists(atPath: "\(home)/\(file)") }
    }

    /// The height of the list of the sessions: what is at the bottom of the sidebar takes it from there.
    private func listHeight(in view: NSView) -> CGFloat? {
        (view as? NSTableView)?.enclosingScrollView?.frame.height
            ?? view.subviews.lazy.compactMap { listHeight(in: $0) }.first
    }

    @Test func theSidebarShowsTheQuotaOfTheProgramsThatHaveALiveAgent() async throws {
        let agents = QuotaAgents()
        defer { try? FileManager.default.removeItem(atPath: agents.home) }
        try agents.make()
        // Else a real agent of this Mac could be started.
        let path = await agents.shell.variables()["PATH"]
        try #require(path == "\(agents.home)/bin:/usr/bin:/bin")
        try await TestCore.with { core in
            try await withModel(of: core, shell: agents.shell) { model in
                try await eventually("online") { isOnline(model) }
                // A shell is no agent: nothing is followed nor started.
                try await model.start(in: nil)
                try await eventually("a terminal") { model.current?.terminals.count == 1 }
                #expect(model.quotaAgents.isEmpty)
                await model.followQuotas()
                #expect(!agents.exists("claude.arguments") && !agents.exists("codex.arguments"))

                func start(_ app: String) async throws -> String {
                    try await core.run("printf '\\033]7501;state=working:app=\(app)\\007'; read line")
                }
                let claude = try await start("claude-code")
                try await eventually("a claude agent") { model.quotaAgents == [.claudeCode] }
                let codex = try await start("codex")
                try await eventually("both") { model.quotaAgents == [.claudeCode, .codex] }

                let hosting = NSHostingView(
                    rootView: MainView(model: model, dialogs: Dialogs(), sidebar: SidebarState(model: model)))
                let window = HiddenWindow(showing: hosting, isDeferred: false)
                @MainActor func drawnHeight() -> CGFloat {
                    window.layoutIfNeeded()
                    window.displayIfNeeded()
                    return listHeight(in: hosting) ?? 0
                }
                /// The height of the list once it stays the same: the title bar takes its room after the first draw.
                /// Few draws, as the other tests wait for the main actor meanwhile.
                @MainActor func heightAtRest() async throws -> CGFloat {
                    var (height, same) = (CGFloat(0), 0)
                    try await eventually("the list at rest") {
                        let new = drawnHeight()
                        same = new == height ? same + 1 : 0
                        height = new
                        return new > 0 && same > 5
                    }
                    return height
                }
                @MainActor func resize(to height: CGFloat) {
                    window.setContentSize(CGSize(width: 1180, height: height))
                }
                // The room of the list without any quota, in a tall window and in a short one.
                resize(to: 900)
                let tall = try await heightAtRest()
                resize(to: 440)
                let short = try await heightAtRest()
                resize(to: 900)

                let following = Task { await model.followQuotas() }
                defer { following.cancel() }
                try await eventually("both read") { model.quotas.readings.count == 2 }
                try await eventually("the input of codex closed") { agents.exists("codex.closed") }
                #expect(model.quotas.readings[.claudeCode]?.windows.map(\.usedPercent) == [34, 12])
                #expect(model.quotas.readings[.codex]?.windows.map(\.usedPercent) == [91])
                // Each program has its block, taller than one line.
                try await eventually("two blocks") { tall - drawnHeight() > 2 * Theme.Quota.short }

                #expect(
                    try agents.read("claude.arguments").split(separator: "\n", omittingEmptySubsequences: false)
                        .dropLast() == [
                            "-p", "/usage", "--safe-mode", "--tools", "", "--strict-mcp-config",
                            "--no-session-persistence", "--output-format", "stream-json", "--verbose",
                        ])
                let place = try agents.read("claude.place").split(separator: "\n")
                #expect(place.first == "1" && place.last?.hasSuffix("/pavonis-quota") == true)
                #expect(try agents.read("codex.arguments") == "app-server\n")
                let asked = try agents.read("codex.asked")
                #expect(asked.contains("\"initialize\"") && asked.contains("account/rateLimits/read"))

                // In a short window, one line for each.
                resize(to: 440)
                try await eventually("two lines") { short - drawnHeight() == 2 * Theme.Quota.short }

                // Its agent ended, the program goes from the page.
                try await core.hc("kill", codex)
                try await core.hc("kill", claude)
                try await eventually("no live agent") { model.quotaAgents.isEmpty }
                try await eventually("the room given back") { drawnHeight() == short }
            }
        }
    }
}
