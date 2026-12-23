import AppKit
import Foundation
import HerdrCore
import Testing

@testable import Pavonis

/// The guide of a file, written by scripts that play the agents: no real one is ever started.
extension AppModelTests {
    /// A home folder whose PATH holds only these scripts.
    private struct Agents {
        let home = "/private" + NSTemporaryDirectory() + "pavonis-guide-\(UUID().uuidString.prefix(8))"
        var shell: LoginShell { LoginShell(path: "/bin/sh", from: ["HOME": home]) }
        var kept: URL { URL(filePath: home + "/Guides") }

        /// Each keeps what it was asked and where it was, waits for `go`, then says what is in `answer` or fails.
        private static let script = """
            #!/bin/sh
            if [ "$1" = mcp ]; then echo '[{"name":"demo"}]'; exit 0; fi
            { pwd; ls; } > "$HOME/$(basename "$0").place"
            printf '%s\\n' "$@" > "$HOME/$(basename "$0").arguments"
            cat > "$HOME/$(basename "$0").asked"
            while [ ! -e "$HOME/go" ]; do sleep 0.05; done
            cat "$HOME/$(basename "$0").answer" 2>/dev/null || { echo 'ERROR: usage limit reached' >&2; exit 1; }
            """

        func make() throws {
            let files = FileManager.default
            try files.createDirectory(atPath: home + "/bin", withIntermediateDirectories: true)
            let settings = "export PATH=\"$HOME/bin:/usr/bin:/bin\" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1\n"
            try write(settings, to: ".profile")
            for name in ["claude", "codex"] {
                try write(Self.script, to: "bin/\(name)")
                try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: home + "/bin/\(name)")
            }
        }

        func write(_ text: String, to file: String) throws {
            try text.write(toFile: "\(home)/\(file)", atomically: true, encoding: .utf8)
        }

        func read(_ file: String) throws -> String { try String(contentsOfFile: "\(home)/\(file)", encoding: .utf8) }
        func exists(_ file: String) -> Bool { FileManager.default.fileExists(atPath: "\(home)/\(file)") }

