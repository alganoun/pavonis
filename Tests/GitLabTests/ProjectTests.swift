import FakeGitLab
import Foundation
import Testing

@testable import GitLab

@Suite struct ProjectTests {
    @Test(arguments: [
        ("gitlab.example", "gitlab.example"), (" https://GitLab.example/ ", "gitlab.example"),
        ("gitlab.example:8443", "gitlab.example:8443"), ("http://localhost:8929", "localhost:8929"),
    ])
    func takesAHostAsPeoplePasteIt(_ typed: String, _ host: String) throws {
        #expect(try GitLabProject(host: typed, path: "/atelier/web/").host == host)
        #expect(try GitLabProject(host: typed, path: "/atelier/web/").path == "atelier/web")
    }

    @Test(arguments: [
        "", " ", "gitlab.example/atelier", "me@gitlab.example", "gitlab.example?x", "a b", "https://", "ftp://x",
    ])
    func refusesWhatIsNoHost(_ host: String) {
        #expect(throws: GitLabProject.Mistake.host) { try GitLabProject(host: host, path: "atelier/web") }
    }

    @Test(arguments: ["", "web", "/web/", "atelier//web", "atelier/my web", "https://gitlab.example/atelier/web"])
    func refusesWhatIsNoPath(_ path: String) {
        #expect(throws: GitLabProject.Mistake.path) { try GitLabProject(host: "gitlab.example", path: path) }
    }

    @Test func aTokenTravelsEncryptedExceptToThisMac() throws {
        #expect(throws: GitLabProject.Mistake.notEncrypted) {
            try GitLabProject(host: "http://gitlab.example", path: "atelier/web")
        }
        #expect(throws: GitLabProject.Mistake.notEncrypted) {
            try GitLabProject(host: "http://localhost.example", path: "atelier/web")
        }
        #expect(try GitLabProject(host: "gitlab.example", path: "a/b").api.scheme == "https")
        #expect(try GitLabProject(host: "127.0.0.1:8929", path: "a/b").api.scheme == "http")
    }

    @Test func aTokenIsNeverPrinted() throws {
        let token = try #require(GitLabToken(" made-up-token\n"))
        var dumped = ""
        dump(token, to: &dumped)
        for text in ["\(token)", String(reflecting: token), String(describing: Optional(token)), dumped] {
            #expect(!text.contains("made-up"), "\(text)")
        }
        #expect(token == GitLabToken("made-up-token"))
        for text in ["", " ", "two words", "a\r\nHost: b", "é"] { #expect(GitLabToken(text) == nil, "\(text)") }
    }
}

@Suite struct LabelRulesTests {
    private func issue(_ labels: [String], state: String = "opened") throws -> GitLab.Issue {
        let json = """
            {"id": 1, "iid": 1, "title": "t", "state": "\(state)", "labels": \(labels), "assignees": [],
             "created_at": "2026-12-01T08:00:00Z", "updated_at": "2026-12-01T08:00:00Z", "web_url": "https://x.test/1"}
            """
        return try GitLabJSON.decoder().decode(GitLab.Issue.self, from: Data(json.utf8))
    }

    /// Made-up words: nothing may be read from the name of a label.
    private let rules = LabelRules([
        "zig": .status(.inProgress), "zag": .status(.inReview), "zag2": .status(.inReview),
        "hot": .priority(.urgent), "cold": .priority(.low), "oops": .type(.bug), "area::Billing": .project,
        "Shop": .project,
    ])

    @Test func labelsMeanWhatTheUserSaid() throws {
        let issue = try issue(["zag", "hot", "oops", "area::Billing", "Shop", "other"])
        #expect(rules.status(of: issue) == .inReview)
        #expect(rules.priority(of: issue) == .urgent)
        #expect(rules.type(of: issue) == .bug)
        #expect(rules.projects(of: issue) == ["Billing", "Shop"])
        #expect(LabelRules().status(of: issue) == .backlog && LabelRules().priority(of: issue) == nil)
    }

    @Test func aTicketWithoutAStatusIsInTheBacklogUntilItIsClosed() throws {
        #expect(try rules.status(of: issue(["In review"])) == .backlog, "a name alone says nothing")
        #expect(try rules.status(of: issue(["zig"], state: "closed")) == .done)
    }

    @Test func labelsThatContradictEachOtherSayNothing() throws {
        #expect(try rules.status(of: issue(["zig", "zag"])) == nil)
        #expect(try rules.status(of: issue(["zag", "zag2"])) == .inReview)
        #expect(try rules.priority(of: issue(["hot", "cold"])) == nil)
    }
}
