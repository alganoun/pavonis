import FakeGitLab
import Foundation
import Testing

@testable import GitLab

@Suite struct FilesTests {
    private func with(_ body: (GitLabFiles, URL) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try await body(GitLabFiles(folder: folder.appending(path: "GitLab")), folder)
    }

    @Test func ticketsComeBackAsTheyWereRead() async throws {
        try await FakeGitLab.with { server in
            try await with { files, _ in
                let reader = try GitLabReader(project: server.project, token: server.token, session: server.session)
                let tickets = try await reader.tickets(now: FakeGitLab.now)
                #expect(files.tickets(of: "one", in: tickets.project) == nil)
                try files.save(tickets, of: "one")
                #expect(files.tickets(of: "one", in: tickets.project) == tickets)
                let other = try GitLabProject(host: server.host, path: "atelier/docs")
                #expect(files.tickets(of: "one", in: other) == nil, "tickets of another project")
                files.removeTickets(of: "one")
                #expect(files.tickets(of: "one", in: tickets.project) == nil)
            }
        }
    }

    @Test func aSpaceChangesOnlyItsOwnProject() async throws {
        try await with { files, _ in
            let web = ProjectSettings(
                project: try GitLabProject(host: "gitlab.example:8443", path: "atelier/web"),
                labels: LabelRules(["doing": .status(.inProgress), "area": .project]))
            let docs = ProjectSettings(project: try GitLabProject(host: "gitlab.example", path: "atelier/docs"))
            try files.save(web, of: "one")
            try files.save(docs, of: "two")
            #expect(files.settings() == ["one": web, "two": docs])
            try files.save(nil, of: "one")
            #expect(files.settings() == ["two": docs])
        }
    }

    @Test func removingSeveralProjectsAtOnceKeepsOnlyTheOtherSpaces() async throws {
        try await with { files, _ in
            let settings = ProjectSettings(project: try GitLabProject(host: "gitlab.example", path: "atelier/web"))
            let removed = (0..<32).map { "space-\($0)" }
            for space in removed + ["kept"] { try files.save(settings, of: space) }
            try await withThrowingTaskGroup(of: Void.self) { group in
                for space in removed { group.addTask { try files.save(nil, of: space) } }
                try await group.waitForAll()
            }
            #expect(files.settings() == ["kept": settings])
        }
    }

    /// The file as it was written before there was a switch.
    @Test func aProjectKeptBeforeTheSwitchDoesNotAllowWriting() async throws {
        try await with { files, folder in
            let kept = folder.appending(path: "GitLab")
            try FileManager.default.createDirectory(at: kept, withIntermediateDirectories: true)
            let before = """
                {
                  "one" : {
                    "labels" : {
                      "meanings" : {
                        "statut::en cours" : {
                          "status" : {
                            "_0" : "inProgress"
                          }
                        }
                      }
                    },
                    "project" : {
                      "host" : "gitlab.example",
                      "path" : "atelier/web"
                    }
                  }
                }
                """
            try Data(before.utf8).write(to: kept.appending(path: "projects.json"))
            var settings = ProjectSettings(
                project: try GitLabProject(host: "gitlab.example", path: "atelier/web"),
                labels: LabelRules(["statut::en cours": .status(.inProgress)]))
            #expect(files.settings() == ["one": settings])
            #expect(files.settings()["one"]?.allowsWriting == false)

            settings.allowsWriting = true
            try files.save(settings, of: "one")
            #expect(files.settings()["one"]?.allowsWriting == true)
        }
    }

    @Test func theViewOfEachSpaceIsKept() async throws {
        try await with { files, _ in
            var view = TicketView()
            (view.isMine, view.stage, view.people, view.folded) = (true, .active, ["alex"], [.done, .contradictory])
            try files.save(view: view, of: "one")
            try files.save(view: TicketView(), of: "two")
            #expect(files.views() == ["one": view, "two": TicketView()])
            try files.save(view: nil, of: "one")
            #expect(Array(files.views().keys) == ["two"] && files.settings().isEmpty)
        }
    }

