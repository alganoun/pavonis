import FakeGitLab
import Foundation
import GitLab
import Testing

@testable import HerdrCore
@testable import Pavonis

@Suite struct SearchSourceTests {
    private let atelier = Space(id: "one", name: "Atelier", folder: "/tmp")
    private let mobile = Space(id: "two", name: "Mobile", folder: "/tmp")

    private func source(sessions: [(String, String?)] = [], files: [String] = []) -> SearchSource {
        SearchSource(
            sessions: sessions.enumerated().map {
                .init(address: "t\($0.offset)", title: $0.element.0, program: $0.element.1, space: "Atelier")
            },
            spaces: [.init(space: atelier), .init(space: mobile), .init(space: nil)], files: FileIndex(files))
    }

    private func names(_ kind: SearchGroup.Kind, _ text: String, in source: SearchSource) -> [String] {
        source.groups(for: text).first { $0.id == kind }?.results.map(\.name) ?? []
    }

    @Test func aSessionIsFoundByItsTitleOrItsProgramAndTitlesThatStartWithTheTextComeFirst() {
        let source = source(sessions: [("Le réglage", "Codex"), ("Tests", "Claude Code"), ("Réglages", nil)])
        #expect(names(.sessions, "REGL", in: source) == ["Réglages", "Le réglage"])
        #expect(names(.sessions, "claude", in: source) == ["Tests"])
        #expect(names(.sessions, "nothing", in: source) == [])
    }

    @Test func aTicketIsFoundByItsNumberOrItsTitleInEverySpace() async throws {
        var source = source()
        try await FakeGitLab.with { server in
            let reader = try GitLabReader(project: server.project, token: server.token, session: server.session)
            let list = TicketList(try await reader.tickets(now: FakeGitLab.now), rules: FakeGitLab.rules)
            source.tickets = [mobile, atelier].map { ($0, list) }
        }
        func found(_ text: String) -> [SearchResult] {
            source.groups(for: text).first { $0.id == .tickets }?.results ?? []
        }
        #expect(found("#1842").map(\.id) == [.ticket(1842, space: "two"), .ticket(1842, space: "one")])
        #expect(found("1842").map(\.place) == ["Mobile", "Atelier"])
        #expect(found("DEDUIRE").map(\.name) == ["Déduire les frais de service", "Déduire les frais de service"])
        #expect(found("").isEmpty)
    }

    @Test func withoutATextOnlyTheSessionsAndTheSpacesShow() {
        let source = source(sessions: [("zsh", nil)], files: ["a.ts"])
        #expect(source.groups(for: "  ").map(\.id) == [.sessions, .spaces])
        #expect(names(.spaces, "", in: source) == ["Atelier", "Mobile", "Hors espace"])
        #expect(source.groups(for: "a.t").map(\.id) == [.files])
    }

    @Test func aKindShowsItsFirstResultsAndSaysHowManyThereAre() {
        let source = source(files: (10...30).map { "src/file\($0).ts" } + ["README.md"])
        let files = source.groups(for: "file")
        #expect(files.map(\.count) == [21])
        #expect(files.first?.results.map(\.name) == (10...15).map { "file\($0).ts" })
        #expect(files.first?.results.first?.place == "src")
        #expect(files.first?.results.first?.id == .file("src/file10.ts"))
    }
}

/// The search on a model without a core, with the made-up project.
@MainActor
@Suite struct SearchTests {
    private func eventually(_ what: Testing.Comment, _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !condition() {
            try #require(ContinuousClock.now < deadline, what)
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    @Test func whatThisMacKeptOfASpaceIsReadWithoutGitLab() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try await FakeGitLab.with { server in
            let files = GitLabFiles(folder: folder)
            @MainActor func open() throws -> SpaceTickets {
                SpaceTickets(
                    files: files, tokens: FakeTokens([server.host: try server.token]), session: server.session,
                    now: { FakeGitLab.now })
            }
            let first = try open()
            try await first.save(
                ProjectSettings(project: server.project, labels: FakeGitLab.rules), token: nil, for: "one")
            try await eventually("read") { first.entries["one"]?.reading == .done }

            // Pavonis opens again, and nothing answers.
            server.answers { _ in .status(500) }
            let again = try open()
            #expect(again.entries["one"]?.list == nil)
            await again.readKept()
            #expect(again.entries["one"]?.list?.rows == first.entries["one"]?.list?.rows)
            #expect(again.entries["one"]?.reading == .notYet, "the space is still to be read")
        }
    }
}
