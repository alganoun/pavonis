import Foundation
import Testing

@testable import HerdrCore
@testable import Pavonis

private func section(_ name: String?, id: String? = nil) -> SpaceList.Section {
    SpaceList.Section(space: name.map { Space(id: id ?? $0, name: $0, folder: "/tmp") })
}

private func names(_ sections: [SpaceList.Section]) -> [String] { sections.map(SpaceSearch.name(of:)) }

@Suite struct SpaceSearchTests {
    private let all = [
        section("Atelier"), section("Atelier mobile"), section("Archives"), section("Écriture"), section(nil),
    ]

    @Test func ignoresCaseAccentsAndTheSpacesAroundTheQuery() {
        var search = SpaceSearch(current: "Atelier")
        for (text, found) in [("ecri", ["Écriture"]), ("ÉCRI", ["Écriture"]), ("  archives \n", ["Archives"])] {
            search.search(text, in: all)
            #expect(names(search.results(in: all)) == found, "\(text)")
        }
        search.search("   ", in: all)
        #expect(search.results(in: all) == all, "a query of spaces only is no query")
    }

    @Test func hasOutsideAsAnOrdinaryRow() {
        var search = SpaceSearch(current: "Atelier")
        search.search("hors", in: all)
        #expect(names(search.results(in: all)) == ["Hors espace"])
        #expect(search.target(in: all)?.id == "outside")
    }

    @Test func tellsApartTwoSpacesThatStartWithTheSameLetter() {
        var search = SpaceSearch(current: "Atelier")
        search.search("a", in: all)
        #expect(names(search.results(in: all)) == ["Atelier", "Atelier mobile", "Archives", "Hors espace"])
        #expect(search.target(in: all)?.id == "Atelier")
        search.move(1, in: all)
        #expect(search.target(in: all)?.id == "Atelier mobile")
        search.move(1, in: all)
        #expect(search.target(in: all)?.id == "Archives")

        search.search("atelier m", in: all)
        #expect(search.target(in: all)?.id == "Atelier mobile")
    }

    @Test func movesRoundAtBothEnds() {
        var search = SpaceSearch(current: "Atelier")
        #expect(search.target(in: all)?.id == "Atelier")
        search.move(-1, in: all)
        #expect(search.target(in: all)?.id == "outside")
        search.move(1, in: all)
        #expect(search.target(in: all)?.id == "Atelier")
        for _ in 0..<all.count { search.move(1, in: all) }
        #expect(search.target(in: all)?.id == "Atelier")
    }

    @Test func pointsTheFirstResultAfterASearchAndTheCurrentOneWhenEmptied() {
        var search = SpaceSearch(current: "Archives")
        #expect(search.target(in: all)?.id == "Archives", "opens on the current space")
        search.search("at", in: all)
        #expect(search.target(in: all)?.id == "Atelier")
        search.move(1, in: all)
        search.search("atelier m", in: all)
        search.search("atelier", in: all)
        #expect(search.target(in: all)?.id == "Atelier", "typing again starts from the first result")
        search.search("", in: all)
        #expect(search.target(in: all)?.id == "Archives")
    }

    @Test func doesNothingWithoutAResult() {
        var search = SpaceSearch(current: "Atelier")
        search.search("zzz", in: all)
        #expect(search.results(in: all).isEmpty)
        #expect(search.target(in: all) == nil)
        search.move(1, in: all)
        search.move(-1, in: all)
        #expect(search.target(in: all) == nil)
        search.search("", in: all)
        #expect(search.target(in: all)?.id == "Atelier", "the choice comes back with the results")
    }

    @Test func keepsThePointedSpaceByIdWhenOthersChange() {
        var search = SpaceSearch(current: "Atelier")
        search.move(2, in: all)
        #expect(search.target(in: all)?.id == "Archives")
        // Another window deleted one before it.
        let fewer = all.filter { $0.id != "Atelier mobile" }
        #expect(search.target(in: fewer)?.id == "Archives")
        search.move(1, in: fewer)
        #expect(search.target(in: fewer)?.id == "Écriture")
    }

    @Test func fallsBackToTheFirstResultWhenThePointedOneIsGone() {
        var search = SpaceSearch(current: "Atelier")
        search.move(2, in: all)
        let fewer = all.filter { $0.id != "Archives" }
        #expect(search.target(in: fewer)?.id == "Atelier")
        search.move(1, in: fewer)
        #expect(search.target(in: fewer)?.id == "Atelier mobile")
    }

    @Test func aHoveredRowIsPointed() {
        var search = SpaceSearch(current: "Atelier")
        search.point("Écriture")
        #expect(search.target(in: all)?.id == "Écriture")
        search.move(1, in: all)
        #expect(search.target(in: all)?.id == "outside")
    }
}

@MainActor
@Suite struct SpaceActivityTests {
    private func item(_ address: String, status: String? = nil, live: Bool = true) -> SessionItem {
        var record = TerminalRecord(
            address: address, argv: ["/bin/zsh"], cwd: "/tmp", state: live ? "live" : "finished", cols: 80, rows: 24,
            labels: [:])
        record.status = status.map { ProgramStatus(state: $0) }
        return SessionItem(record)
    }

    @Test func saysHowManyAgentsWork() {
        let one = SpaceActivity([item("a", status: "working"), item("b", status: "idle")])
        #expect(one.text == "1 agent actif" && one.waitingText == nil)
        let two = SpaceActivity([item("a", status: "working"), item("b", status: "working"), item("c")])
        #expect(two.text == "2 agents actifs")
    }

    @Test func saysWhenNoAgentWorks() {
        #expect(SpaceActivity([item("a", status: "idle"), item("b")]).text == "Aucun agent actif")
        #expect(SpaceActivity([item("a", status: "done")]).text == "Aucun agent actif")
    }

    @Test func saysWhenThereIsNoAgentAtAll() {
        #expect(SpaceActivity([item("a"), item("b")]).text == "Terminal seul")
    }

    @Test func saysWhenThereIsNoSession() {
        let none = SpaceActivity([SessionItem]())
        #expect(none.text == "Aucune session" && none.waitingText == nil)
        #expect(!none.hasSession && !none.hasAgent)
    }

    @Test func countsTheAnswersThatAreWaitedFor() {
        let activity = SpaceActivity([
            item("a", status: "blocked"), item("b", status: "blocked"), item("c", status: "working"),
        ])
        #expect(activity.waitingText == "2 réponses attendues" && activity.waiting == 2)
        #expect(activity.text == "1 agent actif")
        let one = SpaceActivity([item("a", status: "blocked")])
        #expect(one.waitingText == "1 réponse attendue" && one.text == "Aucun agent actif")
    }

    @Test func anEndedAgentCountsAsNeitherWorkingNorWaiting() {
        let activity = SpaceActivity([
            item("a", status: "blocked", live: false), item("b", status: "working", live: false),
        ])
        #expect(activity.waiting == 0 && activity.waitingText == nil && activity.working == 0)
        #expect(activity.text == "Aucun agent actif")
    }
}
