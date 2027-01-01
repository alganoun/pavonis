import FakeGitLab
import Foundation
import GitLab
import Testing

@testable import Pavonis

@Suite struct TicketAgentTests {
    @Test(arguments: [
        ("Autoriser le remboursement partiel", "1842-autoriser-le-remboursement-partiel"),
        ("  [API] Réserver l’été : œuvre & «\u{00A0}Noël\u{00A0}» !  ", "1842-api-reserver-l-ete-oeuvre-noel"),
        (
            "Afficher le montant encore disponible dans le récapitulatif de la réservation",
            "1842-afficher-le-montant-encore-disponible-dans-le"
        ),
        (String(repeating: "abcdefghij", count: 8), "1842-" + String(repeating: "abcdefghij", count: 4) + "abcde"),
        // Nothing is left, or the number would not be read back.
        ("🎉 !", "ticket/1842"),
        ("", "ticket/1842"),
        ("2FA à la connexion", "ticket/1842"),
    ])
    func namesTheBranchAsGitLabDoes(title: String, branch: String) {
        #expect(TicketAgent.branch(for: 1842, title: title) == branch)
        #expect(branch.count <= 50)
        #expect(TicketChoice.number(inBranch: branch) == 1842)
    }

    @Test func theFolderIsBesideTheRepository() {
        #expect(TicketAgent.folder(for: 1842, beside: "/Users/alex/code/web") == "/Users/alex/code/web-1842")
    }

    @Test func theFirstMessageSaysTheTicket() async throws {
        try await FakeGitLab.with { server in
            let reader = try GitLabReader(project: server.project, token: server.token, session: server.session)
            var issue = try #require(try await reader.tickets(now: FakeGitLab.now).issues.first { $0.iid == 1842 })
            let first =
                "Travaille sur le ticket #1842 : Autoriser le remboursement partiel\n\(issue.webUrl.absoluteString)"
            let description = try #require(issue.description?.trimmingCharacters(in: .whitespacesAndNewlines))
            #expect(TicketAgent.message(for: issue) == "\(first)\n\n\(description)")
            for empty in [nil, "", "  \n"] {
                issue.description = empty
                #expect(TicketAgent.message(for: issue) == first)
            }
        }
    }

    @Test func inEnglishTheFirstMessageSaysTheTicket() async throws {
        try await FakeGitLab.with { server in
            let reader = try GitLabReader(project: server.project, token: server.token, session: server.session)
            let issue = try #require(try await reader.tickets(now: FakeGitLab.now).issues.first { $0.iid == 1842 })
            let description = try #require(issue.description?.trimmingCharacters(in: .whitespacesAndNewlines))
            let branch = TicketAgent.branch(for: issue.iid, title: issue.title)
            AppLanguage.$current.withValue(.english) {
                let first = "Work on ticket #1842: Autoriser le remboursement partiel\n\(issue.webUrl.absoluteString)"
                #expect(TicketAgent.message(for: issue) == "\(first)\n\n\(description)")
                #expect(TicketAgent.branch(for: issue.iid, title: issue.title) == branch)
            }
        }
    }

    @Test(arguments: [
        ("claude", ["claude", "--", "Fais-le"]),
        ("claude --model haiku", ["claude", "--model", "haiku", "--", "Fais-le"]),
        ("/opt/homebrew/bin/codex", ["/opt/homebrew/bin/codex", "--", "Fais-le"]),
        ("opencode", ["opencode", "--prompt=Fais-le"]),
        ("copilot", ["copilot", "--interactive=Fais-le"]),
        ("my-agent -v", ["my-agent", "-v", "Fais-le"]),
        ("", []),
    ])
    func eachProgramGetsItsFirstMessageItsOwnWay(command: String, argv: [String]) {
        #expect(AgentCommand(text: command).argv(with: "Fais-le") == argv)
    }

    @Test func anEmptyMessageAddsNothing() {
        #expect(AgentCommand(text: "claude").argv(with: "") == ["claude"])
        #expect(AgentCommand(text: "opencode").argv(with: " \n") == ["opencode"])
    }
}
