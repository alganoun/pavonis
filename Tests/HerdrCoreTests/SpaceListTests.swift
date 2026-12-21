import Foundation
import Testing

@testable import HerdrCore

private func space(_ id: String, _ name: String? = nil) -> Space { Space(id: id, name: name ?? id, folder: "/\(id)") }

private func list(_ ids: String...) -> SpaceList {
    var list = SpaceList()
    for id in ids { list.add(space(id)) }
    return list
}

private func ids(_ list: SpaceList) -> [String] { list.spaces.map(\.id) }

@Suite struct SpaceListTests {
    @Test func addsAtTheEndAndIgnoresAnIdThatExists() {
        var spaces = list("a", "b")
        spaces.add(space("c"))
        spaces.add(space("a", "other"))
        #expect(ids(spaces) == ["a", "b", "c"])
        #expect(spaces.spaces[0].name == "a")
    }

    @Test func renamesAndChangesTheFolderOfOneSpace() {
        var spaces = list("a", "b")
        spaces.rename("b", to: "Work")
        spaces.setFolder(of: "a", to: "/home")
        #expect(
            spaces.spaces == [Space(id: "a", name: "a", folder: "/home"), Space(id: "b", name: "Work", folder: "/b")])
    }

    @Test func aSpaceThatIsGoneIsLeftAlone() {
        let before = list("a", "b")
        var spaces = before
        spaces.rename("x", to: "Work")
        spaces.setFolder(of: "x", to: "/home")
        spaces.move("x", before: "a")
        spaces.remove("x")
        #expect(spaces == before)
    }

    @Test(
        arguments: [
            ("c", "a", ["c", "a", "b"]), ("a", "c", ["b", "a", "c"]), ("a", nil, ["b", "c", "a"]),
            ("a", "gone", ["b", "c", "a"]), ("a", "a", ["a", "b", "c"]), ("c", nil, ["a", "b", "c"]),
            ("b", "c", ["a", "b", "c"]),
        ] as [(String, String?, [String])])
    func movesBeforeAnotherOrLast(id: String, other: String?, expected: [String]) {
        var spaces = list("a", "b", "c")
        spaces.move(id, before: other)
        #expect(ids(spaces) == expected)
    }

    @Test func removesOneSpace() {
        var spaces = list("a", "b", "c")
        spaces.remove("b")
        #expect(ids(spaces) == ["a", "c"])
    }

    @Test func survivesTheDocument() throws {
        var spaces = list("a", "b")
        spaces.rename("b", to: "Été")
        let decoded = try JSONDecoder().decode(SpaceList.self, from: JSONEncoder().encode(spaces))
        #expect(decoded == spaces)
    }

    /// Replacing what we cannot read would lose it.
    @Test(arguments: [#"[]"#, #"{}"#, #"{"spaces":"a"}"#, #"{"spaces":[{"id":"a","name":"A"}]}"#, #"{"spaces":[1]}"#])
    func anUnreadableDocumentThrows(json: String) {
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(SpaceList.self, from: Data(json.utf8)) }
    }
}

@Suite struct SpaceSectionTests {
    private func terminal(_ address: String, space: String? = nil) -> TerminalRecord {
        TerminalRecord(
            address: address, argv: ["sh"], cwd: "/", state: "live", cols: 80, rows: 24,
            labels: space.map { [SpaceList.label: $0] } ?? [:])
    }

    @Test func putsEachTerminalInTheSpaceItsLabelNames() {
        let sections = list("a", "b", "empty").sections(of: [
            terminal("t1", space: "b"), terminal("t2", space: "a"), terminal("t3", space: "b"),
        ])
        #expect(sections.map(\.space?.id) == ["a", "b", "empty"])
        #expect(sections.map(\.sessions) == [["t2"], ["t1", "t3"], []])
    }

    @Test func noLabelOrADeletedSpaceMeansOutside() {
        var spaces = list("a", "b")
        spaces.remove("b")
        let sections = spaces.sections(of: [terminal("t1"), terminal("t2", space: "b"), terminal("t3", space: "a")])
        #expect(sections.map(\.space?.id) == ["a", nil])
        #expect(sections.map(\.sessions) == [["t3"], ["t1", "t2"]])
    }

    @Test func showsNothingOutsideWhenNoSessionIsThere() {
        #expect(list("a").sections(of: [terminal("t1", space: "a")]).count == 1)
        #expect(SpaceList().sections(of: []).isEmpty)
    }

    @Test func ordersSessionsAsTheyWereStarted() {
        let sessions = ["t19", "t1b", "t20", "t2"].enumerated().map { place, address in
            var record = terminal(address)
            record.created_ms = place == 3 ? 0 : 1000 + place
            return record
        }
        #expect(SpaceList().sections(of: sessions.reversed()).first?.sessions == ["t2", "t19", "t1b", "t20"])
    }

    @Test func ordersSessionsStartedTogetherAsPeopleCountThem() {
        let sections = SpaceList().sections(of: ["t10", "t2", "t1"].map { terminal($0) })
        #expect(sections.first?.sessions == ["t1", "t2", "t10"])
    }
}
