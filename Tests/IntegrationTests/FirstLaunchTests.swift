import AppKit
@testable import HerdrCore
import SwiftUI
import Testing

@testable import Pavonis

/// A shell whose PATH leads to one folder only, with the agents that a test installs there.
private struct FakeShell {
    let folder = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString)")
    var shell: LoginShell { LoginShell(path: folder.appending(path: "shell").path) }

    init(agents: [String]) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try write("shell", "PATH='\(folder.path)' exec /bin/sh -c \"$4\"")
        for agent in agents { try install(agent) }
    }

    func install(_ agent: String) throws { try write(agent, "echo \"I am \(agent)\"; read line") }
    func remove() { try? FileManager.default.removeItem(at: folder) }

    private func write(_ name: String, _ script: String) throws {
        let file = folder.appending(path: name)
        try "#!/bin/sh\n\(script)\n".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
    }
}

/// The first screens in a window that is not shown, on a real core, with the keys of the user.
extension AppModelTests {
    private func window(on model: AppModel) -> HiddenWindow {
        let window = HiddenWindow(
            showing: NSHostingView(
                rootView: MainView(model: model, dialogs: Dialogs(), sidebar: SidebarState(model: model))))
        window.setContentSize(CGSize(width: 1180, height: 760))
        return window
    }

    /// Whether something in the window took it, as a key equivalent.
    private func press(_ character: String, _ code: UInt16, in window: NSWindow) throws -> Bool {
        window.layoutIfNeeded()
        window.displayIfNeeded()
        return window.performKeyEquivalent(
            with: try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, characters: character,
                    charactersIgnoringModifiers: character, isARepeat: false, keyCode: code)))
    }

    /// Presses Return once: only the press that a button takes counts.
    private func pressReturn(in window: NSWindow) async throws {
        try await eventually("a button for Return") { try press("\r", 36, in: window) }
    }

    private func space(_ model: AppModel, named name: String) async throws {
        try await model.editSpaces { $0.add(Space(name: name, folder: NSTemporaryDirectory())) }
    }

    @Test func twoKeysLeadFromNothingToAnAgentToTypeIn() async throws {
        let fake = try FakeShell(agents: ["codex"])
        defer { fake.remove() }
        try await TestCore.with { core in
            try await withModel(of: core, shell: fake.shell) { model in
                let window = window(on: model)
                try await eventually("online") { isOnline(model) }
                try await pressReturn(in: window)
                try await eventually("the first space") { model.spaces.map(\.name) == ["Personnel"] }
                try await eventually("the agents") { model.installedAgents == [.codex] }
                try await pressReturn(in: window)
                try await eventually("the agent") { screen(of: model).contains("I am codex") }
                #expect(model.host.access == .typing)
                #expect(model.items.count == 1 && model.current?.agents.count == 1)
                #expect(model.currentSpace == model.spaces.first)
            }
        }
    }

    @Test func theArrowsChooseAmongTheAgentsOfThisMac() async throws {
        let fake = try FakeShell(agents: ["claude", "opencode"])
        defer { fake.remove() }
        try await TestCore.with { core in
            try await withModel(of: core, shell: fake.shell) { model in
                try await eventually("online") { isOnline(model) }
                try await space(model, named: "Shop")
                let window = window(on: model)
                try await eventually("the agents") { model.installedAgents == [.claudeCode, .openCode] }
                try await eventually("an agent to choose") { try press("\u{F703}", 124, in: window) }
                try await pressReturn(in: window)
                try await eventually("an agent") { screen(of: model).contains("I am ") }
                #expect(screen(of: model).contains("I am opencode"))
            }
        }
    }

    /// Return is for the search field then: it must not start an agent behind the panel.
    @Test func anOpenSelectorKeepsReturn() async throws {
        let fake = try FakeShell(agents: ["codex"])
        defer { fake.remove() }
        try await TestCore.with { core in
            try await withModel(of: core, shell: fake.shell) { model in
                try await eventually("online") { isOnline(model) }
                try await space(model, named: "Shop")
                await model.findAgents()
                let selector = SpaceSelector(model: model)
                let hosting = NSHostingView(
                    rootView: TerminalScreen(model: model, dialogs: Dialogs(), selector: selector, openPage: { _ in }))
                let window = HiddenWindow(showing: hosting)
                selector.toggle()
                for _ in 1...20 {
                    #expect(try !press("\r", 36, in: window))
                    try await Task.sleep(for: .milliseconds(5))
                }
                selector.close()
                try await pressReturn(in: window)
                try await eventually("the agent") { model.items.count == 1 }
            }
        }
    }

    @Test func anAgentInstalledMeanwhileIsFound() async throws {
        let fake = try FakeShell(agents: [])
        defer { fake.remove() }
        try await TestCore.with { core in
            try await withModel(of: core, shell: fake.shell) { model in
                try await eventually("online") { isOnline(model) }
                await model.findAgents()
                #expect(model.installedAgents == [])
                try fake.install("claude")
                await model.findAgents()
                #expect(model.installedAgents == [.claudeCode])
            }
        }
    }

    @Test func aCoreThatDoesNotStartIsTriedAgainAtOnce() async throws {
        try await TestCore.with(started: false) { core in
            try await withOwnCore(of: core) { own in
                // A file where the folder of the cores goes: nothing can be installed there.
                try Data().write(to: own.folder)
                try await withModel(of: core, own: own) { model in
                    try await eventually("a reason") { if case .cannotStart = model.link { true } else { false } }
                    let window = window(on: model)
                    try FileManager.default.removeItem(at: own.folder)
                    let start = ContinuousClock.now
                    try await pressReturn(in: window)
                    #expect(model.link == .starting, "says at once that it tries")
                    try await eventually("online") { isOnline(model) }
                    #expect(ContinuousClock.now - start < .seconds(20), "without waiting for the pause of 30 s")
                }
            }
        }
    }
}
