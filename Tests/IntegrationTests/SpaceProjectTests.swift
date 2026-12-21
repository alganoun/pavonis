import FakeGitLab
import Foundation
import GitLab
import HerdrCore
import Testing

@testable import Pavonis

/// The GitLab project of a space, on a real core and the fake server.
extension AppModelTests {
    @Test func aDeletedSpaceLeavesNoTicketsOnThisMac() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = GitLabFiles(folder: folder)
        try await FakeGitLab.with { server in
            let project = try server.project
            try files.save(ProjectSettings(project: project), of: "removedWhileClosed")
            let tickets = SpaceTickets(
                files: files, tokens: FakeTokens([server.host: try server.token]), session: server.session)
            try await TestCore.with { core in
                try await withModel(of: core, tickets: tickets) { model in
                    try await eventually("online") { isOnline(model) }
                    try await eventually("removed while closed") {
                        files.settings()["removedWhileClosed"] == nil && tickets.entries["removedWhileClosed"] == nil
                    }
                    let (gone, kept) = (Space(name: "Atelier", folder: "/tmp"), Space(name: "Docs", folder: "/tmp"))
                    try await model.editSpaces {
                        $0.add(gone); $0.add(kept)
                    }
                    for space in [gone, kept] {
                        try await tickets.save(ProjectSettings(project: project), token: nil, for: space.id)
                        try await eventually("read") { tickets.entries[space.id]?.reading == .done }
                    }
                    #expect(files.tickets(of: gone.id, in: project) != nil)

                    try await model.editSpaces { $0.remove(gone.id) }
                    try await eventually("forgotten") { files.tickets(of: gone.id, in: project) == nil }
                    #expect(Array(files.settings().keys) == [kept.id] && Array(tickets.entries.keys) == [kept.id])
                    #expect(files.tickets(of: kept.id, in: project) != nil)
                }
            }
        }
    }
}
