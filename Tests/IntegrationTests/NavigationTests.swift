import AppKit
import HerdrCore
import SwiftUI
import Testing

@testable import Pavonis

/// What the menu "Aller" does, on a real core. The shortcuts themselves are tried in the real window.
extension AppModelTests {
    /// An agent that reports a status, then repeats what it gets.
    private func agent(_ core: TestCore, _ name: String, _ state: String, in space: Space) async throws -> String {
        let address = try await core.run(
            #"printf '\033]7501;state=\#(state)\007'; while read line; do printf "[\#(name):$line]"; done"#)
        try await core.place(address, in: space.id)
        return address
    }

    private func twoSpaces(_ model: AppModel) async throws -> (Space, Space) {
        let (a, b) = (Space(name: "A", folder: "/tmp"), Space(name: "B", folder: "/tmp"))
        try await eventually("online") { isOnline(model) }
        try await model.editSpaces { list in [a, b].forEach { list.add($0) } }
        return (a, b)
    }

    @Test func theNextAndPreviousSessionGoRoundInTheSpace() async throws {
        try await TestCore.with { core in
            try await withModel(of: core) { model in
                let (a, b) = try await twoSpaces(model)
                #expect(!model.showSession(1), "an empty space")
                var inA: [String] = []
                for name in ["a1", "a2", "a3"] {
                    inA.append(try await agent(core, name, "idle", in: a))
                    try await eventually("\(name)") { model.current?.sessions == inA }
                }
                _ = try await agent(core, "b1", "idle", in: b)
                try await eventually("the other space") { model.sections.last?.sessions.count == 1 }

                var seen: [String?] = []
                for step in [1, 1, 1, 1, -1, -1] {
                    #expect(model.showSession(step))
                    seen.append(model.selection)
                }
                #expect(seen == [inA[0], inA[1], inA[2], inA[0], inA[2], inA[1]])
                try await eventually("ready to type in") { model.host.takesKeys }
            }
        }
    }

    @Test func theNextAnswerIsLookedForInEverySpace() async throws {
        try await TestCore.with { core in
            try await withModel(of: core) { model in
                let (a, b) = try await twoSpaces(model)
                let quiet = try await agent(core, "quiet", "working", in: a)
                try await eventually("an agent") { model.items[quiet]?.status == .working }
                #expect(!model.showNextWaiting() && model.selection == nil, "nobody waits")

                let (inA, inB) = (
                    try await agent(core, "a", "blocked", in: a), try await agent(core, "b", "blocked", in: b)
                )
                try await eventually("both wait") { [inA, inB].allSatisfy { model.items[$0]?.status == .waiting } }
                try await eventually("both placed") {
                    model.sections.map { Set($0.sessions) } == [[quiet, inA], [inB]]
                }
                #expect(model.showNextWaiting() && model.selection == inA)
                #expect(model.showNextWaiting() && model.selection == inB)
                #expect(model.currentSpace == b, "the sidebar follows")
                try await eventually("ready for the answer") { model.host.takesKeys }
                #expect(model.showNextWaiting() && model.selection == inA, "goes round")

                try await core.hc("kill", inB)
                try await eventually("one left") { model.items[inB]?.status != .waiting }
                #expect(!model.showNextWaiting() && model.selection == inA, "the only one is on screen")
            }
        }
    }

    @Test func theKeyboardGoesFromTheListToTheTerminalAndBack() async throws {
        try await TestCore.with { core in
            try await withModel(of: core) { model in
                let (a, _) = try await twoSpaces(model)
                let address = try await agent(core, "a", "idle", in: a)
                let sidebar = SidebarState(model: model)
                let window = HiddenWindow(
                    showing: NSHostingView(rootView: MainView(model: model, dialogs: Dialogs(), sidebar: sidebar)))
                window.setContentSize(CGSize(width: 1180, height: 760))
                try await eventually("the agent") { model.current?.sessions == [address] }
                #expect(!model.typeInShown(), "nothing on screen")
                #expect(model.showSession(1))
                try await eventually("its screen") {
                    window.layoutIfNeeded()
                    return model.host.phase == .live
                }

                sidebar.columns = .detailOnly
                sidebar.takeKeyboard()
                try await eventually("the keys in the list") {
                    window.layoutIfNeeded()
                    return window.firstResponder is NSTableView
                }
                #expect(sidebar.columns == .all, "a hidden list comes back")

                #expect(model.typeInShown())
                try await eventually("open to type in") { model.host.takesKeys }
                #expect(window.firstResponder === view(of: model))

                sidebar.takeKeyboard()
                try await eventually("the keys in the list again") { window.firstResponder is NSTableView }
                let terminal = view(of: model)
                #expect(model.typeInShown())
                #expect(window.firstResponder === terminal, "at once: it was still open to type in")
                try type("yes\r", in: view(of: model))
                try await eventually("the answer") { screen(of: model).contains("[a:yes]") }
            }
        }
    }
}
