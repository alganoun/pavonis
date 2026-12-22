import FakeGitLab
import Foundation
import Testing

@testable import GitLab

/// Which ticket a session is on: the right one, or none.
@Suite struct SessionTicketTests {
    private func project(_ host: String = "gitlab.example", _ path: String = "atelier/web") throws -> GitLabProject {
        try GitLabProject(host: host, path: path)
    }

    @Test(arguments: [
        ("1842-refund", 1842), ("feat/1842-refund", 1842), ("alex/fix/7-é", 7), ("ticket/18", 18),
        ("Tickets/18", 18), ("issue/18", 18), ("fix/issues/18", 18), ("ticket/18-refund", 18),
    ])
    func aBranchNamesItsTicket(branch: String, number: Int) {
        #expect(TicketChoice.number(inBranch: branch) == number)
    }

    @Test(arguments: [
        "main", "refund-1842", "2024-12-cleanup", "18-42-x", "v2-refund", "3d-view", "PAY-1842-refund", "1842",
        "feat/1842", "release/19-beta", "releases/2.0/19-beta", "release-next/ticket/19", "0042-x", "ticket/0042",
        "1234567", "ticket/18/refund", "1842-", "99999999999999999999-x", "ticket", "",
    ])
    func whatOnlyLooksLikeATicketIsNone(branch: String) {
        #expect(TicketChoice.number(inBranch: branch) == nil)
    }

    @Test(arguments: [
        "https://gitlab.example/atelier/web.git", "https://gitlab.example/atelier/web",
        "https://oauth2:made-up@gitlab.example/atelier/web.git", "https://gitlab.example:443/atelier/web/",
        "http://gitlab.example/Atelier/Web.GIT", "ssh://git@gitlab.example/atelier/web.git",
        "ssh://git@gitlab.example:2222/atelier/web.git", "git@gitlab.example:atelier/web.git",
        "gitlab.example:/atelier/web",
    ])
    func aRemoteOfTheProject(remote: String) throws {
        #expect(try project().isAt(remote: remote))
    }

    @Test(arguments: [
        "git@gitlab.example:atelier/web-old.git", "git@gitlab.example:other/atelier/web.git",
        "git@gitlab.example:atelier/web/sub.git", "git@gitlab.example:atelier.git",
        "git@gitlab.other:atelier/web.git", "https://gitlab.example.other/atelier/web",
        "https://gitlab.example:8443/atelier/web", "https://gitlab.other/gitlab.example/atelier/web",
        "git://gitlab.example/atelier/web", "file:///gitlab.example/atelier/web", "/gitlab.example:atelier/web",
        "../atelier/web", "atelier/web", "",
    ])
    func aRemoteOfSomethingElse(remote: String) throws {
        #expect(try !project().isAt(remote: remote))
    }

    @Test func aPortBelongsToTheWebAndNotToSSH() throws {
        let project = try project("gitlab.example:8443", "atelier/front/web")
        #expect(project.isAt(remote: "https://gitlab.example:8443/atelier/front/web.git"))
        #expect(project.isAt(remote: "ssh://git@gitlab.example/atelier/front/web.git"))
        #expect(project.isAt(remote: "git@gitlab.example:atelier/front/web.git"))
        #expect(!project.isAt(remote: "https://gitlab.example/atelier/front/web.git"))
        #expect(!project.isAt(remote: "git@gitlab.example:atelier/web.git"))
        let local = try self.project("127.0.0.1:8929")
        #expect(local.isAt(remote: "http://127.0.0.1:8929/atelier/web.git"))
        #expect(!local.isAt(remote: "http://127.0.0.1/atelier/web.git"))
    }

    @Test func aBranchCountsOnlyInARepositoryOfTheProject() throws {
        let (project, origin) = (try project(), "git@gitlab.example:atelier/web.git")
        #expect(TicketChoice.byBranch.number(branch: "1842-refund", origin: origin, project: project) == 1842)
        let elsewhere = "git@gitlab.example:atelier/mobile.git"
        #expect(TicketChoice.byBranch.number(branch: "1842-refund", origin: elsewhere, project: project) == nil)
        #expect(TicketChoice.byBranch.number(branch: "1842-refund", origin: nil, project: project) == nil)
        #expect(TicketChoice.byBranch.number(branch: nil, origin: origin, project: project) == nil)
    }

