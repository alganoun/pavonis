import Files
import Foundation
import Git
import Testing

@testable import Pavonis

@Suite struct FileRowsTests {
    private func file(_ name: String) -> FolderEntry { FolderEntry(name: name, isFolder: false) }
    private func folder(_ name: String) -> FolderEntry { FolderEntry(name: name, isFolder: true) }

    private func statuses(_ files: [String: FileStatuses.Status], ignored: Set<String> = []) -> FileStatuses {
        FileStatuses(top: "/web", gitDirectory: "/web/.git", files: files, ignored: ignored)
    }

    /// A row in one line: its depth as spaces, then what is drawn of it.
    private func drawn(_ rows: [FileRow]) -> [String] {
        rows.map { row in
            var line = String(repeating: " ", count: row.depth) + row.name
            if row.isFolder { line += row.isOpen ? "/ open" : "/" }
            if let mark = row.mark { line += " \(mark)" }
            if row.holdsChanges, !row.isOpen { line += " •" }
            if row.isIgnored { line += " ignored" }
            return line
        }
    }

    private var listings: [String: [FolderEntry]] {
        [
            "": [folder("build"), folder("src"), folder("tests"), file("README.md")],
            "build": [file("app.js")],
            "src": [folder("payments"), file("a.ts"), file("c.ts")],
            "src/payments": [file("refund.ts")],
        ]
    }

    @Test func foldersThatAreNotOpenHideWhatTheyHold() {
        let rows = FileTree.rows(listings: listings, statuses: nil, open: ["src/payments"])
        #expect(drawn(rows) == ["build/", "src/", "tests/", "README.md"])
    }

    @Test func rowsComeInOrderWithTheirDepthAndTheirMarks() {
        let rows = FileTree.rows(
            listings: listings,
            statuses: statuses(
                ["src/payments/refund.ts": .modified, "tests/new.ts": .untracked], ignored: ["build"]),
            open: ["build", "src"])
        #expect(
            drawn(rows) == [
                "build/ open ignored", " app.js ignored", "src/ open", " payments/ •", " a.ts", " c.ts", "tests/ •",
                "README.md",
            ])
    }

    @Test func aDeletedFileStaysInItsFolderEvenWhenTheFolderIsGone() {
        let changes = statuses([
            "src/b.ts": .deleted, "src/old/deep/gone.ts": .deleted, "zoo/last.ts": .deleted, "AUTHORS": .deleted,
        ])
        let rows = FileTree.rows(listings: listings, statuses: changes, open: ["src", "src/old", "src/old/deep"])
        #expect(
            drawn(rows) == [
                "build/", "src/ open", " old/ open", "  deep/ open", "   gone.ts deleted", " payments/", " a.ts",
                " b.ts deleted", " c.ts", "tests/", "zoo/ •", "AUTHORS deleted", "README.md",
            ])
    }

    @Test func aSearchPutsFirstTheNamesThatStartWithTheText() {
        let index = FileIndex([
            "src/unrefund.ts", "tests/refund.spec.ts", "src/payments/Refund.ts", "refunds/a.ts", "docs/réf.md",
        ])
        #expect(
            index.matches("REF") == [
                "docs/réf.md", "src/payments/Refund.ts", "tests/refund.spec.ts", "src/unrefund.ts",
            ])
        #expect(index.matches("payments/ref") == ["src/payments/Refund.ts"])
        #expect(index.matches("refunds/") == ["refunds/a.ts"])
        #expect(index.matches("réfund") == index.matches("refund"))
        #expect(index.matches("nothing") == [])
        #expect(index.matches("") == [])
    }
}

@Suite struct FileWordsTests {
    @Test func thePageSaysWhyAFileIsNotShown() {
        #expect(FileProblem.gone.words == "Ce fichier a été supprimé.")
        // French puts a space that does not break before the unit.
        #expect(
            FileProblem.notText(size: 14_000_000).words.replacing(/\s/, with: " ")
                == "Ce fichier n’est pas du texte (14 Mo).")
        #expect(
            FileProblem.refused(String(cString: strerror(EACCES))).words == "Tu n’as pas le droit de lire ce fichier.")
        #expect(
            FileProblem.refused("Input/output error").words == "Ce fichier ne peut pas être lu (Input/output error).")
    }
}

@Suite struct FileTextTests {
    private func change(_ old: String, _ new: String) -> (replaced: String, by: String) {
        let change = TextChange(from: old, to: new)
        return (
            (old as NSString).substring(with: change.oldRange), (new as NSString).substring(with: change.newRange)
        )
    }

    @Test func onlyTheLinesThatDifferAreReplaced() {
        #expect(change("a\nb\nc\n", "a\nB\nc\n") == ("b\n", "B\n"))
        #expect(change("a\nc\n", "a\nb\nc\n") == ("", "b\n"))
        #expect(change("a\nb\nc\n", "a\nc\n") == ("b\n", ""))
        #expect(change("a\nb", "a\nb\nc") == ("b", "b\nc"))
        #expect(change("", "a\n") == ("", "a\n"))
        #expect(change("a\n", "") == ("a\n", ""))
        // Whole characters, also those of two units.
        #expect(change("🙂\n", "🙃\n") == ("🙂\n", "🙃\n"))
    }

