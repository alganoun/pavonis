import CloudAgents
import FakeGitLab
import FakeServer
import Foundation
import GitLab
import Testing

@testable import Pavonis

/// Setting up the cloud agents from the window, on the fake servers.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct CloudSettingsTests {
    private let clock = ManualClock()

    @MainActor private struct Setup {
        let server: FakeGitLab
        let file: URL
        let tokens: FakeTokens
        let keys: FakeTokens
        let tickets: SpaceTickets
        let cloud: CloudFollowing
        let editor: CloudSettingsEditor

        var written: String { (try? String(contentsOf: file, encoding: .utf8)) ?? "" }

        /// What the fields need for the made-up project.
        func fill() {
            (editor.draft.host, editor.draft.path) = (server.host, "atelier/web")
            editor.draft.hasLabels = true
            (editor.draft.trigger, editor.draft.follow) = ("agent::start", "cloud-agent")
            editor.draft[.running] = "agent::working"
            editor.draft[.needsInput] = "agent::needs_input"
            editor.draft.bot = "atelier-bot"
        }
    }

    /// Nothing is set at first. `follow` runs again at each edition, as in the window.
    private func withSetup(_ body: (Setup) async throws -> Void) async throws {
        try await FakeGitLab.with(agents: true) { server in
            let folder = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            let file = folder.appending(path: "Cloud agents/one.json")
            let (tokens, keys) = (FakeTokens(), FakeTokens())
            let tickets = SpaceTickets(tokens: tokens, session: server.session, now: { FakeGitLab.now })
            let cloud = CloudFollowing(
                file: file, tokens: tokens, keys: keys, session: server.session, pace: PollingPace(clock: clock),
                now: { FakeGitLab.now })
            cloud.tickets = tickets
            let window = Task {
                while !Task.isCancelled {
                    let edition = cloud.edition
                    let follow = Task { await cloud.follow() }
                    while cloud.edition == edition, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(2)) }
                    follow.cancel()
                }
            }
            defer { window.cancel() }
            try await body(
                Setup(
                    server: server, file: file, tokens: tokens, keys: keys, tickets: tickets, cloud: cloud,
                    editor: CloudSettingsEditor(cloud: cloud, tickets: tickets)))
        }
    }

    private func eventually(_ what: Testing.Comment, _ isTrue: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !isTrue() {
            try #require(ContinuousClock.now < deadline, what)
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    @Test func aRepositoryIsSetUpFromNothingThenItsAgentsShow() async throws {
        try await withSetup { it in
            let editor = it.editor
            #expect(editor.chosen == .new && editor.repositories == [] && !editor.isChanged)
            it.fill()
            editor.token = FakeGitLab.secret
            await editor.save()
            #expect(editor.problem == nil)
            try await eventually("the agents") { it.cloud.sources.first?.agents.count == 3 }
            #expect(it.cloud.sources.map(\.repository.project) == ["atelier/web"])

            // The secret is in the Keychain only.
            #expect(it.tokens.hasToken(for: it.server.host) && editor.token.isEmpty)
            #expect(!it.written.contains(FakeGitLab.secret) && it.written.contains("agent::start"))
            #expect(editor.chosen == .repository(it.cloud.sources[0].repository) && !editor.isChanged)
        }
    }

    @Test func aChangeReplacesTheEntryAndIsFollowedAtOnce() async throws {
        try await withSetup { it in
            it.fill()
            it.editor.token = FakeGitLab.secret
            await it.editor.save()
            @MainActor func status() -> CloudAgentStatus? {
                it.cloud.sources.first?.agents.first { $0.id.key == "1812" }?.status
            }
            try await eventually("waits") { status() == .needsInput }
            it.editor.draft[.needsInput] = ""
            it.editor.draft[.finished] = "agent::done, agent::needs_input"
            await it.editor.save()
            // No time passes on the clock: a poll would not have come.
            try await eventually("read with the new labels") { status() == .finished }
            #expect(it.cloud.settings.count == 1)
            #expect(it.editor.draft[.finished] == "agent::done, agent::needs_input")
        }
    }

    @Test func aRepositoryWithoutAnyServiceLeavesTheSettings() async throws {
        try await withSetup { it in
            it.editor.draft = CloudDraft(host: "forge.test", path: "atelier/api")
            await it.editor.save()
            #expect(it.editor.problem == CloudDraft.Problem.nothingOn.errorDescription && it.written.isEmpty)
            it.editor.draft.hasCursor = true
            await it.editor.save()
            #expect(it.cloud.settings.map(\.cursor) == [CursorConfig()])
            try await eventually("no key") { it.cloud.sources.first?.problem == .noToken }

            it.editor.draft.hasCursor = false
            await it.editor.save()
            #expect(it.cloud.settings == [] && it.editor.chosen == .new)
            try await eventually("no more followed") { it.cloud.sources == [] }
        }
    }

    @Test func theProjectsOfTheSpacesAreOfferedAfterTheOthers() async throws {
        try await withSetup { it in
            try await it.tickets.save(
                ProjectSettings(project: it.server.project), token: try it.server.token, for: "one")
            let web = Repository(host: it.server.host, project: "atelier/web")
            #expect(it.editor.repositories == [web] && it.editor.chosen == .repository(web))
            #expect(it.editor.draft.path == "atelier/web" && !it.editor.draft.hasLabels && !it.editor.isChanged)

            it.editor.choose(.new)
            it.editor.draft = CloudDraft(host: "forge.test", path: "atelier/api")
            it.editor.draft.hasCursor = true
            await it.editor.save()
            #expect(it.editor.repositories.map(\.project) == ["atelier/api", "atelier/web"])
            it.editor.choose(try it.server.project)
            #expect(it.editor.chosen == .repository(web))
        }
    }

    @Test func whatIsTypedStaysWithItsRepositoryAndATokenDoesNot() async throws {
        try await withSetup { it in
            for name in ["one", "two"] {
                it.editor.choose(.new)
                it.editor.draft = CloudDraft(host: "forge.test", path: "atelier/\(name)")
                it.editor.draft.hasCursor = true
                await it.editor.save()
            }
            let (one, two) = (it.editor.repositories[0], it.editor.repositories[1])
            it.editor.choose(.repository(one))
            it.editor.draft.branch = "main"
            it.editor.token = "typed"
            it.editor.choose(.repository(two))
            #expect(it.editor.draft.branch.isEmpty && it.editor.token.isEmpty && !it.editor.isChanged)
            // Under the name of the other one.
            it.editor.draft.path = one.project
            await it.editor.save()
            #expect(it.editor.problem == "Ce dépôt est déjà dans la liste.")
            #expect(it.cloud.settings.map(\.repository) == [one, two])
            it.editor.choose(.repository(one))
            #expect(it.editor.draft.branch == "main" && it.editor.isChanged)
        }
    }

    @Test func aTokenAddedForTheAgentsReadsTheTicketsThatWaitedForIt() async throws {
        try await withSetup { it in
            let elsewhere = try GitLabProject(host: "forge.test", path: "atelier/api")
            for (space, project) in [("one", try it.server.project), ("other", elsewhere)] {
                try await it.tickets.save(ProjectSettings(project: project), token: nil, for: space)
                try await eventually("no token") { it.tickets.entries[space]?.reading == .failed(.noToken) }
            }
            it.editor.choose(try it.server.project)
            it.editor.token = FakeGitLab.secret
            await it.editor.save()
            #expect(it.editor.problem == nil)
            try await eventually("the tickets") { it.tickets.entries["one"]?.reading == .done }
            #expect(it.tickets.entries["one"]?.tickets?.issues.count == 10)
            #expect(it.tickets.entries["other"]?.reading == .failed(.noToken), "the token is not for its server")
        }
    }

    @Test func aSecretIsAddedAloneAndTakenAway() async throws {
        try await withSetup { it in
            it.editor.draft = CloudDraft(host: "forge.test", path: "atelier/api")
            it.editor.draft.hasCursor = true
            await it.editor.save()
            it.editor.key = "not a key"
            await it.editor.save()
            #expect(it.editor.problem == CloudDraft.Problem.secret.errorDescription)
            #expect(await !it.cloud.has(.cursor))
            it.editor.key = "made-up"
            await it.editor.save()
            #expect(it.editor.key.isEmpty && it.keys.hasToken(for: "api.cursor.com"))
            #expect(await it.cloud.has(.cursor))
            #expect(!it.written.contains("made-up"))
            try await it.cloud.remove(.cursor)
            #expect(await !it.cloud.has(.cursor))
        }
    }

    @Test func settingsThatCannotBeReadAreNotWrittenOver() async throws {
        try await withSetup { it in
            try FileManager.default.createDirectory(
                at: it.file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("{".utf8).write(to: it.file)
            it.fill()
            await it.editor.save()
            #expect(it.editor.problem?.hasPrefix("Rien n’a été enregistré.") == true)
            #expect(it.written == "{" && it.editor.isChanged)
            it.cloud.reload()
            try await eventually("said") { it.cloud.hasUnreadableSettings }
            // Without the file, all starts again.
            try FileManager.default.removeItem(at: it.file)
            it.cloud.reload()
            try await eventually("no more said") { !it.cloud.hasUnreadableSettings }
            await it.editor.save()
            #expect(it.editor.problem == nil && it.cloud.settings.count == 1)
        }
    }

    @Test func theFieldsAreCheckedBeforeAnythingIsWritten() throws {
        var draft = CloudDraft(host: "https://Forge.test/", path: "/atelier/web/")
        #expect(try draft.checked() == nil)
        draft.hasLabels = true
        #expect(throws: CloudDraft.Problem.noTrigger) { try draft.checked() }
        draft.trigger = "agent::start, other"
        #expect(throws: CloudDraft.Problem.comma) { try draft.checked() }
        draft.trigger = " agent::start "
        #expect(throws: CloudDraft.Problem.noBot) { try draft.checked() }
        draft.bot = "bot"
        draft[.finished] = "done, merged,"
        draft[.error] = "merged"
        #expect(throws: CloudDraft.Problem.twoStatuses(label: "merged")) { try draft.checked() }
        draft[.error] = " "
        draft.hasCursor = true
        draft.branch = "my branch"
        #expect(throws: CloudDraft.Problem.branch) { try draft.checked() }
        draft.branch = " "
        let repository = Repository(host: "forge.test", project: "atelier/web")
        let settings = CloudSettings(
            repository: repository,
            labels: LabelConfig(
                repository: repository, triggerLabel: "agent::start",
                statuses: ["done": .finished, "merged": .finished], botMarker: "bot"),
            cursor: CursorConfig())
        #expect(try draft.checked() == settings)
        // A status without a field is kept too.
        let odd = LabelConfig(
            repository: repository, triggerLabel: "go", statuses: ["paused": .unknown], botMarker: "bot")
        #expect(try CloudDraft(CloudSettings(repository: repository, labels: odd)).checked()?.labels == odd)

        draft.path = "atelier"
        #expect(throws: CloudDraft.Problem.project(.path)) { try draft.checked() }
    }
}
