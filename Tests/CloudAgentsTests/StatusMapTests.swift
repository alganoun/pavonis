import CloudAgents
import Testing

@Suite struct StatusMapTests {
    private let map: StatusMap = ["WORKING": .running, "WAITING": .needsInput, "DONE": .finished, "OVER": .finished]

    @Test func givesTheMeaningOfAKnownWord() {
        #expect(map.status(of: ["WAITING"]) == .needsInput)
    }

    @Test func ignoresTheWordsItDoesNotKnow() {
        #expect(map.status(of: ["bug", "WORKING", "urgent"]) == .running)
    }

    @Test func isUnknownWhenNoWordIsKnown() {
        #expect(map.status(of: [String]()) == .unknown)
        #expect(map.status(of: ["bug", "urgent"]) == .unknown)
    }

    @Test func isUnknownWhenTheWordsContradictEachOther() {
        #expect(map.status(of: ["WORKING", "DONE"]) == .unknown)
        #expect(map.status(of: ["WORKING", "WAITING", "DONE"]) == .unknown)
    }

    @Test func twoWordsWithTheSameMeaningDoNotContradict() {
        #expect(map.status(of: ["DONE", "OVER"]) == .finished)
    }
}