        static func answer(_ title: String, line: String) -> String {
            "{\"title\":\"\(title)\",\"why\":\"Pour le support.\",\"changes\":\"Il change.\",\"example\":null,"
                + "\"points\":[{\"line\":\"\(line)\",\"text\":\"Vérifier.\"}],\"ticket\":null}"
        }
    }

    private func withAgents(_ body: (Agents) async throws -> Void) async throws {
        let agents = Agents()
        defer { try? FileManager.default.removeItem(atPath: agents.home) }
        try agents.make()
        // Else a real agent of this Mac could be started.
        let path = await agents.shell.variables()["PATH"]
        try #require(path == "\(agents.home)/bin:/usr/bin:/bin")
        try await body(agents)
    }

    private static func long(_ changed: Int) -> String {
        (1...300).map { $0 == changed ? "changed\n" : "line \($0)\n" }.joined()
    }

    @Test func aGuideIsWrittenWhenAskedLeadsToItsLineAndNeverSpeaksOfAnotherVersion() async throws {
        try await withAgents { agents in
            try await withFiles(
                ["b.txt": "x\n"], shell: agents.shell, guides: ReviewGuides(folder: agents.kept),
                prepare: { try $0.write(Self.long(280), to: "a.txt") }
            ) { files in
                try await files.openChanges()
                try await files.expectShown("a.txt")
                let review = files.review
                // Opening the page, and its tab, starts nothing.
                #expect(review.tab == .files)
                review.open(.guide)
                try await files.expect("the agents") { files.model.installedAgents == [.claudeCode, .codex] }
                #expect(review.guide == nil && review.guideWriter == nil && !agents.exists("claude.asked"))

                try agents.write(
                    "{\"is_error\":false,\"structured_output\":\(Agents.answer("Un", line: "L280"))}",
                    to: "claude.answer")
                review.writeGuide(with: .claudeCode, for: nil)
                #expect(review.guideWriter == .claudeCode)
                try await files.expect("asked") { agents.exists("claude.asked") }
                try agents.write("", to: "go")
                try await files.expect("the guide, not \(String(describing: review.guideProblem))") {
                    review.guide?.title == "Un" && review.guideWriter == nil
                }
                let asked = try agents.read("claude.asked")
                #expect(asked.contains("# Fichier à expliquer : a.txt") && asked.contains("L280 + changed"))
                // An empty folder, not the one of the session.
                let place = try agents.read("claude.place").split(separator: "\n")
                #expect(place.count == 1 && place[0].contains("pavonis-guide-"))
                #expect(!FileManager.default.fileExists(atPath: String(place[0])))

                // Its point brings the line in sight, selected.
                #expect(files.topLine == "@@ -0,0 +1,300 @@")
                let line = try #require(review.guide?.points.first?.line)
                review.go(to: line)
                try await files.expect("the line, not \(String(describing: files.topLine))") {
                    guard let text = files.diff?.text else { return false }
                    return (text.string as NSString).substring(with: text.selectedRange()) == "changed"
                }
                let diff = try #require(files.diff)
                #expect(diff.rowsInSight().contains { diff.diff?.text.rows[$0.row].new == 280 })
                #expect(diff.pointed == [line])

                // Another version of the file has no guide, and going back to the first one has it again.
                try files.folder.write(Self.long(281), to: "a.txt")
                try await files.expect("no guide") { review.guide == nil && review.hasGuideOfOtherVersion }
                #expect(files.diff?.pointed == [])
                try files.folder.write(Self.long(280), to: "a.txt")
                try await files.expect("the first one") { review.guide?.title == "Un" }

                // And after a restart.
                let next = ReviewGuides(folder: agents.kept)
                next.load(files.folder.path)
                let file = try #require(review.fileOnScreen)
                #expect(next.guide(of: file, in: files.folder.path) == review.guide)
            }
        }
    }

    @Test func aGuideThatComesLateIsKeptForTheVersionItWasAskedFor() async throws {
        try await withAgents { agents in
            try await withFiles(
                ["b.txt": "x\n"], shell: agents.shell, prepare: { try $0.write("one\n", to: "a.txt") }
            ) { files in
                try await files.openChanges()
                try await files.expectShown("a.txt")
                let review = files.review
                try agents.write(Agents.answer("Un", line: "L1"), to: "codex.answer")
                review.writeGuide(with: .codex, for: nil)
                try await files.expect("asked") { agents.exists("codex.asked") }
                #expect(try agents.read("codex.arguments").contains("mcp_servers.demo.enabled=false"))

                try files.folder.write("two\n", to: "a.txt")
                try await files.expect("the new version") { files.diffText?.hasSuffix("two\n") == true }
                #expect(review.guideWriter == nil)
                try agents.write("", to: "go")
                try await files.expect("kept") { review.hasGuideOfOtherVersion }
                #expect(review.guide == nil)
                try files.folder.write("one\n", to: "a.txt")
                try await files.expect("its version") { review.guide?.agent == .codex }

                // A second try that fails says why and keeps the guide.
                try FileManager.default.removeItem(atPath: agents.home + "/codex.answer")
                review.writeGuide(with: .codex, for: nil)
                try await files.expect("the reason") {
                    review.guideProblem == .refused("ERROR: usage limit reached") && review.guideWriter == nil
                }
                #expect(review.guide?.title == "Un")
            }
        }
    }

    @Test func theGuideFollowsTheFilesAndLeavesACommit() async throws {
        try await withFiles(
            ["a.txt": "x\n"],
            prepare: { folder in
                try await folder.git("checkout", "-q", "-b", "feat")
                try folder.write("y\n", to: "a.txt")
                try await folder.git("commit", "-q", "-am", "Y")
                try folder.write("new\n", to: "b.txt")
            }
        ) { files in
            try await files.openChanges()
            try await files.expectShown("a.txt")
            try files.left()
            #expect(files.review.tab == .guide)
            try files.left()
            #expect(files.review.tab == .guide)
            try files.type("j")
            try await files.expectShown("b.txt")
            #expect(files.review.tab == .guide)

            // The guide is about a file: from a commit, back to the last one.
            files.review.open(.commits)
            try files.down()
            try await files.expect("the commit") {
                if case .commit = files.review.diff?.shown { true } else { false }
            }
            files.review.open(.guide)
            #expect(files.review.tab == .guide && files.chosen == .file("b.txt"))
        }
    }
}
