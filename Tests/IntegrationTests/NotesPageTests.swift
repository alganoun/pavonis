import AppKit
import Foundation
import HerdrCore
import Testing

@testable import Pavonis

/// The notes on the changes, given to scripts that play the agents.
extension AppModelTests {
    /// An agent that keeps every byte it is typed, outside the folder that it works in.
    private struct Listener {
        let path = NSTemporaryDirectory() + "pavonis-typed-\(UUID().uuidString)"
        var typed: String { (try? String(contentsOfFile: path, encoding: .utf8)) ?? "" }

        /// It asks for pastes in one piece and draws its field, as Claude Code does. A key erases what is half typed there.
        func program(status: String = "idle", halfTyped: String = "") -> String {
            func field(_ text: String) -> String {
                "printf '\\033[2J\\033[H─────\\r\\n❯ \\r\\n─────\\033[2;3H\(text)'"
            }
            let erased = halfTyped.isEmpty ? "" : "\(field(halfTyped)); dd bs=1 count=1 > /dev/null 2>&1; "
            return "stty raw -echo; printf '\\033[?2004h\\033]7501;state=\(status)\\007'; \(erased)\(field("")); "
                + "exec cat > '\(path)'"
        }

        func remove() { try? FileManager.default.removeItem(atPath: path) }
    }

    private static let files = ["a.txt": "one\ntwo\nthree\n", "b.txt": "x\n"]

    private func change(_ folder: Folder) throws {
        try folder.write("one\n2\nthree\n", to: "a.txt")
        try folder.write("y\n", to: "b.txt")
    }

