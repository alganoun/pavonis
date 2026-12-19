import AppKit
import HerdrCore
import SwiftTerm
import Testing

@testable import Pavonis

/// The app without its window, on a real core: what the sidebar lists and what the terminal shows.
@MainActor
@Suite(.enabled(if: TestCore.hc != nil, "needs the hc command")) struct AppModelTests {
    /// Runs the app's model for one test. SwiftTerm without Metal, as a pipeline may have no graphics card.
    private func withModel(of core: TestCore, _ body: (AppModel) async throws -> Void) async throws {
        let model = AppModel(endpoint: core.endpoint, engine: .swiftTerm)
        model.host.container.setFrameSize(CGSize(width: 1200, height: 800))
        let running = Task { await model.run() }
        let result: Result<Void, any Error>
        do { result = .success(try await body(model)) } catch { result = .failure(error) }
        running.cancel()
        await running.value
        try result.get()
    }

    private func isOnline(_ model: AppModel) -> Bool { if case .online = model.link { true } else { false } }
    private func isOffline(_ model: AppModel) -> Bool { if case .offline = model.link { true } else { false } }

    private func view(of model: AppModel) -> TerminalView? { model.host.container.subviews.first as? TerminalView }

    private func screen(of model: AppModel) -> String {
        String(decoding: view(of: model)?.getBufferAsData() ?? Data(), as: UTF8.self)
    }

    @Test func listsSpacesAndFollowsTheirChanges() async throws {
        try await TestCore.with { core in
            let one = try core.run("printf '\\033]0;Build\\007'; sleep 60")
            let two = try core.run("sleep 60")
            try await core.writeSpaces([("Work", [one])])
            try await withModel(of: core) { model in
                try await eventually("both sections") { model.sections.count == 2 }
                #expect(model.sections.map(\.name) == ["Work", "Hors espace"])
                #expect(model.sections.map(\.sessions) == [[one], [two]])
                try await eventually("title") { model.items[one]?.title == "Build" }

                try await core.writeSpaces([("Work", [one]), ("Other", [two])], version: 1)
                try await eventually("the new space") { model.sections.map(\.name) == ["Work", "Other"] }

                let three = try core.run("sleep 60")
                try await eventually("the new session") { model.sections.last?.sessions == [three] }
                #expect(model.sections.last?.name == "Hors espace")
            }
        }
    }

    @Test func showsTheSelectedSessionThenItsEnd() async throws {
        try await TestCore.with { core in
            let address = try core.run("printf 'déjà vu'; read line; printf \"got $line\"; read line")
            try await withModel(of: core) { model in
                try await eventually("the session") { model.items[address] != nil }
                model.selection = address
                try await eventually("first screen") { screen(of: model).contains("déjà vu") }
                try await eventually("live") { model.host.phase == .live }
                #expect(model.host.grid != nil)

                try core.hc("send", address, "hello")
                try await eventually("live output") { screen(of: model).contains("got hello") }
                try core.hc("send", address, "bye")
                try await eventually("end") { model.host.phase == .ended && model.items[address]?.isLive != true }
            }
        }
    }

    /// The next session is asked for before the one before has answered.
    @Test func fastSwitchesEndOnTheRightSession() async throws {
        try await TestCore.with { core in
            let loop = "while :; do printf 'NAME '; sleep 0.01; done"
            let one = try core.run(loop.replacingOccurrences(of: "NAME", with: "one"))
            let two = try core.run(loop.replacingOccurrences(of: "NAME", with: "two"))
            try await withModel(of: core) { model in
                try await eventually("both sessions") { model.items.count == 2 }
                for turn in 0..<100 {
                    model.selection = turn.isMultiple(of: 2) ? one : two
                    // Some switches come at once, others while the screen before is being painted.
                    if !turn.isMultiple(of: 3) { try await Task.sleep(for: .milliseconds(turn % 7)) }
                    #expect(!screen(of: model).contains(turn.isMultiple(of: 2) ? "two" : "one"))
                }
                try await eventually("the last session") { screen(of: model).contains("two") }
                #expect(!screen(of: model).contains("one"))
            }
        }
    }

    @Test func aSmallerWindowShowsTheWholeScreenAgain() async throws {
        try await TestCore.with { core in
            let address = try core.run("printf 'still here'; sleep 60")
            try await withModel(of: core) { model in
                try await eventually("the session") { model.items[address] != nil }
                model.selection = address
                try await eventually("first screen") { screen(of: model).contains("still here") }
                let before = try #require(view(of: model))
                let grid = try #require(model.host.grid)

                let container = model.host.container
                // Large enough for the 120 rows Core gives a program nobody has opened yet, at the smallest font.
                #expect(grid.rows <= 120)
                container.setFrameSize(CGSize(width: 800, height: 560))
                try await eventually("a new view") { view(of: model) !== before }
                try await eventually("the screen again") { screen(of: model).contains("still here") }
                let after = try #require(view(of: model))
                #expect(after.font.pointSize < before.font.pointSize)
                #expect(after.frame.width <= container.contentSize.width + 1)
                #expect(after.frame.height <= container.contentSize.height + 1)
                #expect(model.host.grid == grid, "watching must not change the size of the program")
            }
        }
    }

    @Test func waitsForACoreThatStartsLater() async throws {
        try await TestCore.with(started: false) { core in
            try await withModel(of: core) { model in
                try await eventually("offline") { isOffline(model) }
                try core.start()
                try await eventually("online") { isOnline(model) }
            }
        }
    }

    @Test func comesBackWhenTheCoreRestarts() async throws {
        try await TestCore.with { core in
            let address = try core.run("sleep 60")
            try await withModel(of: core) { model in
                try await eventually("the session") { model.items[address] != nil }
                model.selection = address
                try await eventually("the terminal") { model.host.grid != nil }

                try core.stop()
                try await eventually("offline") { isOffline(model) }
                try core.start()
                try await eventually("online") { isOnline(model) }
                let new = try core.run("printf 'after restart'; sleep 60")
                try await eventually("a new session") { model.items[new] != nil }
                model.selection = new
                try await eventually("its screen") { screen(of: model).contains("after restart") }
            }
        }
    }
}
