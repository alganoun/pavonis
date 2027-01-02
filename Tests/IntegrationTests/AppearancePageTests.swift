import AppKit
import HerdrCore
import Testing

@testable import Pavonis

/// The settings of the look, on a real core.
extension AppModelTests {
    @Test func anotherTerminalSizeGivesTheProgramAnotherGrid() async throws {
        try await TestCore.with { core in
            let address = try await core.run("PS1='ready> ' exec /bin/sh")
            try await withModel(of: core) { model in
                let window = ActivityWindow(model)
                try await show(address, in: model)
                window.draw()
                try await startTyping(in: model)
                try await eventually("a program ready to read") { screen(of: model).contains("ready> ") }
                var size = model.host.grid
                try await eventuallyStays("the room that the window gives it", for: .milliseconds(300)) {
                    defer { size = model.host.grid }
                    return model.host.grid == size
                }
                let (before, opened) = (try #require(size), view(of: model))

                model.appearance.terminalFont = TerminalFont(face: .menlo, size: 18)
                try await window.expect("fewer columns") { model.host.grid.map { $0.cols < before.cols } == true }
                let grid = try #require(model.host.grid)
                #expect(grid.rows < before.rows && opened?.font == Typeface.terminal(.menlo, 18))
                try type("stty size\r", in: view(of: model))
                try await eventually("the size that the program sees") {
                    screen(of: model).contains("\(grid.rows) \(grid.cols)")
                }

                model.appearance.terminalFont = TerminalFont()
                try await window.expect("the first size") { model.host.grid == before }
                #expect(opened?.font == Typeface.nsCode(13) && view(of: model) === opened)
            }
        }
    }

    /// An agent that starts two others, as `hc run` does in the terminal of a real one.
    @Test func idleSubagentsAreHiddenUntilTheUserWantsThem() async throws {
        try await TestCore.with { core in
            let hc = try #require(TestCore.hc)
            func report(_ state: String) -> String { #"printf "\\033]7501;state=\#(state):app=claude-code\\007""# }
            func start(_ state: String) -> String {
                "'\(hc)' run --bg -- /bin/sh -c '\(report(state)); read go; \(report("working")); read go' >/dev/null"
            }
            let parent = try await core.run(
                "\(report("idle")); \(start("idle")); \(start("working")); read go")
            try await withModel(of: core) { model in
                try await eventually("the three agents") {
                    model.current?.agents.count == 3 && model.items.values.allSatisfy { $0.status != nil }
                }
                @MainActor func child(_ status: SessionStatus) -> String? {
                    model.items.values.first { $0.parent == parent && $0.status == status }?.address
                }
                let (idle, working) = (try #require(child(.idle)), try #require(child(.working)))
                @MainActor func agents() -> Set<String> { Set(model.current.map(model.listed)?.agents ?? []) }
                @MainActor func active() -> Set<String> { Set(model.activity.groups.flatMap(\.agents).map(\.id)) }
                #expect(agents() == [parent, working], "an idle agent that the user started stays")
                #expect(active() == [parent, working])

                model.show(session: idle)
                #expect(agents() == [parent, working, idle], "the shown one is in the list")
                model.show(session: parent)
                for _ in 0..<2 {
                    _ = model.showSession(1)
                    #expect(model.selection != idle, "the arrows go through the list")
                }

                model.appearance.showsIdleSubagents = true
                #expect(agents() == [parent, working, idle] && active() == agents())
                model.appearance.showsIdleSubagents = false
                #expect(!agents().contains(idle))
                try await core.hc("send", idle, "go")
                try await eventually("it works, so it is back") { agents().contains(idle) }
            }
        }
    }

    @Test func theSettingsOpenAnywhereAndGoBack() async throws {
        try await TestCore.with { core in
            let address = try await core.run("read go")
            try await withModel(of: core) { model in
                let window = ActivityWindow(model)
                try await show(address, in: model)
                model.page = .tickets
                model.openSettings(.appearance)
                try await window.expect("the keys of the page") { window.keys != nil }
                model.openCloudSettings()
                #expect(model.page == .cloudSettings)
                window.draw()
                model.openSettings(.appearance)
                window.draw()
                try window.escape()
                #expect(model.page == .tickets, "not the settings that were open before")

                model.openSettings(.appearance)
                model.show(session: address)
                #expect(model.page == .agents, "the sidebar stays in use")

                model.openSettings(.appearance)
                window.window.setContentSize(CGSize(width: 760, height: 440))
                // The two buttons of the sidebar, the title, the space, the cloud agents, the cross and the full screen.
                try await window.expectTitleBar("the smallest window", items: 7)
            }
        }
    }

    @Test func theSidebarTakesTheChosenWidth() async throws {
        try await TestCore.with { core in
            let address = try await core.run("read go")
            try await withModel(of: core) { model in
                let window = ActivityWindow(model)
                // The sidebar is found by the window of the terminal.
                try await show(address, in: model)
                @MainActor func width() -> CGFloat? { window.split?.arrangedSubviews.first?.frame.width }
                for chosen in [300, 200, 380, 264] as [CGFloat] {
                    window.sidebar.setWidth(chosen)
                    try await window.expect("\(chosen) wide") {
                        width() == chosen && window.sidebar.width == chosen
                    }
                }
                window.sidebar.columns = .detailOnly
                try await window.expect("hidden") {
                    window.split?.isSubviewCollapsed(window.split!.arrangedSubviews[0]) == true
                }
                window.sidebar.setWidth(340)
                try await window.expect("back, at the chosen width") {
                    width() == 340 && window.sidebar.width == 340 && window.sidebar.columns != .detailOnly
                }
            }
        }
    }
}
