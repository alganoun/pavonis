import Foundation
import GitLab

/// How the agents of one repository are started and followed through the labels of its issues.
///
/// ```json
/// {
///   "host": "gitlab.com", "project": "group/project",
///   "triggerLabel": "agent::start",
///   "followLabel": "cloud-agent",
///   "statuses": { "agent::working": "running", "agent::question": "needsInput" },
///   "botMarker": "my-agent"
/// }
/// ```
public struct LabelConfig: Equatable, Codable, Sendable {
    public let repository: Repository
    /// Starts an agent when it is added to an issue.
    public let triggerLabel: String
    /// Optional. It stays on the issue of every agent, whatever its status, and is never a status.
    public let followLabel: String?
    public let statuses: StatusMap
    /// Tells the comments of the agent from those of people.
    public let botMarker: String

    private enum CodingKeys: CodingKey { case triggerLabel, followLabel, statuses, botMarker }

    public init(
        repository: Repository, triggerLabel: String, followLabel: String? = nil, statuses: StatusMap, botMarker: String
    ) {
        (self.repository, self.triggerLabel, self.followLabel) = (repository, triggerLabel, followLabel)
        (self.statuses, self.botMarker) = (statuses, botMarker)
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        repository = try Repository(from: decoder)
        triggerLabel = try container.decode(String.self, forKey: .triggerLabel)
        followLabel = try container.decodeIfPresent(String.self, forKey: .followLabel)
        statuses = try container.decode(StatusMap.self, forKey: .statuses)
        botMarker = try container.decode(String.self, forKey: .botMarker)

        func reject(_ key: CodingKeys, _ reason: String) -> DecodingError {
            .dataCorrupted(.init(codingPath: decoder.codingPath + [key], debugDescription: reason))
        }
        for (key, value) in [(CodingKeys.triggerLabel, triggerLabel), (.botMarker, botMarker)]
            + (followLabel.map { [(.followLabel, $0)] } ?? []) where value.allSatisfy(\.isWhitespace)
        {
            throw reject(key, "Must not be blank")
        }
    }

    /// The keys of the repository are beside the others.
    public func encode(to encoder: any Encoder) throws {
        try repository.encode(to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(triggerLabel, forKey: .triggerLabel)
        try container.encodeIfPresent(followLabel, forKey: .followLabel)
        try container.encode(statuses, forKey: .statuses)
        try container.encode(botMarker, forKey: .botMarker)
    }

    /// Whether an entry of the settings has a key of the labels.
    static func isStarted(in decoder: any Decoder) throws -> Bool {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        return [CodingKeys.triggerLabel, .followLabel, .statuses, .botMarker].contains(where: container.contains)
    }

    /// The labels that find the issues of the agents. The trigger label alone would lose some: a bot may take it off, and
    /// scoped labels such as `agent::start` and `agent::working` replace each other.
    var searchLabels: [String] {
        let others = followLabel.map { [$0] } ?? statuses.words
        return [triggerLabel] + others.filter { $0 != triggerLabel }
    }

    /// A trigger label alone means queued, however long the agent stays silent.
    /// Known labels that contradict each other are not that: they mean unknown.
    public func status(of labels: some Collection<String>) -> CloudAgentStatus {
        let labels = labels.filter { $0 != followLabel }
        if labels.contains(triggerLabel) && !labels.contains(where: statuses.knows) { return .queued }
        return statuses.status(of: labels)
    }

    /// The statuses that the labels of an issue went through, from the first time the trigger label was added.
    func history(of events: [LabelEvent]) -> [CloudAgent.Step] {
        let events = events.sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
        guard let start = events.first(where: { $0.action == "add" && $0.label?.name == triggerLabel })?.createdAt
        else { return [] }
        var labels: Set<String> = []
        var steps: [CloudAgent.Step] = []
        for (index, event) in events.enumerated() {
            // Nil once the label was deleted.
            if let name = event.label?.name {
                if event.action == "add" {
                    // Of the labels of one scope, GitLab keeps one, and does not always say that it took off another.
                    if let scope = Self.scope(of: name) { labels = labels.filter { Self.scope(of: $0) != scope } }
                    labels.insert(name)
                } else {
                    labels.remove(name)
                }
            }
            // What changed at one instant is one change.
            let next = index + 1
            guard event.createdAt >= start, next == events.count || events[next].createdAt > event.createdAt else {
                continue
            }
            let status = status(of: labels)
            // Labels change one by one: what says nothing for a moment was not a step.
            if steps.last?.status == .unknown, status != .unknown { steps.removeLast() }
            if steps.last?.status != status { steps.append(.init(status: status, date: event.createdAt)) }
        }
        return steps
    }

    /// What `agent::working` shares with `agent::done`. Nil for a label without a scope.
    private static func scope(of label: String) -> Substring? {
        label.range(of: "::", options: .backwards).map { label[..<$0.lowerBound] }
    }
}
