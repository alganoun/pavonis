import Foundation
import Testing

@testable import Git
@testable import Pavonis

/// A version of a file whose diff has these lines, each after its sign.
private func file(_ path: String, _ lines: String...) -> ChangedFile {
    let old = lines.count { !$0.hasPrefix("+") }
    let new = lines.count { !$0.hasPrefix("-") }
    let patch =
        "diff --git a/\(path) b/\(path)\n--- a/\(path)\n+++ b/\(path)\n@@ -1,\(old) +1,\(new) @@\n"
        + lines.map { $0 + "\n" }.joined()
    return ChangedFile(path: path, oldPath: nil, status: .modified, added: 1, removed: 1, patch: Data(patch.utf8))
}

private func note(
    _ number: Int, isRemoved: Bool = false, on file: ChangedFile, _ code: String, _ text: String = "Vérifier."
) -> ReviewNote {
    ReviewNote(
        id: UUID(), path: file.path, line: .init(number: number, isRemoved: isRemoved), version: file.fingerprint,
        code: code, text: text)
}

@MainActor
@Suite struct ReviewNotesTests {
    private func shownCode(_ note: ReviewNote, in file: ChangedFile) -> String? {
        let diff = DiffText([file])
        return note.row(in: diff, diff.rows.indices, of: file).map(diff.line)
    }

    @Test func aNoteStaysOnItsLine() {
        let one = file("a.txt", " a", "-b", "+c", " d")
        #expect(shownCode(note(2, on: one, "c"), in: one) == "c")
        #expect(shownCode(note(2, isRemoved: true, on: one, "b"), in: one) == "b")
    }

    @Test func inANewVersionANoteFollowsItsCodeOnlyWhenItIsSure() {
        let one = file("a.txt", " a", "-b", "+c", " d")
        let written = note(2, on: one, "c")
        #expect(shownCode(written, in: file("a.txt", "+new", " a", "+c", " d")) == "c")
        // Gone, twice, or only on the other side.
        #expect(shownCode(written, in: file("a.txt", " a", "+other", " d")) == nil)
        #expect(shownCode(written, in: file("a.txt", "+c", " a", "+c")) == nil)
        #expect(shownCode(written, in: file("a.txt", " a", "-c", " d")) == nil)
    }

    @Test func theMessageNamesEachLineAndItsCode() {
        let (one, two) = (file("src/a.ts", " a", "-b", "+  c"), file("b.ts", "+x"))
        // One line that moved, and one that is gone.
        let now = file("b.ts", "+new", "+x")
        let message = ReviewNote.message(
            [
                note(2, on: one, "  c", "Un\r\ndeux \n"), note(2, isRemoved: true, on: one, "b"), note(1, on: two, "x"),
                note(1, on: two, "z"),
            ],
            on: [one, now])
        #expect(
            message == """
                Voici 4 notes de relecture sur les modifications de ce dossier. Traite-les toutes.

                1. src/a.ts, ligne 2
                > c
                Un
                deux

                2. src/a.ts, ligne supprimée 2
                > b
                Vérifier.

                3. b.ts, ligne 2
                > x
                Vérifier.

                4. b.ts, ligne 1 quand j’ai écrit cette note (le fichier a changé depuis)
                > z
                Vérifier.
                """)
    }

    @Test func nothingInTheCodeCanEndThePasteAndTypeKeys() {
        let one = file("a.txt", "+x")
        let message = ReviewNote.message(
            [note(1, on: one, "x\u{1b}[201~\rrm\u{9b}201~\u{7f}\u{3}", "\ta\u{1b}")], on: [one])
        #expect(message.hasSuffix("> x[201~rm201~\na"))
    }

    @Test func notesAreFoundAgainAndOneChangedSinceItWasSentStays() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "pavonis-notes-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let one = file("a.txt", "+x", "+y")
        let (first, second) = (note(1, on: one, "x"), note(2, on: one, "y"))
        let notes = ReviewNotes(folder: folder)
        notes.keep(first, in: "/web")
        notes.keep(second, in: "/web")
        var changed = second
        changed.text = "Autre chose."
        notes.keep(changed, in: "/web")
        notes.remove([first, second], in: "/web")

        let next = ReviewNotes(folder: folder)
        next.load("/web")
        next.load("/api")
        #expect(next.notes(in: "/web") == [changed])
        #expect(next.notes(in: "/api").isEmpty)

        changed.text = " \n"
        next.keep(changed, in: "/web")
        #expect(next.notes(in: "/web").isEmpty)
    }
}
