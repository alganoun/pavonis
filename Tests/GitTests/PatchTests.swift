import Foundation
import Testing

@testable import Git

/// What git writes, given as it writes it.
@Suite struct PatchTests {
    private func patch(_ diff: String, limit: Int = .max) -> Patch {
        Patch(parsing: Data(diff.utf8), limit: limit)
    }

    private func texts(_ patch: Patch) -> [String] { patch.hunks.flatMap(\.lines).map(\.text) }

    private let header = "diff --git a/f b/f\nindex 1..2 100644\n--- a/f\n+++ b/f\n"

    @Test func numbersEachLine() {
        let patch = patch(
            header + "@@ -3,3 +3,3 @@ func a() {\n same\n--- a/x\n+++ b/x\n\n\\ No newline at end of file\n")
        #expect(patch.hunks.map(\.heading) == ["@@ -3,3 +3,3 @@ func a() {"])
        #expect(texts(patch) == ["same", "-- a/x", "++ b/x", "", "No newline at end of file"])
        #expect(patch.hunks.flatMap(\.lines).map(\.kind) == [.context, .removed, .added, .context, .noNewline])
        #expect(patch.hunks.flatMap(\.lines).map(\.old) == [3, 4, nil, 5, nil])
        #expect(patch.hunks.flatMap(\.lines).map(\.new) == [3, nil, 4, 5, nil])
    }

    @Test func dropsTheReturnOfLineEndsUnlessTheChangeIsAboutIt() {
        let same = patch(header + "@@ -1,2 +1,2 @@\n kept\r\n-old\r\n+new\r\n")
        #expect(texts(same) == ["kept", "old", "new"])
        let changed = patch(header + "@@ -1,2 +1,2 @@\n kept\r\n-line\r\n+line\n")
        #expect(texts(changed) == ["kept\r", "line\r", "line"])
    }

    @Test func readsWhatIsNotUTF8AsAFileIsRead() {
        let bytes = Data((header + "@@ -1 +1 @@\n-caf").utf8) + [0xE9, 10] + Data("+café\n".utf8)
        // All of the section is read one way, so a line in UTF-8 is read as Windows-1252 too.
        #expect(texts(Patch(parsing: bytes, limit: .max)) == ["café", "cafÃ©"])
    }

    @Test func cutsAfterAWholeLine() {
        let diff = header + "@@ -0,0 +1,3 @@\n+one\n+two\n+three\n"
        let whole = patch(diff, limit: diff.utf8.count)
        #expect(whole.isWhole)
        #expect(texts(whole) == ["one", "two", "three"])
        let cut = patch(diff, limit: diff.utf8.count - 2)
        #expect(!cut.isWhole)
        #expect(texts(cut) == ["one", "two"])
        let none = patch(diff, limit: 10)
        #expect(!none.isWhole)
        #expect(none.hunks.isEmpty)
    }

    @Test func saysWhatIsBinaryAndWhichModeChanged() {
        let binary = patch("diff --git a/f b/f\nindex 1..2 100644\nBinary files a/f and b/f differ\n")
        #expect(binary.isBinary)
        #expect(binary.hunks.isEmpty)
        #expect(binary.modes == nil)
        let mode = patch("diff --git a/f b/f\nold mode 100644\nnew mode 100755\n")
        #expect(mode.modes == Patch.Modes(old: "100644", new: "100755"))
        #expect(!mode.isBinary)
        #expect(patch("diff --git a/f b/f\nnew file mode 100644\nindex 0..1\n").modes == nil)
    }
}