    @Test func aViewKeptBeforeTheBoardKeepsItsFilters() async throws {
        try await with { files, folder in
            let kept = folder.appending(path: "GitLab")
            try FileManager.default.createDirectory(at: kept, withIntermediateDirectories: true)
            let before = """
                {"one": {"isMine": true, "stage": "active", "people": ["alex"], "labels": ["API"],
                    "projects": ["projet::Paiements"], "folded": ["done"]},
                 "two": {"isMine": false, "stage": "backlog", "people": [], "labels": [], "projects": [], "folded": []}}
                """
            try Data(before.utf8).write(to: kept.appending(path: "views.json"))

            var one = TicketView()
            (one.isMine, one.stage, one.people, one.folded) = (true, .active, ["alex"], [.done])
            (one.labels, one.projects) = (["API"], ["projet::Paiements"])
            var two = TicketView()
            two.stage = .backlog
            #expect(files.views() == ["one": one, "two": two])

            (two.layout, two.hidden, two.goals) = (.board, [.done, .contradictory], ["epic 61"])
            try files.save(view: two, of: "two")
            #expect(files.views() == ["one": one, "two": two])
        }
    }

    @Test func ticketsKeptBeforeTheAccountWasReadStillShow() async throws {
        try await FakeGitLab.with { server in
            try await with { files, folder in
                let reader = try GitLabReader(project: server.project, token: server.token, session: server.session)
                var tickets = try await reader.tickets(now: FakeGitLab.now)
                tickets.me = nil
                try files.save(tickets, of: "one")
                let file = folder.appending(path: "GitLab/tickets/one.json")
                #expect(try !String(contentsOf: file, encoding: .utf8).contains("\"me\":"))
                #expect(files.tickets(of: "one", in: tickets.project) == tickets)
            }
        }
    }

    /// A token that may not read the account still reads the project.
    @Test func aRefusedAccountLeavesItUnknown() async throws {
        try await FakeGitLab.with { server in
            server.answers { $0.path.hasSuffix("/api/v4/user") ? .status(403) : .project }
            let reader = try GitLabReader(project: server.project, token: server.token, session: server.session)
            let tickets = try await reader.tickets(now: FakeGitLab.now)
            #expect(tickets.me == nil && tickets.issues.count == 10)
        }
    }

    @Test func onlyTheUserCanOpenTheFolderAndNoTokenIsInIt() async throws {
        try await FakeGitLab.with { server in
            try await with { files, folder in
                let project = try server.project
                let reader = try GitLabReader(project: project, token: server.token, session: server.session)
                try files.save(await reader.tickets(now: FakeGitLab.now), of: "../../one")
                try files.save(ProjectSettings(project: project), of: "../../one")
                let manager = FileManager.default
                let mode = try manager.attributesOfItem(atPath: folder.appending(path: "GitLab").path)
                #expect(mode[.posixPermissions] as? Int == 0o700)
                let found = try manager.subpathsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".json") }
                #expect(found.count == 2 && found.allSatisfy { $0.hasPrefix("GitLab/") }, "\(found)")
                for file in found {
                    let text = try String(contentsOf: folder.appending(path: file), encoding: .utf8)
                    #expect(!text.contains(FakeGitLab.secret))
                }
            }
        }
    }
}

/// On the real Keychain, with an item of the test's own that holds a made-up value and is removed at the end.
@Suite struct KeychainTests {
    @Test func keepsATokenForEachHost() throws {
        let tokens = KeychainTokens(service: "dev.pavonis.tests.\(UUID().uuidString)")
        let (one, two) = ("one.gitlab.example", "two.gitlab.example")
        defer { for host in [one, two] { try? tokens.remove(for: host) } }
        #expect(try tokens.token(for: one) == nil && !tokens.hasToken(for: one))
        try tokens.remove(for: one)

        try tokens.save(try #require(GitLabToken("made-up-1")), for: one)
        try tokens.save(try #require(GitLabToken("made-up-2")), for: two)
        try tokens.save(try #require(GitLabToken("made-up-3")), for: one)
        #expect(try tokens.token(for: one) == GitLabToken("made-up-3") && tokens.hasToken(for: one))
        #expect(try tokens.token(for: two) == GitLabToken("made-up-2"))

        try tokens.remove(for: one)
        #expect(try tokens.token(for: one) == nil && !tokens.hasToken(for: one))
        #expect(tokens.hasToken(for: two))
    }
}