    @Test func aLineStaysTheSameWhenOthersComeAboveIt() {
        // The new lines look like the one that stays.
        let change = TextChange(from: "a\nfoo\nlast\n", to: "a\nfoo1\nfoo\nlast\n")
        #expect(change.line(0) == 0)
        #expect(change.line(1) == 2)
        #expect(change.line(2) == 3)
        let shorter = TextChange(from: "a\nb\nc\nd\n", to: "d\n")
        #expect(shorter.line(3) == 0)
        #expect(shorter.line(1) == 0)
    }

    @Test func aSelectionStaysUnlessItsTextChanged() {
        let change = TextChange(from: "one\ntwo\nthree\n", to: "zero\none\ntwo\nTHREE\n")
        #expect(change.selection(NSRange(location: 4, length: 3)) == NSRange(location: 9, length: 3))
        #expect(change.selection(NSRange(location: 8, length: 5)) == nil)
        #expect(change.selection(NSRange(location: 4, length: 0)) == nil)
    }

    /// The colors after a change are those of the whole new text.
    @Test func theColorsChangeAsFarAsTheChangeReaches() {
        let language = Language.of(path: "a.ts")
        func tokens(_ text: String) -> [Token] { language?.tokens(in: text) ?? [] }
        let old = "const a = 1;\nconst b = 2;\nconst c = 3;\n"
        let edited = "const a = 1;\nconst bee = 22;\nconst c = 3;\n"
        let small = TextChange(from: old, to: edited).colors(from: tokens(old), to: tokens(edited))
        #expect(small.range.location <= 13 && NSMaxRange(small.range) < (edited as NSString).length - 3)
        #expect(small.tokens.map(\.kind) == [.keyword, .number])

        // A comment that opens takes the colors of all that follows.
        let opened = "const a = 1;\n/*\nconst b = 2;\nconst c = 3;\n"
        let all = TextChange(from: old, to: opened).colors(from: tokens(old), to: tokens(opened))
        #expect(NSMaxRange(all.range) == (opened as NSString).length)
        #expect(all.tokens.map(\.kind).last == .comment)
    }
}

@Suite struct FileChangesTests {
    private let statuses = FileStatuses(
        top: "/web", gitDirectory: "/git/web", files: [:], ignored: ["build", "src/a.log"])

    private func changes(
        _ paths: String..., git: Bool = true, open: Set<String> = ["", "src"], file: String? = "src/a.ts"
    ) -> FileChanges {
        FileChanges(
            paths, root: "/web", gitDirectory: git ? "/git/web" : nil, statuses: git ? statuses : nil, open: open,
            file: file)
    }

    @Test func ofTheGitDirectoryOnlyThreeFilesCount() {
        for name in ["index", "HEAD", "logs/HEAD"] { #expect(changes("/git/web/\(name)") == FileChanges(git: true)) }
        #expect(changes("/git/web/index.lock", "/git/web/objects/ab/cd", "/git/web/refs/heads/main").isEmpty)
        #expect(changes("/web/sub/.git/index").isEmpty)
    }

    @Test func aFileThatChangedIsReadAgainWhereItIsSeen() {
        #expect(changes("/web/src/a.ts") == FileChanges(folders: ["src"], file: true, git: true))
        #expect(changes("/web/src/b.ts") == FileChanges(folders: ["src"], git: true))
        // In a closed folder, only git may say something new.
        #expect(changes("/web/lib/x.ts") == FileChanges(git: true))
        #expect(changes("/elsewhere/x").isEmpty)
    }

    @Test func whatGitIgnoresCountsOnlyWhereItIsSeen() {
        #expect(changes("/web/build/deep/x.o", "/web/build/y.o").isEmpty)
        #expect(changes("/web/build/y.o", open: ["", "build"]) == FileChanges(folders: ["build"]))
        #expect(changes("/web/src/a.log") == FileChanges(folders: ["src"]))
        #expect(changes("/web/build/out", file: "build/out") == FileChanges(file: true))
    }

    @Test func withoutGitOnlyWhatIsOpenCounts() {
        #expect(changes("/web/lib/deep/x", git: false).isEmpty)
        #expect(changes("/web/src/b.ts", git: false) == FileChanges(folders: ["src"]))
        #expect(changes("/web/top", git: false) == FileChanges(folders: [""]))
    }

    @Test func theRootOfTheDiskIsOneToo() {
        let changes = FileChanges(["/top"], root: "/", gitDirectory: nil, statuses: nil, open: [""], file: nil)
        #expect(changes == FileChanges(folders: [""]))
    }

    @Test func aFolderThatComesOrGoesTakesWhatItHolds() {
        #expect(changes("/web/src") == FileChanges(folders: ["", "src"], file: true, git: true))
        // macOS lost count.
        #expect(changes("/web", "/web/x") == FileChanges(folders: ["", "src"], file: true, git: true))
    }
}
