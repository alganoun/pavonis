import Foundation
import HerdrCore
import Testing

@testable import Git
@testable import Pavonis

/// A version of a file, told from the others by what it holds.
private func version(_ text: String, of path: String = "a.txt") -> ChangedFile {
    ChangedFile(path: path, oldPath: nil, status: .modified, added: 1, removed: 0, patch: Data(text.utf8))
}

@MainActor
@Suite struct ReadingMarksTests {
    private func withFolder(_ body: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "pavonis-reviews-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder)
    }

    private func read(_ file: ChangedFile, in root: String, of marks: ReadingMarks) {
        marks.mark(file.path, file.fingerprint, in: root)
    }

    @Test func aFileIsToReadThenReadThenToReadAgain() {
        let marks = ReadingMarks()
        let (one, two) = (version("one"), version("two"))
        #expect(marks.reading(of: one, in: "/web") == .toRead)
        read(one, in: "/web", of: marks)
        #expect(marks.reading(of: one, in: "/web") == .read)
        #expect(marks.reading(of: two, in: "/web") == .toReadAgain)
        #expect(marks.reading(of: version("one", of: "b.txt"), in: "/web") == .toRead)

        // Read in its new version, then back to the one before, as after a change of branch.
        read(two, in: "/web", of: marks)
        #expect(marks.reading(of: two, in: "/web") == .read)
        #expect(marks.reading(of: one, in: "/web") == .read)

        marks.unmark("a.txt", in: "/web")
        #expect(marks.reading(of: one, in: "/web") == .toRead)
        #expect(marks.reading(of: two, in: "/web") == .toRead)
    }

    @Test func whatIsReadInOneFolderIsNotInAnother() {
        let marks = ReadingMarks()
        read(version("one"), in: "/web", of: marks)
        #expect(marks.reading(of: version("one"), in: "/api") == .toRead)
    }

    @Test func itIsFoundAgainByTheNextOne() throws {
        try withFolder { folder in
            let marks = ReadingMarks(folder: folder)
            read(version("one"), in: "/web", of: marks)
            read(version("x", of: "src/b.txt"), in: "/web", of: marks)
            read(version("two"), in: "/api", of: marks)
            marks.unmark("src/b.txt", in: "/web")

            let next = ReadingMarks(folder: folder)
            next.load("/web")
            next.load("/api")
            #expect(next.reading(of: version("one"), in: "/web") == .read)
            #expect(next.reading(of: version("two"), in: "/web") == .toReadAgain)
            #expect(next.reading(of: version("x", of: "src/b.txt"), in: "/web") == .toRead)
            #expect(next.reading(of: version("two"), in: "/api") == .read)
        }
    }

    @Test func aFileThatCannotBeReadOrOfAnotherFolderIsNothingRead() throws {
        try withFolder { folder in
            func kept() throws -> [URL] {
                try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            }
            @MainActor func found(_ root: String) -> ReadingMarks.Reading {
                let marks = ReadingMarks(folder: folder)
                marks.load(root)
                return marks.reading(of: version("one"), in: root)
            }
            read(version("one"), in: "/web", of: ReadingMarks(folder: folder))
            let web = try #require(try kept().first)
            read(version("one"), in: "/api", of: ReadingMarks(folder: folder))
            let api = try #require(try kept().first { $0.lastPathComponent != web.lastPathComponent })

            try Data(contentsOf: web).write(to: api)
            #expect(found("/api") == .toRead && found("/web") == .read)
            try Data("{".utf8).write(to: web)
            #expect(found("/web") == .toRead)
            // And it is kept again.
            read(version("one"), in: "/web", of: ReadingMarks(folder: folder))
            #expect(found("/web") == .read)
        }
    }

    /// A check with a home folder or a core of its own must not change what the user finds again.
    @Test func eachHomeAndEachCoreHasItsFolder() {
        func path(_ home: String, _ session: String) -> String {
            ReadingMarks.folder(for: .named(session), ["HOME": home]).path
        }
        #expect(path("/tmp/one", "pavonis") == "/tmp/one/Library/Application Support/Pavonis/Reviews/pavonis")
        #expect(path("/tmp/one", "pavonis") != path("/tmp/two", "pavonis"))
        #expect(path("/tmp/one", "pavonis") != path("/tmp/one", "other"))
        #expect(
            ReviewGuides.folder(for: .named("pavonis"), ["HOME": "/tmp/one"]).path
                == "/tmp/one/Library/Application Support/Pavonis/Guides/pavonis")
    }
}
