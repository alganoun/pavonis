import AppKit
import Files
import Foundation
import Testing

@testable import Git
@testable import Pavonis

private func file(
    _ path: String, _ lines: [String], status: FileStatuses.Status = .modified, header: [String] = []
) -> ChangedFile {
    let patch = (["diff --git a/\(path) b/\(path)"] + header + lines).map { $0 + "\n" }.joined()
    return ChangedFile(path: path, oldPath: nil, status: status, added: 0, removed: 0, patch: Data(patch.utf8))
}

/// A row in one line: what it is, its two numbers, then its text.
private func drawn(_ diff: DiffText) -> [String] {
    let text = diff.string as NSString
    return diff.rows.enumerated().map { index, row in
        let line = text.substring(
            with: NSRange(location: diff.starts[index], length: diff.starts[index + 1] - diff.starts[index] - 1))
        let kind =
            switch row.kind {
            case .file: "file"
            case .hunk: "hunk"
            case .context: " "
            case .added: "+"
            case .removed: "-"
            case .note: "note"
            }
        return "\(kind)|\(row.old.map(String.init) ?? "")|\(row.new.map(String.init) ?? "")|\(line)"
    }
}

/// The pieces of the text that have a color, each with the row that holds it.
private func colored(_ diff: DiffText) -> [String] {
    diff.tokens.map { token in
        let text = (diff.string as NSString).substring(
            with: NSRange(location: token.range.lowerBound, length: token.range.count))
        return "\(diff.row(at: token.range.lowerBound)) \(token.kind) \(text)"
    }
}

@Suite struct DiffTextTests {
    @Test func theRowsOfAHunkHaveTheirNumbersAndNoSign() {
        let diff = DiffText([
            file("a.txt", ["@@ -8,3 +8,3 @@ func total()", " one", "-two", "+TWO", " three"])
        ])
        #expect(
            drawn(diff) == [
                "hunk|||@@ -8,3 +8,3 @@ func total()", " |8|8|one", "-|9||two", "+||9|TWO", " |10|10|three",
            ])
        #expect(diff.digits == 2)
        // What a selection of everything copies is the code, without the heading.
        #expect(diff.code(in: NSRange(location: 0, length: diff.string.utf16.count)) == "one\ntwo\nTWO\nthree\n")
        // From the middle of a line to the middle of another.
        let from = (diff.string as NSString).range(of: "wo\nTWO")
        #expect(diff.code(in: NSRange(location: from.location, length: from.length - 1)) == "wo\nTW")
    }

    @Test func whatHasNoLineToShowSaysWhy() {
        #expect(
            drawn(DiffText([file("a.png", ["Binary files a/a.png and b/a.png differ"])])) == [
                "note|||Fichier binaire"
            ])
        #expect(
            drawn(DiffText([file("run", ["old mode 100644", "new mode 100755"])])) == [
                "note|||Droits : 100644 → 100755"
            ])
        #expect(
            drawn(DiffText([file("b.txt", ["rename from a.txt", "rename to b.txt"], status: .renamed)])) == [
                "note|||Renommé, contenu identique"
            ])
        #expect(drawn(DiffText([file("e", ["new file mode 100644"], status: .added)])) == ["note|||Fichier vide"])
        #expect(
            drawn(DiffText([file("a", ["@@ -1 +1 @@", "-a", "+b", "\\ No newline at end of file"])])) == [
                "hunk|||@@ -1 +1 @@", "-|1||a", "+||1|b", "note|||Pas de saut de ligne à la fin",
            ])
    }

    @Test func whatWouldBreakALineIsShownInItsRow() {
        // The "\r" stays in the patch when the change is about it.
        let diff = DiffText([file("a.txt", ["@@ -1,2 +1,2 @@", "-a", " b\u{2028}c", "+a\r"])])
        #expect(drawn(diff) == ["hunk|||@@ -1,2 +1,2 @@", "-|1||a", " |2|1|b␤c", "+||2|a␍"])
    }

    @Test func severalFilesHaveTheirNamesAboveThem() {
        let one = file("src/a.txt", ["@@ -1 +1 @@", "-a", "+b"])
        let two = file("b.png", ["Binary files differ"])
        let diff = DiffText([one, two], headers: true)
        #expect(
            drawn(diff) == [
                "file|||src/a.txt", "hunk|||@@ -1 +1 @@", "-|1||a", "+||1|b", "file|||b.png", "note|||Fichier binaire",
            ])
        #expect(diff.rows[0].kind == .file(one))
        #expect(!drawn(DiffText([one])).contains { $0.hasPrefix("file") })
    }

    @Test func aLongDiffIsCutAndSaysSo() {
        let lines = (1...100).map { "+line \($0)" }
        let long = file("a.txt", ["@@ -0,0 +1,100 @@"] + lines, status: .added)
        let other = file("b.txt", ["@@ -0,0 +1 @@", "+b"], status: .added)
        let cut = drawn(DiffText([long], limit: 100))
        // Whole lines only, then how much of it that is.
        #expect(cut.dropFirst().first == "+||1|line 1" && cut.count > 3 && cut.count < 10)
        #expect(cut.last?.replacing(/\s/, with: " ") == "note|||Début du diff : 100 octets sur 937 octets")

        let both = drawn(DiffText([long, other, other], headers: true, limit: 100))
        #expect(both.last == "note|||2 fichiers de plus : choisis-les dans la liste")
        #expect(both.filter { $0.hasPrefix("file") } == ["file|||a.txt"])
        // Nothing is said of what is whole.
        #expect(drawn(DiffText([long, other], headers: true)).allSatisfy { !$0.hasPrefix("note") })
    }

    @Test func theCodeIsColoredSideBySide() {
        // The removed line is in a comment on the new side only, and a comment goes over several lines.
        let diff = DiffText([
            file(
                "a.ts",
                ["@@ -1,3 +1,4 @@", " /*", "-const a = 1;", "+const b = 2;", "+*/", " let c = 3;"])
        ])
        #expect(
            drawn(diff) == [
                "hunk|||@@ -1,3 +1,4 @@", " |1|1|/*", "-|2||const a = 1;", "+||2|const b = 2;", "+||3|*/",
                " |3|4|let c = 3;",
            ])
        // On the old side the comment never closes, so the removed line is in it. The context takes the new side.
        #expect(
            colored(diff) == [
                "1 comment /*", "2 comment const a = 1;", "3 comment const b = 2;", "4 comment */",
                "5 keyword let", "5 number 3",
            ])
        let code = DiffText([file("a.ts", ["@@ -1 +1 @@", "-const a = 1;", "+let a = \"x\";"])])
        #expect(colored(code) == ["1 keyword const", "1 number 1", "2 keyword let", "2 string \"x\""])
        #expect(DiffText([file("a.ts", ["@@ -1 +1 @@", "-const a = 1;"])], coloredLimit: 10).tokens.isEmpty)
    }
}

