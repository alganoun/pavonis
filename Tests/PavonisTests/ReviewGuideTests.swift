import Foundation
import Testing

@testable import Git
@testable import Pavonis

private func file(
    _ path: String, _ lines: [String] = ["@@ -8,2 +8,3 @@", "-old", "+new", "+more", " end"],
    status: FileStatuses.Status = .modified
) -> ChangedFile {
    let patch = (["diff --git a/\(path) b/\(path)"] + lines).map { $0 + "\n" }.joined()
    return ChangedFile(path: path, oldPath: nil, status: status, added: 2, removed: 1, patch: Data(patch.utf8))
}

private let ticket = GuideRequest.Ticket(iid: 1842, title: "Remboursement partiel", description: "Garder les frais.")

private func request(_ files: [ChangedFile], ticket: GuideRequest.Ticket? = ticket) -> GuideRequest {
    GuideRequest(file: files[0], files: files, commits: ["Plafonner"], ticket: ticket)
}

private func answer(
    points: [(String, String)] = [("L9", "Vérifier.")], example: String = "null", ticket: String = "\"Il manque X.\"",
    title: String = "Plafond"
) -> String {
    let points = points.map { "{\"line\":\"\($0.0)\",\"text\":\"\($0.1)\"}" }.joined(separator: ",")
    return "{\"title\":\"\(title)\",\"why\":\" Pour le support. \",\"changes\":\"Il déduit les frais.\","
        + "\"example\":\(example),\"points\":[\(points)],\"ticket\":\(ticket)}"
}

private func decoded(_ text: String) throws -> GuideAnswer {
    try JSONDecoder().decode(GuideAnswer.self, from: Data(text.utf8))
}

@Suite struct ReviewGuideTests {
    @Test func theAgentGetsTheNamedLinesTheTicketAndTheOtherFiles() {
        let prompt = request([file("src/a.ts"), file("b.ts", ["@@ -1 +1 @@", "+other"], status: .added)]).prompt
        #expect(prompt.contains("# Ticket #1842 : Remboursement partiel\n\nGarder les frais."))
        #expect(prompt.contains("# Commits\n\n- Plafonner"))
        #expect(
            prompt.contains(
                "# Fichier à expliquer : src/a.ts\n\n@@ -8,2 +8,3 @@\nA8 - old\nL8 + new\nL9 + more\nL10   end"))
        #expect(prompt.contains("## b.ts (nouveau)\n\n@@ -1 +1 @@\nL1 + other"))
    }

    @Test func aFileTooLongToBeGivenIsNamed() {
        let long = file("long.txt", ["@@ -0,0 +1 @@", "+" + String(repeating: "x", count: GuideRequest.othersLimit)])
        let prompt = request([file("a.ts"), long, file("c.ts")]).prompt
        #expect(prompt.contains("trop longs pour être donnés") && prompt.contains("- long.txt"))
        #expect(!prompt.contains("xxxx") && prompt.contains("## c.ts"))
    }

    @Test func aGuideKeepsOnlyThePointsThatHaveALine() throws {
        let points = [("L9", "un"), ("A8", "deux"), ("L10-L12", "trois"), ("L8000", "loin"), ("9", "sans nom")]
        let request = request([file("a.ts")])
        let guide = try #require(ReviewGuide(try decoded(answer(points: points)), to: request, by: .codex))
        #expect(
            guide.points.map(\.line) == [
                .init(number: 9), .init(number: 8, isRemoved: true), .init(number: 10),
            ])
        #expect(guide.lostPoints == 2)
        #expect(guide.version == request.file.fingerprint && guide.agent == .codex && guide.why == "Pour le support.")
        #expect(guide.balance?.text == "Il manque X." && guide.balance?.ticket == 1842)
    }

    @Test func anAnswerWithoutTextIsNoGuideAndWithoutATicketHasNoBalance() throws {
        #expect(ReviewGuide(try decoded(answer(title: " ")), to: request([file("a.ts")]), by: .codex) == nil)
        let alone = ReviewGuide(try decoded(answer()), to: request([file("a.ts")], ticket: nil), by: .codex)
        #expect(alone != nil && alone?.balance == nil)
    }

    @Test func aCalculationHasTwoToFiveParts() throws {
        func example(_ count: Int) throws -> Int? {
            let term = "{\"sign\":\"+\",\"label\":\"Frais\",\"value\":\"12 €\"}"
            let terms = "[" + Array(repeating: term, count: count).joined(separator: ",") + "]"
            return ReviewGuide(try decoded(answer(example: terms)), to: request([file("a.ts")]), by: .codex)?
                .example.count
        }
        #expect(try [1, 2, 5, 6].map(example) == [0, 2, 5, 0])
    }

    /// The comparison with the ticket is about the whole change, and the rest of the guide about one file.
    @Test func theComparisonIsOldAsSoonAsAnyFileOrTheTicketChanges() {
        let (one, two) = (file("a.ts"), file("b.ts"))
        let first = request([one, two]).compared
        #expect(first != nil && first == request([one, two]).compared)
        #expect(first != request([one, file("b.ts", ["@@ -1 +1 @@", "+x"])]).compared)
        #expect(first != request([one]).compared)
        let edited = GuideRequest.Ticket(iid: 1842, title: ticket.title, description: "Autre chose.")
        #expect(first != request([one, two], ticket: edited).compared)
        #expect(request([one, two], ticket: nil).compared == nil)
    }
}

