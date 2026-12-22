import Foundation
import Testing

@testable import GitLab

/// A ticket with nothing but what a test gives it. All made up.
private func ticket(
    title: String = "t", description: String? = nil, state: String = "opened", labels: [String] = [],
    assignees: [Person] = []
) throws -> GitLab.Issue {
    let json = """
        {"id": 1, "iid": 1, "title": "t", "state": "opened", "labels": [], "assignees": [],
         "created_at": "2026-12-01T08:00:00Z", "updated_at": "2026-12-01T08:00:00Z", "web_url": "https://x.test/1"}
        """
    var issue = try GitLabJSON.decoder().decode(GitLab.Issue.self, from: Data(json.utf8))
    (issue.title, issue.description, issue.state) = (title, description, state)
    (issue.labels, issue.assignees) = (labels, assignees)
    return issue
}

private let alex = Person(id: 11, username: "alex", name: "Alex Laurent")
private let nour = Person(id: 14, username: "nour", name: "Nour Selmi")

@Suite struct TicketDraftTests {
    private func draft(_ base: GitLab.Issue, _ edit: (inout GitLab.Issue) -> Void) -> TicketDraft {
        var wanted = base
        edit(&wanted)
        return TicketDraft(base: base, wanted: wanted)
    }

    @Test func whatDiffersIsSaidPartByPart() throws {
        let base = try ticket(description: "un\ndeux\ntrois", labels: ["a", "b"], assignees: [alex])
        var other = try ticket(
            title: "autre", description: "un\r\nDEUX\r\ntrois", state: "closed", labels: ["b", "c"], assignees: [nour])
        other.dueDate = "2026-12-24"
        #expect(
            TicketDifference.between(base, other) == [
                .title(from: "t", to: "autre"), .state(isClosed: true), .labels(added: ["c"], removed: ["a"]),
                .assignees(from: [alex], to: [nour]), .description(removed: ["deux"], added: ["DEUX"]),
                .dueDate(from: nil, to: "2026-12-24"),
            ])
    }

    @Test func orderCountsOfNotesAndAnEmptyDescriptionAreNoDifference() throws {
        let one = try ticket(description: nil, labels: ["a", "b"], assignees: [alex, nour])
        var other = try ticket(description: "", labels: ["b", "a"], assignees: [nour, alex])
        other.updatedAt = one.updatedAt + 60
        other.userNotesCount = 4
        #expect(TicketDifference.between(one, other) == [])
        #expect(TicketDraft(base: one, wanted: other).isEmpty)
    }

    @Test func onlyWhatCanBeSentIsAChangeOfADraft() throws {
        let changed = draft(try ticket()) { ($0.title, $0.dueDate) = ("autre", "2026-12-24") }
        #expect(changed.isEmpty)
    }

    @Test func theSameChangeIsMadeToANewerTicket() throws {
        let base = try ticket(description: "avant", labels: ["a", "b"], assignees: [alex])
        let changed = draft(base) {
            ($0.state, $0.labels, $0.assignees, $0.description) = ("closed", ["b", "c"], [], "à moi")
        }
        let newer = try ticket(title: "autre", description: "avant", labels: ["a", "b", "d"], assignees: [nour])
        let rebased = changed.rebased(on: newer)
        #expect(rebased.base == newer)
        #expect(
            rebased.differences == [
                .state(isClosed: true), .labels(added: ["c"], removed: ["a"]),
                .assignees(from: [nour], to: []), .description(removed: ["avant"], added: ["à moi"]),
            ])
        #expect(rebased.wanted.labels == ["b", "d", "c"] && rebased.wanted.title == "autre")
    }

    /// The whole text is sent: it would erase what someone else wrote.
    @Test func aDescriptionThatChangedOnGitLabIsNotReplaced() throws {
        let changed = draft(try ticket(description: "avant")) { ($0.description, $0.labels) = ("à moi", ["c"]) }
        let rebased = changed.rebased(on: try ticket(description: "à un autre"))
        #expect(rebased.wanted.description == "à un autre")
        #expect(rebased.differences == [.labels(added: ["c"], removed: [])])
    }

    @Test func whatNobodyChangedStaysAsItIsOnGitLab() throws {
        let changed = draft(try ticket(assignees: [alex])) { $0.labels = ["c"] }
        let newer = try ticket(state: "closed", assignees: [nour])
        let rebased = changed.rebased(on: newer)
        #expect(rebased.wanted.isClosed && rebased.wanted.assignees == [nour])
    }

    @Test func undoingPutsBackWhatWasSent() throws {
        let base = try ticket(description: "avant", labels: ["a", "zone::x"], assignees: [alex])
        let changed = draft(base) {
            ($0.state, $0.labels, $0.assignees) = ("closed", ["zone::x", "zone::y"], [nour])
        }
        // As GitLab does with scoped labels, and someone else added one and wrote the description meanwhile.
        let answer = try ticket(
            description: "à un autre", state: "closed", labels: ["zone::y", "d"], assignees: [nour])
        let undo = changed.undo(after: answer)
        #expect(undo.base == answer)
        #expect(
            undo.differences == [
                .state(isClosed: false), .labels(added: ["a", "zone::x"], removed: ["zone::y"]),
                .assignees(from: [nour], to: [alex]),
            ])
        #expect(undo.wanted.description == "à un autre", "it was not sent")
    }

    @Test func whatGitLabIgnoredIsMissing() throws {
        let base = try ticket(labels: ["a"], assignees: [alex])
        let changed = draft(base) {
            ($0.state, $0.labels, $0.assignees, $0.description) = ("closed", ["b", "c"], [nour], "un\ndeux")
        }
        #expect(changed.missing(in: base) == changed.differences)
        var answer = changed.wanted
        answer.description = "un\r\ndeux"
        #expect(changed.missing(in: answer) == [])
        answer.labels = ["a", "c"]
        #expect(changed.missing(in: answer) == [.labels(added: ["b"], removed: ["a"])])
    }
}