@MainActor
@Suite struct DiffViewTests {
    /// The tops that the view counts are those that TextKit lays out, whatever the letters.
    @Test func everyRowIsWhereItsHeightsSayItIs() throws {
        let lines = (1...1_000).map { number in
            switch number % 5 {
            case 0: "+\t\t\t\t\t\t\t\t\t\t\t\t\t\tdeep \(number)"
            case 1: "+🙂 漢字 ليل \(number) " + String(repeating: "long ", count: 80)
            case 2: "+"
            case 3: "+a\u{2029}b \(number)"
            default: "+const a\(number) = 1;"
            }
        }
        let diff = DiffText(
            [
                file("a.ts", ["@@ -0,0 +1,1000 @@"] + lines, status: .added),
                file("b.png", ["Binary files differ"]),
            ], headers: true)
        let view = DiffContainer()
        view.show(BranchReview.Diff(shown: .all, text: diff))
        let layout = try #require(view.text.layoutManager)
        #expect(diff.rows.count > 1_000 && view.tops.count == diff.rows.count + 1)
        var wrong: [String] = []
        for row in diff.rows.indices {
            let glyph = layout.glyphIndexForCharacter(at: diff.starts[row])
            let fragment = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let height = view.tops[row + 1] - view.tops[row]
            if abs(fragment.minY - view.tops[row]) > 0.5 || abs(fragment.height - height) > 0.5 {
                wrong.append("row \(row): \(fragment.minY) \(fragment.height), not \(view.tops[row]) \(height)")
            }
        }
        #expect(wrong.isEmpty, "\(wrong.prefix(3))")
    }
}