    /// Writes a note on the first row that says this, as a click on its « + » does.
    private func write(_ text: String, on line: String, in files: FilesWindow) async throws {
        let diff = try #require(files.diff)
        let shown = try #require(diff.diff?.text)
        diff.note(try #require(shown.rows.indices.first { shown.rows[$0].line != nil && shown.line(at: $0) == line }))
        try await files.expect("the keys in the card of \(line)") {
            (files.window.firstResponder as? NSTextView)?.isEditable == true
        }
        let field = try #require(files.window.firstResponder as? NSTextView)
        field.insertText(text, replacementRange: field.selectedRange())
        try await files.expect("the note on \(line)") { files.review.writing?.text == text }
    }

    @Test func threeNotesReachTheSessionOfThePageAsOneMessageAndOnlyWhenAsked() async throws {
        let (agent, other) = (Listener(), Listener())
        defer { for one in [agent, other] { one.remove() } }
        try await withFiles(Self.files, program: agent.program(), prepare: change) { files in
            // A second agent, in the same folder.
            _ = try await files.core.run("cd '\(files.folder.path)' && \(other.program())")
            try await files.openChanges()
            try await files.expectShown("a.txt")
            try await write("Pourquoi 2 ?", on: "2", in: files)
            // The letters that go through the files are only letters here.
            #expect(files.chosen == .file("a.txt"))
            try await write("Garde ce mot.", on: "two", in: files)
            files.review.closeNote()
            try await files.expect("the keys back in the diff") {
                files.window.firstResponder === files.diff?.text
            }
            #expect(files.diff?.noted.count == 2 && files.diff?.cardView == nil)
            try files.type("j")
            try await files.expectShown("b.txt")
            try await write("Et ici ?", on: "y", in: files)
            #expect(files.review.notesToSend.count == 3 && files.review.sending == .none)
            #expect(agent.typed.isEmpty)

            try await files.expect("an agent to write to") {
                files.model.canContinue(in: files.address) && files.model.host.hasEmptyPrompt
            }
            await files.model.continueReview(in: files.address)
            #expect(files.review.sending == .sent(3) && files.review.notes.isEmpty)
            try await files.expect("the message, not \(agent.typed)") { agent.typed.hasSuffix("\r") }
            let (typed, start, end) = (agent.typed, "\u{1b}[200~", "\u{1b}[201~")
            #expect(typed.hasPrefix(start) && typed.hasSuffix(end + "\r"))
            #expect(typed.components(separatedBy: start).count == 2)
            let places = ["1. a.txt, ligne supprimée 2", "Garde", "2. a.txt, ligne 2", "Pourquoi", "3. b.txt, ligne 1"]
                .map { typed.range(of: $0)?.lowerBound }
            #expect(!places.contains(nil) && places.compactMap(\.self) == places.compactMap(\.self).sorted())
            #expect(other.typed.isEmpty)
            #expect(files.model.page == .changes)
        }
    }

    @Test func aHalfTypedTextIsNeverSentWithTheNotesWhichStay() async throws {
        let agent = Listener()
        defer { agent.remove() }
        try await withFiles(Self.files, program: agent.program(halfTyped: "brou"), prepare: change) { files in
            try await files.openChanges()
            try await files.expectShown("a.txt")
            try await write("Non.", on: "2", in: files)
            try await files.expect("half typed") {
                files.model.canContinue(in: files.address) && files.screen.contains("❯ brou")
            }
            await files.model.continueReview(in: files.address)
            #expect(files.review.notes.map(\.text) == ["Non."] && agent.typed.isEmpty)
            try await files.expect("why") {
                spoken(in: files.window).joined().contains("le champ du terminal n’est pas vide")
            }

            try await files.core.hc("keys", files.address, "x")
            try await files.expect("the empty field") { files.model.host.hasEmptyPrompt }
            await files.model.continueReview(in: files.address)
            #expect(files.review.sending == .sent(1) && files.review.notes.isEmpty)
            try await files.expect("the notes alone, not \(agent.typed)") {
                agent.typed.hasPrefix("\u{1b}[200~Voici une note") && agent.typed.hasSuffix("\r")
            }
        }
    }

    @Test func anAgentThatWaitsForAnAnswerGetsNothingAndTheNotesStay() async throws {
        let agent = Listener()
        defer { agent.remove() }
        try await withFiles(Self.files, program: agent.program(status: "blocked"), prepare: change) { files in
            try await files.openChanges()
            try await files.expectShown("a.txt")
            try await write("Non.", on: "2", in: files)
            try await files.expect("an agent") { files.model.canContinue(in: files.address) }
            await files.model.continueReview(in: files.address)
            guard case .failed(.remote("blocked", _)) = files.review.sending else {
                Issue.record("\(files.review.sending)")
                return
            }
            #expect(files.review.notes.map(\.text) == ["Non."] && agent.typed.isEmpty)
        }
    }

    @Test func aShellNeverGetsNotesNorDoesACommitTakeAny() async throws {
        try await withFiles(
            Self.files,
            prepare: { folder in
                try await folder.git("checkout", "-q", "-b", "feat")
                try change(folder)
                try await folder.commit()
            }
        ) { files in
            try await files.openChanges()
            try await files.expectShown("a.txt")
            try await write("Non.", on: "2", in: files)
            #expect(!files.model.canContinue(in: files.address))
            await files.model.continueReview(in: files.address)
            #expect(files.review.sending == .none && files.review.notes.count == 1)
            files.review.closeNote()

            files.review.toggleAll()
            try await files.expect("the note among all the files") {
                files.review.diff?.shown == .all && files.diff?.noted.count == 1
            }
            let commit = try #require(files.review.changes?.commits.first)
            files.review.choose(.commit(commit.id))
            try await files.expect("the commit") { files.review.diff?.shown == .commit(commit.id) }
            files.diff?.note(2)
            #expect(files.review.writing == nil && files.diff?.noted.isEmpty == true)

            // The list leads back to the line.
            files.review.open(try #require(files.review.notes.first))
            try await files.expect("the card on its line") {
                files.review.diff?.shown == .file("a.txt") && files.diff?.card?.row != nil
            }
        }
    }

    @Test func aNoteBeingWrittenOutlivesAChangeOfItsLine() async throws {
        try await withFiles(Self.files, prepare: change) { files in
            try await files.openChanges()
            try await files.expectShown("a.txt")
            try await write("Pourquoi ?", on: "2", in: files)
            let card = try #require(files.diff?.cardView)
            try files.folder.write("zero\none\n2\nthree\n", to: "a.txt")
            try await files.expect("the card follows its line") {
                files.diff?.diff?.text.rows.contains { $0.new == 4 } == true
                    && files.diff?.card?.row.map { files.diff?.diff?.text.line(at: $0) } == "2"
            }
            try files.folder.write("one\nthree\n", to: "a.txt")
            try await files.expect("the card without a line") { files.diff?.card.map { $0.row == nil } == true }
            #expect(files.diff?.cardView === card && files.review.notes.map(\.text) == ["Pourquoi ?"])
        }
    }

    @Test func notesBeingSentAreSentOnceAndDoNotComeBack() async throws {
        let notes = ReviewNotes()
        try await withFiles(Self.files, notes: notes, prepare: change) { files in
            try await files.openChanges()
            try await files.expectShown("a.txt")
            try await write("Une fois.", on: "2", in: files)
            let note = try #require(files.review.notes.first)
            let other = BranchReview(notes: notes)
            let following = Task { await other.follow(folder: files.folder.path) { files.folder.environment } }
            defer { following.cancel() }
            try await files.expect("the other session has the note") { other.notesToSend == [note] }

            var messages = 0
            await files.review.sendNotes { _ in
                messages += 1
                #expect(other.notesToSend.isEmpty)
                await other.sendNotes { _ in messages += 1 }
                // Opened again before it arrived.
                files.review.open(note)
                #expect(files.review.writing == note)
            }
            #expect(messages == 1 && files.review.sending == .sent(1) && files.review.writing == nil)
            files.review.type("Encore")
            #expect(files.review.notes.isEmpty)
            try await files.expect("no card") { files.diff?.cardView == nil }

            // What the other session wrote is not lost by a card that was open here.
            try await write("Un", on: "2", in: files)
            other.open(try #require(other.notes.first))
            other.type("Un et deux")
            #expect(files.review.writing?.text == "Un et deux")
        }
    }

    @Test func theKeyNWritesOnTheFirstChangeInSight() async throws {
        try await withFiles(Self.files, prepare: change) { files in
            try await files.openChanges()
            try await files.expectShown("a.txt")
            files.window.makeFirstResponder(files.diff?.text)
            try files.type("n")
            try await files.expect("the card on the removed line") {
                files.review.writing?.code == "two" && files.diff?.cardView != nil
            }
        }
    }
}
