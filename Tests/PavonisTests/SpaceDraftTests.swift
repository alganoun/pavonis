import Foundation
import Testing

@testable import Pavonis

@Suite struct SpaceDraftTests {
    @Test func startsInTheHomeFolder() throws {
        #expect(SpaceDraft().folder == "~")
        #expect(try SpaceDraft(name: "Work").checked().folder == NSHomeDirectory())
    }

    @Test func trimsTheNameAndExpandsTheTilde() throws {
        var draft = SpaceDraft(name: "  Work \n")
        draft.folder = "~/"
        let checked = try draft.checked()
        #expect(checked.name == "Work")
        #expect(checked.folder == NSHomeDirectory())
    }

    @Test func needsAName() {
        #expect(throws: SpaceDraft.Problem.noName) { try SpaceDraft(name: " \t").checked() }
    }

    @Test func needsAFolderThatExists() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString)")
        try Data().write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        for path in ["/no/such/folder", file.path, "relative", ""] {
            var draft = SpaceDraft(name: "Work")
            draft.folder = path
            #expect(throws: SpaceDraft.Problem.notAFolder, "\(path)") { try draft.checked() }
        }
    }
}