    @Test func aChoiceByHandCountsOnlyInItsProject() throws {
        let (project, origin) = (try project(), "git@gitlab.example:atelier/web.git")
        let chosen = TicketChoice.ticket(1830, in: project)
        #expect(chosen.number(branch: "1842-refund", origin: origin, project: project) == 1830)
        #expect(chosen.number(branch: nil, origin: nil, project: project) == 1830)
        let other = try self.project("gitlab.example", "atelier/mobile")
        let theirs = "git@gitlab.example:atelier/mobile.git"
        #expect(chosen.number(branch: "1842-refund", origin: theirs, project: other) == nil, "not the branch either")
        #expect(TicketChoice.none.number(branch: "1842-refund", origin: origin, project: project) == nil)
    }

    @Test func aChoiceIsKeptAsAText() throws {
        for choice in [
            TicketChoice.byBranch, TicketChoice.none, .ticket(1842, in: try project()),
            .ticket(7, in: try project("127.0.0.1:8929", "a/b/c")),
        ] {
            #expect(TicketChoice(label: choice.label) == choice)
        }
        #expect(TicketChoice(label: "gitlab.example/atelier/web#1842") == .ticket(1842, in: try project()))
        #expect(TicketChoice(label: nil) == .byBranch && TicketChoice(label: "") == .byBranch)
    }

    @Test(arguments: [
        "1842", "#1842", "gitlab.example/web#1842", "gitlab.example/atelier/web", "gitlab.example/atelier/web#",
        "gitlab.example/atelier/web#0", "gitlab.example/atelier/web#-1", "gitlab.example/atelier/web#18x", "other",
    ])
    func aTextThatCannotBeReadIsNoTicket(label: String) {
        #expect(TicketChoice(label: label) == TicketChoice.none)
    }

    /// Nil for every ticket, in the order of the list.
    @Test(
        arguments: [
            ("", nil), ("  #", nil), ("1842", [1842]), ("#1842", [1842]), ("184", [1844, 1842, 1843]), ("#17", [1789]),
            ("842", []), ("REMBOURSEMENT", [1842, 1829]), ("recapitulatif", [1812]), ("reçu pdf", [1830]),
            ("nothing", []),
        ] as [(String, [Int]?)])
    func theTicketsAreSearchedByNumberOrTitle(text: String, numbers: [Int]?) async throws {
        try await FakeGitLab.with { server in
            let reader = try GitLabReader(project: server.project, token: server.token, session: server.session)
            let list = TicketList(try await reader.tickets(now: FakeGitLab.now), rules: FakeGitLab.rules)
            #expect(list.search(text).map(\.issue.iid) == numbers ?? list.rows.map(\.issue.iid))
        }
    }

    @Test func theExactNumberComesFirst() async throws {
        try await FakeGitLab.with(tickets: 200) { server in
            let reader = try GitLabReader(project: server.project, token: server.token, session: server.session)
            var tickets = try await reader.tickets(now: FakeGitLab.now)
            // A shorter number than the copies, on a ticket that the list puts after all of them.
            let data = try GitLabJSON.encoder().encode(try #require(tickets.issues.first))
            var issue = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            (issue["id"], issue["iid"], issue["labels"]) = (1, 201, [String]())
            issue["updated_at"] = "2000-01-01T00:00:00Z"
            tickets.issues.append(
                try GitLabJSON.decoder().decode(Issue.self, from: JSONSerialization.data(withJSONObject: issue)))
            let list = TicketList(tickets, rules: FakeGitLab.rules)
            #expect(list.rows.last?.issue.iid == 201)
            let found = list.search("201").map(\.issue.iid)
            #expect(found.first == 201 && found.count > 1 && found.allSatisfy { String($0).hasPrefix("201") })
        }
    }
}
