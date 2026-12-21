import Foundation
import HerdrCore
import Testing

@testable import Pavonis

/// One space at a time in the sidebar: which one is shown, and what shows with it.
extension AppModelTests {
    private func space(_ model: AppModel, _ name: String) async throws -> Space {
        let space = Space(name: name, folder: "/tmp")
        try await model.editSpaces { $0.add(space) }
        return space
    }

    private func sessions(of model: AppModel, in space: Space?) -> [String]? {
        model.sections.first { $0.space?.id == space?.id }?.sessions
    }

    private var echo: String { #"while read line; do printf "[NAME:$line]"; done"# }

    /// Two programs in the space, the first one to start has the first address.
    private func pair(_ core: TestCore, named name: String, in space: Space) async throws -> [String] {
        var addresses: [String] = []
        for number in 1...2 {
            let label = "\(name)\(number)"
            let address = try await core.run(echo.replacingOccurrences(of: "NAME", with: label))
            try await core.place(address, in: space.id)
            addresses.append(address)
        }
        return addresses
    }

    @Test func showingASpaceSelectsItsFirstSessionAndOnlyWatchesIt() async throws {
        try await TestCore.with { core in
            try await withModel(of: core) { model in
                try await eventually("online") { isOnline(model) }
                let (a, b) = (try await space(model, "A"), try await space(model, "B"))
                let (inA, inB) = (try await pair(core, named: "a", in: a), try await pair(core, named: "b", in: b))
                try await eventually("both spaces") {
                    sessions(of: model, in: a) == inA && sessions(of: model, in: b) == inB
                }
                #expect(model.current?.space == a, "the first space, before anything is shown")

                try await show(inA[1], in: model)
                try await startTyping(in: model)
                #expect(model.currentSpace == a)

                model.show(section: b.id)
                #expect(model.currentSpace == b)
                #expect(model.selection == inB[0], "the first session, not the last")
                #expect(model.host.access == .watching, "typing is never carried over to another session")
                try await eventually("its screen") { model.host.phase == .live }
                try type("watched\r", in: view(of: model))

                try await startTyping(in: model)
                try type("asked\r", in: view(of: model))
                try await eventually("typed keys") { screen(of: model).contains("[b1:asked]") }
                #expect(!screen(of: model).contains("watched"))
                #expect(!screen(of: model).contains("[a2:"))
            }
        }
    }

    @Test func showingAnEmptySpaceClearsTheTerminal() async throws {
        try await TestCore.with { core in
            try await withModel(of: core) { model in
                try await eventually("online") { isOnline(model) }
                let (a, empty) = (try await space(model, "A"), try await space(model, "Empty"))
                let inA = try await pair(core, named: "a", in: a)
                try await eventually("its sessions") { sessions(of: model, in: a) == inA }
                try await show(inA[0], in: model)
                #expect(view(of: model) != nil)

                model.show(section: empty.id)
                #expect(model.currentSpace == empty)
                #expect(model.selection == nil)
                #expect(model.host.phase == .empty && view(of: model) == nil)
            }
        }
    }

    @Test func pickingTheCurrentSpaceLeavesTheTypingSessionAlone() async throws {
        try await TestCore.with { core in
            try await withModel(of: core) { model in
                try await eventually("online") { isOnline(model) }
                let (a, b) = (try await space(model, "A"), try await space(model, "B"))
                let inA = try await pair(core, named: "a", in: a)
                try await eventually("its sessions") { sessions(of: model, in: a) == inA }
                try await show(inA[1], in: model)
                try await startTyping(in: model)
                let shown = view(of: model)

                model.show(section: a.id)
                model.show(section: "no such space")
                #expect(model.selection == inA[1] && model.currentSpace == a)
                #expect(model.host.access == .typing && view(of: model) === shown)

                model.show(section: b.id)
                #expect(model.selection == nil && model.currentSpace == b)
                model.show(section: b.id)
                #expect(model.currentSpace == b)
            }
        }
    }

    @Test func aSessionStartedInAnotherSpaceShowsThatSpace() async throws {
        try await TestCore.with { core in
            try await withModel(of: core) { model in
                try await eventually("online") { isOnline(model) }
                let (a, b) = (try await space(model, "A"), try await space(model, "B"))
                model.show(section: a.id)
                try await model.start(in: b)
                // The core announces the new session after its answer: wait for it, as the list does.
                try await eventually("the new session is shown") { model.selection != nil }
                let address = try #require(model.selection)
                try await eventually("listed in its space") { sessions(of: model, in: b) == [address] }
                #expect(model.currentSpace == b)
            }
        }
    }

    @Test func theCurrentSpaceFollowsAMovedSessionAndADeletedSpace() async throws {
        try await TestCore.with { core in
            let program = try await core.run("sleep 60")
            try await withModel(of: core) { model in
                try await eventually("online") { isOnline(model) }
                let (a, b) = (try await space(model, "A"), try await space(model, "B"))
                try await core.place(program, in: a.id)
                try await show(program, in: model)
                #expect(model.currentSpace == a)

                try await core.place(program, in: b.id)
                try await eventually("the session moved") { sessions(of: model, in: b) == [program] }
                #expect(model.currentSpace == b && model.selection == program)

                try await model.editSpaces { $0.remove(b.id) }
                try await eventually("outside") { sessions(of: model, in: nil) == [program] }
                #expect(model.current?.space == nil && model.current?.sessions == [program])
                #expect(model.selection == program)
            }
        }
    }

    @Test func aDeletedCurrentSpaceWithoutASessionFallsBackToTheFirstAndStaysThere() async throws {
        try await TestCore.with { core in
            try await withModel(of: core) { model in
                try await eventually("online") { isOnline(model) }
                let (a, b) = (try await space(model, "A"), try await space(model, "B"))
                model.show(section: b.id)
                #expect(model.currentSpace == b)

                try await model.editSpaces { $0.remove(b.id) }
                #expect(model.currentSpace == a)

                let program = try await core.run("sleep 60")
                try await eventually("a session outside") { sessions(of: model, in: nil) == [program] }
                #expect(model.currentSpace == a && model.selection == nil, "no jump to the new section")
            }
        }
    }

    @Test func aSectionThatComesBackIsNotShownByAStaleChoice() async throws {
        try await TestCore.with { core in
            let first = try await core.run("sleep 60")
            try await withModel(of: core) { model in
                try await eventually("online") { isOnline(model) }
                let a = try await space(model, "A")
                try await eventually("outside") { sessions(of: model, in: nil) == [first] }
                // Outside was alone, so it was the one shown until the space came.
                model.show(section: a.id)
                model.show(section: "outside")
                #expect(model.current?.space == nil && model.selection == first)

                try await model.close(first)
                try await eventually("nothing outside") {
                    model.items[first] == nil && sessions(of: model, in: nil) == nil
                }
                #expect(model.currentSpace == a && model.selection == nil)

                let second = try await core.run("sleep 60")
                try await eventually("outside again") { sessions(of: model, in: nil) == [second] }
                #expect(model.currentSpace == a, "outside has to be asked for")
            }
        }
    }
}
