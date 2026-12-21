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

    @Test func theFirstSpaceIsReadyToBeSaved() throws {
        let checked = try SpaceDraft.first.checked()
        #expect(checked.name == "Personnel" && checked.folder == NSHomeDirectory())
    }

    @Test func aChosenFolderGivesItsNameUntilOneIsTyped() {
        var draft = SpaceDraft.first
        draft.choose(folder: "/work/shop")
        #expect(draft.name == "shop" && draft.folder == "/work/shop")
        draft.choose(folder: "/work/blog")
        #expect(draft.name == "blog")
        draft.name = "Mine"
        draft.choose(folder: "/work/shop")
        #expect(draft.name == "Mine" && draft.folder == "/work/shop")

        var known = SpaceDraft(name: "Work", folder: "/work")
        known.choose(folder: "/work/shop")
        #expect(known.name == "Work", "the name of a space that exists")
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
