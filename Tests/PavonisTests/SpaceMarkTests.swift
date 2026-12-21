import Foundation
import Testing

@testable import HerdrCore
@testable import Pavonis

@MainActor
@Suite struct SpaceMarkTests {
    @Test func theColorComesFromThePositionSoNeighboursDiffer() {
        let spaces = ["Atelier", "Atelier mobile", "Archives"].map { Space(name: $0, folder: "/tmp") }
        let colors = spaces.map { SpaceMark(space: $0, in: spaces, size: 26).color }
        #expect(colors[0] != colors[1] && colors[1] != colors[2] && colors[0] != colors[2])
        let first = SpaceMark(space: spaces[0], in: spaces, size: 26).color
        let moved = SpaceMark(space: spaces[0], in: Array(spaces.reversed()), size: 26).color
        #expect(first != moved, "the color follows the position, not the id")
        #expect(SpaceMark(space: nil, in: spaces, size: 26).color == Theme.neutralMark)
    }

    @Test func theColorsGoRoundWhenThereAreMoreSpacesThanColors() {
        let spaces = (0...Theme.marks.count).map { Space(name: "S\($0)", folder: "/tmp") }
        let last = SpaceMark(space: spaces[Theme.marks.count], in: spaces, size: 26).color
        #expect(last == SpaceMark(space: spaces[0], in: spaces, size: 26).color)
    }
}
