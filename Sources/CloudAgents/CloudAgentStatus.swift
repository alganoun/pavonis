public enum CloudAgentStatus: String, Codable, CaseIterable, Sendable {
    case queued, running, finished
    /// Only when the provider says so. An agent that is silent does not wait for an answer.
    case needsInput
    case error, cancelled
    /// The provider says nothing that we know.
    case unknown
}

/// What the words of a provider mean: labels of a forge, or states of a vendor.
public struct StatusMap: Equatable, Codable, Sendable, ExpressibleByDictionaryLiteral {
    private let statuses: [String: CloudAgentStatus]

    public init(_ statuses: [String: CloudAgentStatus]) { self.statuses = statuses }

    public init(dictionaryLiteral elements: (String, CloudAgentStatus)...) {
        self.init(Dictionary(elements, uniquingKeysWith: { $1 }))
    }

    public init(from decoder: any Decoder) throws {
        self.init(try decoder.singleValueContainer().decode([String: CloudAgentStatus].self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(statuses)
    }

    /// The words that mean this status, by name.
    public func words(for status: CloudAgentStatus) -> [String] {
        statuses.filter { $0.value == status }.keys.sorted()
    }

    var words: [String] { statuses.keys.sorted() }

    func knows(_ word: String) -> Bool { statuses[word] != nil }

    /// Words that are not in the map are ignored. Unknown when none is left, or when they contradict each other.
    public func status(of words: some Sequence<String>) -> CloudAgentStatus {
        let found = Set(words.compactMap { statuses[$0] })
        return found.count == 1 ? found.first ?? .unknown : .unknown
    }
}