@Suite struct GuideWriterTests {
    @Test func claudeCodeHasNoToolAndGivesItsReasonWhenItFails() throws {
        let arguments = GuideWriter.claudeArguments
        let tools = try #require(arguments.firstIndex(of: "--tools"))
        #expect(arguments[tools + 1] == "" && arguments.contains("--safe-mode"))
        #expect(arguments.contains("--strict-mcp-config") && arguments.contains("--no-session-persistence"))

        let good = "{\"is_error\":false,\"result\":\"…\",\"structured_output\":\(answer())}"
        #expect(try GuideWriter.claudeAnswer((0, good, "")) == (try decoded(answer())))
        #expect(throws: GuideProblem.refused("Limit reached")) {
            try GuideWriter.claudeAnswer((1, "{\"is_error\":true,\"result\":\"Limit reached\"}", ""))
        }
        #expect(throws: GuideProblem.refused("error: unknown option")) {
            try GuideWriter.claudeAnswer((1, "", "error: unknown option\n"))
        }
        #expect(throws: GuideProblem.unreadable) { try GuideWriter.claudeAnswer((0, "Voici", "")) }
    }

    @Test func codexOnlyReadsAndEachServerOfTheUserIsOff() throws {
        let servers = try GuideWriter.codexServers("[{\"name\":\"git-lab\",\"enabled\":true},{\"name\":\"b_2\"}]")
        let arguments = GuideWriter.codexArguments(schema: "/tmp/s.json", servers: servers)
        #expect(arguments.starts(with: ["exec", "--sandbox", "read-only"]) && arguments.last == "-")
        #expect(arguments.contains("mcp_servers.git-lab.enabled=false"))
        #expect(arguments.contains("mcp_servers.b_2.enabled=false"))
        #expect(arguments.contains("shell_tool") && arguments.contains("--ephemeral"))
        // Its name could not be written in the option.
        #expect(throws: GuideProblem.self) { try GuideWriter.codexServers("[{\"name\":\"a.b\"}]") }

        #expect(try GuideWriter.codexAnswer((0, answer(), "")) == (try decoded(answer())))
        #expect(throws: GuideProblem.refused("ERROR: Not logged in")) {
            try GuideWriter.codexAnswer((1, "", "user\nle message\nERROR: Not logged in\n"))
        }
        #expect(throws: GuideProblem.refused("code 3")) { try GuideWriter.codexAnswer((3, "", "user\n")) }
    }

    @Test func aFileThatIsTooLongIsNotSent() async {
        let long = file("a.txt", ["@@ -0,0 +1 @@", "+" + String(repeating: "x", count: GuideRequest.fileLimit)])
        await #expect(throws: GuideProblem.tooLong) {
            try await GuideWriter.write(request([long]), with: .codex, environment: [:])
        }
        await #expect(throws: GuideProblem.noProgram(.codex)) {
            try await GuideWriter.write(request([file("a.ts")]), with: .codex, environment: ["PATH": "/nowhere"])
        }
    }
}
