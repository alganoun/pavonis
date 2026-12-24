import Foundation
import Testing

@testable import HerdrCore
@testable import Pavonis

/// Three spaces, in their order in the sidebar.
private let spaces = ["Atelier", "Docs", "Search"].map { Space(id: $0, name: $0, folder: "/tmp") }

/// An agent of a space, or of none. `at` is when its status last changed, in seconds.
private func agent(
    _ address: String, _ state: String?, at seconds: Int? = nil, in space: String? = "Atelier", isLive: Bool = true
) -> TerminalRecord {
    var labels = [TerminalRecord.agentLabel: "yes"]
    labels[SpaceList.label] = space
    var record = TerminalRecord(
        address: address, argv: ["claude"], cwd: "/tmp", state: isLive ? "live" : "finished", cols: 80, rows: 24,
        labels: labels)
    record.status = state.map { ProgramStatus(state: $0) }
    record.status_ms = seconds.map { $0 * 1000 }
    return record
}

@MainActor private func activity(_ records: [TerminalRecord]) -> Activity {
    var list = SpaceList()
    spaces.forEach { list.add($0) }
    let items = Dictionary(uniqueKeysWithValues: records.map { ($0.address, SessionItem($0)) })
    return Activity(sections: list.sections(of: records), items: items)
}

@MainActor
@Suite struct ActivityTests {
    @Test func theLongestWaitComesFirstWhateverItsSpace() {
        let made = activity([
            agent("new", "blocked", at: 300, in: "Atelier"), agent("unknown", "blocked", in: "Atelier"),
            agent("old", "blocked", at: 100, in: "Search"), agent("outside", "blocked", at: 200, in: nil),
        ])
        #expect(made.waiting.map(\.id) == ["old", "outside", "new", "unknown"])
        #expect(made.waiting.map { $0.space?.name } == ["Search", nil, "Atelier", "Atelier"])
        #expect(made.groups.isEmpty)
    }

    @Test func theOthersAreGroupedByWhatTheyDoWithTheLatestChangeFirst() {
        let made = activity([
            agent("ended", nil, at: 900, isLive: false), agent("silent", nil), agent("idle", "idle", at: 800),
            agent("done", "done", at: 700), agent("older", "working", at: 100), agent("late", "working", at: 500),
            agent("failed", "error", at: 50),
        ])
        #expect(made.waiting.isEmpty)
        #expect(
            made.groups.map(\.kind.title) == [
                "Erreurs", "En cours", "Terminés", "Inactifs", "Sans statut", "Sessions terminées",
            ])
        #expect(
            made.groups.map { $0.agents.map(\.id) } == [
                ["failed"], ["late", "older"], ["done"], ["idle"], ["silent"], ["ended"],
            ])
        #expect(made.done.map(\.id) == ["done"])
    }

    @Test func aGroupWithoutAnAgentIsLeftOutAndSoIsATerminal() {
        var shell = TerminalRecord(
            address: "shell", argv: ["/bin/zsh"], cwd: "/tmp", state: "live", cols: 80, rows: 24, labels: [:])
        shell.labels[SpaceList.label] = "Atelier"
        let made = activity([shell, agent("one", "working", at: 1)])
        #expect(made.groups.map(\.kind.title) == ["En cours"])
        #expect(made.groups.flatMap(\.agents).map(\.id) == ["one"] && made.waiting.isEmpty)
    }

    @Test func atTheSameTimeTheOrderOfTheSpacesDecides() {
        let made = activity([
            agent("s", "working", at: 5, in: "Search"), agent("d", "working", at: 5, in: "Docs"),
            agent("a", "working", at: 5, in: "Atelier"), agent("x", "working", in: "Docs"),
            agent("y", "working", in: "Atelier"),
        ])
        #expect(made.groups.first?.agents.map(\.id) == ["a", "d", "s", "y", "x"])
    }

    /// Only a done agent has something to examine, and only when lines were counted in its folder.
    @Test func theButtonOfARowDependsOnItsGroupAndOnItsLines() {
        let made = activity([
            agent("failed", "error"), agent("working", "working"), agent("done", "done"), agent("idle", "idle"),
            agent("silent", nil), agent("ended", nil, isLive: false),
        ])
        let count = LineCount(added: 42, removed: 16)
        #expect(made.groups.map { $0.kind.action(with: nil) } == [.watch, .watch, .watch, .resume, .watch, .watch])
        #expect(
            made.groups.map { $0.kind.action(with: count) } == [.watch, .watch, .examine, .resume, .watch, .watch])
    }

    @Test(arguments: [
        (-600, "< 1 min", "à l’instant"), (0, "< 1 min", "à l’instant"), (59, "< 1 min", "à l’instant"),
        (60, "1 min", "il y a 1 min"), (200, "3 min", "il y a 3 min"), (3_599, "59 min", "il y a 59 min"),
        (3_600, "1 h", "il y a 1 h"), (86_399, "23 h", "il y a 23 h"), (86_400, "1 j", "il y a 1 j"),
        (200_000, "2 j", "il y a 2 j"),
    ])
    func saysHowLongAgo(seconds: Int, short: String, ago: String) {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let elapsed = Elapsed(since: now.addingTimeInterval(-Double(seconds)), at: now)
        #expect(elapsed.short == short && elapsed.ago == ago)
    }
}
