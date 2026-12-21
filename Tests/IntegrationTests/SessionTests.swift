import Foundation
import HerdrCore
import Testing

@testable import Pavonis

/// Sessions started, changed and ended from Pavonis, with nothing else on the core.
extension AppModelTests {
    private func space(_ model: AppModel, _ name: String, folder: String = "/usr") async throws -> Space {
        let space = Space(name: name, folder: folder)
        try await model.editSpaces { $0.add(space) }
        return space
    }

    private func sessions(of model: AppModel, in space: Space?) -> [String]? {
        model.sections.first { $0.space?.id == space?.id }?.sessions
    }

    @Test func aNewTerminalOpensInItsSpaceAndFolderReadyToType() async throws {
        try await TestCore.with { core in
            try await withModel(of: core) { model in
                try await eventually("online") { isOnline(model) }
                let work = try await space(model, "Work")
                try await model.start(in: work)
                try await eventually("typing in the new session") { model.host.takesKeys }
                let address = try #require(model.selection)
                #expect(sessions(of: model, in: work) == [address])
                #expect(model.currentSpace == work)
                try type("echo \"in $(pwd)\"\r", in: view(of: model))
                try await eventually("its folder") { screen(of: model).contains("in /usr") }
            }
        }
    }

    @Test func anAgentThatPavonisStartsShowsItsStatus() async throws {
        try await TestCore.with { core in
            try await withModel(of: core) { model in
                try await eventually("online") { isOnline(model) }
                let work = try await space(model, "Work")
                try await model.start(["/bin/sh", "-c", #"printf '\033]7501;state=working\007'; sleep 60"#], in: work)
                let address = try #require(await selected(model))
                try await eventually("working") { model.items[address]?.state == "working" }
                #expect(model.items[address]?.isBusy == true)
            }
        }
    }

    @Test func anAgentGetsTheVariablesOfTheUsersShell() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "shell")
        try Data("#!/bin/sh\nexport FROM_ZSHRC=yes\nexec /bin/sh -c \"$4\"\n".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        try await TestCore.with { core in
            try await withModel(of: core, shell: LoginShell(path: file.path)) { model in
                try await eventually("online") { isOnline(model) }
                try await model.start(["/bin/sh", "-c", #"echo "got $FROM_ZSHRC $HC_SESSION"; read line"#], in: nil)
                _ = try await selected(model)
                try await eventually("the variable") { screen(of: model).contains("got yes \(core.endpoint.session)") }
            }
        }
    }

    @Test func aCommandThatIsNotFoundIsSaidSo() async throws {
        try await TestCore.with { core in
            try await withModel(of: core) { model in
                try await eventually("online") { isOnline(model) }
                let command = AgentCommand(text: "no-such-agent --go")
                var said: String?
                do { try await model.start(command.argv, in: nil) } catch { said = command.explain(error) }
                #expect(said?.contains("« no-such-agent » est introuvable") == true)
                #expect(model.items.isEmpty && model.selection == nil)
            }
        }
    }

    @Test func aSessionIsRenamedMovedAndClosed() async throws {
        try await TestCore.with { core in
            try await withModel(of: core) { model in
                try await eventually("online") { isOnline(model) }
                let (work, play) = (try await space(model, "Work"), try await space(model, "Play"))
                try await model.start(in: work)
                let address = try #require(await selected(model))
                let item = try #require(model.items[address])
                try await eventually("an idle shell") { !item.isBusy && item.title != "" }

                try await model.rename(address, to: "  Serveur  ")
                try await eventually("its new name") { item.title == "Serveur" }
                try await model.rename(address, to: "")
                // Asked now: a shell that starts changes its title more than once.
                try await eventually("the program's title again") {
                    let record = try #require(try await core.terminal(address))
                    return record.labels[SessionItem.titleLabel, default: ""].isEmpty
                        && item.title == SessionItem.title(of: record)
                }

                try await model.move(address, to: play)
                try await eventually("in Play") { sessions(of: model, in: play) == [address] }
                try await model.move(address, to: nil)
                try await eventually("outside") { sessions(of: model, in: nil) == [address] }

                try type("sleep 60\r", in: view(of: model))
                try await eventually("busy") { item.isBusy }
                try await model.close(address)
                try await eventually("gone") { model.items[address] == nil && model.selection == nil }
                #expect(model.sections.map(\.space?.name) == ["Work", "Play"])
            }
        }
    }

    @Test func anEndedSessionStartsAgainInItsPlace() async throws {
        try await TestCore.with { core in
            try await withModel(of: core) { model in
                try await eventually("online") { isOnline(model) }
                let work = try await space(model, "Work", folder: "/bin")
                try await model.start(["/bin/sh", "-c", "pwd; read line"], in: work)
                let first = try #require(await selected(model))
                try await model.rename(first, to: "Lecteur")
                try type("\r", in: view(of: model))
                try await eventually("ended") { model.items[first]?.isLive == false }

                try await model.startAgain(first)
                try await eventually("the new one, ready to type") {
                    model.selection != first && model.host.takesKeys && model.items[first] == nil
                }
                let second = try #require(model.selection)
                #expect(sessions(of: model, in: work) == [second])
                #expect(model.items[second]?.title == "Lecteur")
                try await eventually("in the same folder") { screen(of: model).contains("/bin") }
            }
        }
    }

    /// The session that Pavonis has just started, once it is shown.
    private func selected(_ model: AppModel) async throws -> String? {
        try await eventually("a new session shown") { model.selection != nil && model.host.phase == .live }
        return model.selection
    }
}
