import Foundation
import HerdrCore
import Testing

@testable import Pavonis

/// The session that was there, in each space, after another space or after the app was opened again.
extension AppModelTests {
    /// A file that the app has not made yet, in a folder it has not made either.
    private func withLastFile(_ body: (URL) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try await body(folder.appending(path: "Last shown/core.json"))
    }

    /// The spaces A and B, with two sessions each.
    private func twoSpaces(_ core: TestCore) async throws -> (a: [String], b: [String]) {
        var list = SpaceList()
        for id in ["A", "B"] { list.add(Space(id: id, name: id, folder: "/tmp")) }
        try await core.writeDocument(SpaceList.documentName, list)
        func pair(in space: String) async throws -> [String] {
            var addresses: [String] = []
            for _ in 1...2 {
                let address = try await core.run("sleep 600", kept: true)
                try await core.place(address, in: space)
                addresses.append(address)
            }
            return addresses
        }
        return (try await pair(in: "A"), try await pair(in: "B"))
    }

    /// Shows the second session of A, then the second one of B, and quits.
    private func leave(_ core: TestCore, _ file: URL, _ a: [String], _ b: [String]) async throws {
        try await withModel(of: core, lastFile: file) { model in
            try await show(a[1], in: model)
            try await show(b[1], in: model)
        }
    }

    @Test func eachSpaceComesBackToItsLastSession() async throws {
        try await TestCore.with { core in
            let (a, b) = try await twoSpaces(core)
            try await withModel(of: core) { model in
                try await show(a[1], in: model)
                try await startTyping(in: model)
                model.show(section: "B")
                #expect(model.selection == b[0], "never shown: its first one")
                model.show(section: "A")
                #expect(model.selection == a[1])
                try await eventually("ready to type in") { model.host.takesKeys }
            }
        }
    }

    @Test func openingTheAppAgainShowsTheSameSessions() async throws {
        try await TestCore.with { core in
            let (a, b) = try await twoSpaces(core)
            try await withLastFile { file in
                try await leave(core, file, a, b)
                // The core also restarts, which gives another process to each session.
                try await core.stop()
                try await core.start()
                try await withModel(of: core, lastFile: file) { model in
                    try await eventually("its screen") { model.host.phase == .live }
                    #expect(model.currentSpace?.id == "B" && model.selection == b[1])
                    try await eventually("ready to type in") { model.host.takesKeys }
                    model.show(section: "A")
                    #expect(model.selection == a[1])
                }
            }
        }
    }

    @Test func aSessionRemovedMeanwhileLeavesItsSpaceWithNothingShown() async throws {
        try await TestCore.with { core in
            let (a, b) = try await twoSpaces(core)
            try await withLastFile { file in
                try await leave(core, file, a, b)
                try await core.hc("kill", b[1])
                try await core.hc("rm", b[1])
                try await withModel(of: core, lastFile: file) { model in
                    try await eventually("online") { isOnline(model) }
                    #expect(model.currentSpace?.id == "B" && model.current?.sessions == [b[0]])
                    #expect(model.selection == nil && model.host.phase == .empty && view(of: model) == nil)

                    model.show(section: "A")
                    #expect(model.selection == a[1])
                    model.show(section: "B")
                    #expect(model.selection == nil, "still not the other one")
                }
            }
        }
    }

    @Test func aSessionMovedMeanwhileIsNotShownInItsOldSpace() async throws {
        try await TestCore.with { core in
            let (a, b) = try await twoSpaces(core)
            try await withLastFile { file in
                try await leave(core, file, a, b)
                try await core.place(b[1], in: "A")
                try await withModel(of: core, lastFile: file) { model in
                    try await eventually("online") { isOnline(model) }
                    #expect(model.currentSpace?.id == "B" && model.selection == nil)
                }
            }
        }
    }

    @Test func aSpaceDeletedMeanwhileGivesWayToTheFirstOne() async throws {
        try await TestCore.with { core in
            let (a, b) = try await twoSpaces(core)
            try await withLastFile { file in
                try await leave(core, file, a, b)
                try await withModel(of: core) { model in
                    try await eventually("online") { isOnline(model) }
                    try await model.editSpaces { $0.remove("B") }
                }
                try await withModel(of: core, lastFile: file) { model in
                    try await eventually("online") { isOnline(model) }
                    #expect(model.currentSpace?.id == "A" && model.selection == a[1])
                }
            }
        }
    }

    /// Core never gives an address twice, unless its files were deleted.
    @Test func anotherSessionAtTheSameAddressIsNotShown() async throws {
        try await TestCore.with { core in
            try await withLastFile { file in
                let first = try await core.run("sleep 600")
                try await withModel(of: core, lastFile: file) { try await show(first, in: $0) }
                try await core.stop()
                try FileManager.default.removeItem(
                    atPath: (core.endpoint.socketPath as NSString).deletingLastPathComponent)
                try await core.start()
                #expect(try await core.run("sleep 600") == first)
                try await withModel(of: core, lastFile: file) { model in
                    try await eventually("online") { isOnline(model) }
                    #expect(model.items[first] != nil && model.selection == nil)
                }
            }
        }
    }

    @Test func aDamagedFileIsForgottenAndReplaced() async throws {
        try await TestCore.with { core in
            let (_, b) = try await twoSpaces(core)
            try await withLastFile { file in
                try FileManager.default.createDirectory(
                    at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data("{\"sess".utf8).write(to: file)
                try await withModel(of: core, lastFile: file) { model in
                    try await eventually("online") { isOnline(model) }
                    #expect(model.currentSpace?.id == "A" && model.selection == nil)
                    try await show(b[0], in: model)
                }
                try await withModel(of: core, lastFile: file) { model in
                    try await eventually("online") { isOnline(model) }
                    #expect(model.selection == b[0])
                }
            }
        }
    }
}
