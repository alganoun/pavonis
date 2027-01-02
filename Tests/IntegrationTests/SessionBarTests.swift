import Foundation
import Testing

@testable import Pavonis

/// What the header and the footer of the shown session need from the model.
extension AppModelTests {
    /// A folder on a branch, with what git needs to say so.
    private func makeFolder(on branch: String, in parent: URL) throws -> URL {
        let folder = parent.appending(path: branch)
        try FileManager.default.createDirectory(
            at: folder.appending(path: ".git"), withIntermediateDirectories: true)
        try "ref: refs/heads/\(branch)\n".write(
            to: folder.appending(path: ".git/HEAD"), atomically: true, encoding: .utf8)
        return folder
    }

    @Test func theBranchFollowsTheFolderOfTheShownSession() async throws {
        let parent = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: parent) }
        let (one, two) = (try makeFolder(on: "one", in: parent), try makeFolder(on: "two", in: parent))
        try await TestCore.with { core in
            let moving = try await core.run("cd '\(one.path)'; read line; cd '\(two.path)'; read line; cd /; read line")
            let outside = try await core.run("cd /; read line")
            try await withModel(of: core) { model in
                try await show(moving, in: model)
                try await eventually("its branch") { model.branch == "one" }
                try "ref: refs/heads/new\n".write(
                    to: one.appending(path: ".git/HEAD"), atomically: true, encoding: .utf8)
                try await eventually("the new branch") { model.branch == "new" }
                try await core.hc("send", moving, "go")
                try await eventually("the branch of the other folder") { model.branch == "two" }
                try await show(outside, in: model)
                #expect(model.branch == nil)
                try await show(moving, in: model)
                try await eventually("its branch again") { model.branch == "two" }
                try await core.hc("send", moving, "go")
                try await eventually("no branch outside git") { model.branch == nil }
            }
        }
    }

    @Test func writingFromTheMenuShowsTheSessionToTypeInIt() async throws {
        try await TestCore.with { core in
            let shown = try await core.run("read line")
            let other = try await core.run("read line")
            try await withModel(of: core) { model in
                try await show(shown, in: model)
                try await stopTyping(in: model)
                #expect(!model.isWriting(in: shown))
                model.write(in: other)
                try await eventually("keys go to the other one") { model.host.takesKeys }
                #expect(model.selection == other && model.isWriting(in: other) && !model.isWriting(in: shown))
                model.setAccess(.watching)
                #expect(!model.isWriting(in: other))
                try await eventually("it can be written in again") { model.canWrite(in: other) }
                model.write(in: other)
                try await eventually("keys go to it again") { model.host.takesKeys }
                #expect(model.selection == other)
            }
        }
    }

    @Test func anEndedSessionCannotBeWrittenIn() async throws {
        try await TestCore.with { core in
            let ended = try await core.run("exit 0")
            try await withModel(of: core) { model in
                try await eventually("its end") { model.items[ended]?.isLive == false }
                model.write(in: ended)
                #expect(model.selection == nil && !model.canWrite(in: ended))
            }
        }
    }
}