@Suite struct MoveTests {
    private let rules = LabelRules([
        "todo": .status(.backlog), "zig": .status(.inProgress), "zig2": .status(.inProgress),
        "zag": .status(.inReview), "hot": .priority(.urgent),
    ])

    private func labels(_ names: [String]) -> [GitLab.Label] {
        names.enumerated().map { GitLab.Label(id: $0, name: $1, color: "#000000") }
    }

    private var all: [GitLab.Label] { labels(["zig2", "zig", "zag", "hot"]) }

    @Test func aDoneTicketIsClosedAndKeepsItsLabels() throws {
        let moved = try #require(rules.moving(try ticket(labels: ["zig", "hot"]), to: .done, among: all))
        #expect(moved.isClosed && moved.labels == ["zig", "hot"])
    }

    @Test func aStatusReplacesTheOtherOnes() throws {
        let issue = try ticket(state: "closed", labels: ["hot", "zag", "plain"])
        let moved = try #require(rules.moving(issue, to: .inProgress, among: all))
        #expect(!moved.isClosed && moved.labels == ["hot", "plain", "zig"])
        #expect(rules.status(of: moved) == .inProgress)
    }

    @Test func aLabelOfTheStatusThatTheTicketHasIsKept() throws {
        let issue = try ticket(labels: ["zig2", "zag"])
        #expect(rules.moving(issue, to: .inProgress, among: all)?.labels == ["zig2"])
    }

    @Test func theBacklogNeedsNoLabel() throws {
        let issue = try ticket(state: "closed", labels: ["zig", "hot"])
        #expect(rules.moving(issue, to: .backlog, among: all) == (try ticket(labels: ["hot"])))
        #expect(rules.moving(issue, to: .backlog, among: labels(["todo"]))?.labels == ["hot", "todo"])
    }

    /// GitLab would create the label.
    @Test func aStatusThatNoLabelOfTheProjectMeansCannotBeGiven() throws {
        let issue = try ticket()
        #expect(rules.moving(issue, to: .inReview, among: labels(["zig"])) == nil)
        #expect(rules.statusLabel(.inReview, among: labels(["zig"])) == nil)
        #expect(rules.statusLabel(.inProgress, among: all) == "zig")
    }
}
