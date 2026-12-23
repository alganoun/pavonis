import AppKit
import CloudAgents
import FakeGitLab
import SwiftUI
import Testing

@testable import Pavonis

/// The page of a cloud agent in a window that is not shown, on a real core and the fake server.
extension AppModelTests {
    /// The model with one session and the made-up cloud agents, and its window.
    @MainActor struct CloudWindow {
        let model: AppModel
        let core: TestCore
        let address: String
        let sidebar: SidebarState
        let window: HiddenWindow

        /// The agent on the issue of this number.
        func agent(_ number: Int) throws -> CloudAgent.ID {
            try #require(model.cloud.sources.first?.agents.first { $0.id.key == String(number) }?.id)
        }

        func draw() {
            window.layoutIfNeeded()
            window.displayIfNeeded()
        }

        func expect(_ what: Testing.Comment, _ condition: () -> Bool) async throws {
            try await eventually(what) {
                draw()
                return condition()
            }
        }
    }

    func withCloud(_ body: (CloudWindow) async throws -> Void) async throws {
        try await FakeGitLab.with(agents: true) { server in
            let file = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString).json")
            defer { try? FileManager.default.removeItem(at: file) }
            let settings: [String: Any] = [
                "host": server.host, "project": "atelier/web", "triggerLabel": "agent::start",
                "followLabel": "cloud-agent", "botMarker": "atelier-bot",
                "statuses": [
                    "agent::queued": "queued", "agent::working": "running", "agent::done": "finished",
                    "agent::needs_input": "needsInput",
                ],
            ]
            try JSONSerialization.data(withJSONObject: [settings]).write(to: file)
            let cloud = CloudFollowing(
                file: file, tokens: FakeTokens([server.host: try server.token]), session: server.session)
            try await TestCore.with { core in
                let address = try await core.run("sleep 60")
                try await withModel(of: core, cloud: cloud) { model in
                    try await show(address, in: model)
                    let follow = Task { await cloud.follow() }
                    let sidebar = SidebarState(model: model)
                    let view = MainView(model: model, dialogs: Dialogs(), sidebar: sidebar, openPage: { _ in })
                    let window = HiddenWindow(showing: NSHostingView(rootView: view), isDeferred: false)
                    window.setContentSize(CGSize(width: 1160, height: 740))
                    let result: Result<Void, any Error>
                    do {
                        try await eventually("the agents") { cloud.sources.first?.agents.count == 3 }
                        try await body(
                            CloudWindow(
                                model: model, core: core, address: address, sidebar: sidebar, window: window))
                        result = .success(())
                    } catch {
                        result = .failure(error)
                    }
                    follow.cancel()
                    await follow.value
                    try result.get()
                }
            }
        }
    }

    @Test func thePageOfACloudAgentTakesThePlaceOfTheTerminal() async throws {
        try await withCloud { it in
            let model = it.model
            let (first, second) = (try it.agent(1812), try it.agent(1830))
            let session = SidebarRow.session(it.address)

            model.listed = .cloud(first)
            #expect(model.page == .cloud(first) && model.listed == .cloud(first))
            #expect(model.selection == it.address, "the session stays under the page")
            model.listed = .cloud(second)
            #expect(model.page == .cloud(second) && model.listed == .cloud(second))
            // What a list writes when the row it lit is gone.
            model.listed = nil
            #expect(model.page == .cloud(second) && model.selection == it.address)
            // The list of the sidebar has the row of the agent: the page stays when the keys go there.
            it.sidebar.takeKeyboard()
            #expect(model.page == .cloud(second))

            // A click on the row of the shown session.
            model.listed = session
            #expect(model.page == .agents && model.listed == session)

            model.listed = .cloud(first)
            let other = try await it.core.run("sleep 60")
            try await eventually("the other one") { model.items[other] != nil }
            model.selection = other
            #expect(model.page == .agents, "another session")

            model.listed = .cloud(first)
            #expect(model.toggleFiles() && model.page == .files && model.listed == nil)
            model.listed = .cloud(first)
            #expect(model.page == .cloud(first))

            // A session that only goes away takes no page of an agent with it.
            try await it.core.hc("kill", other)
            try await eventually("ended") { model.items[other]?.isLive == false }
            try await model.close(other)
            try await eventually("removed") { model.selection == nil }
            #expect(model.page == .cloud(first) && model.listed == .cloud(first))
        }
    }
}
