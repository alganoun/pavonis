import Foundation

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
public struct LabelConfig: Equatable, Decodable, Sendable {
    public let repository: Repository
    /// Starts an agent when it is added to an issue.
    public let triggerLabel: String
    /// Optional. It stays on the issue of every agent, whatever its status, and is never a status.
    public let followLabel: String?
    public let statuses: StatusMap
    /// Tells the comments of the agent from those of people.
    public let botMarker: String

    private enum CodingKeys: CodingKey { case host, project, triggerLabel, followLabel, statuses, botMarker }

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
        for (key, value) in [
            (CodingKeys.host, repository.host), (.project, repository.project), (.triggerLabel, triggerLabel),
            (.botMarker, botMarker),
        ] + (followLabel.map { [(.followLabel, $0)] } ?? []) where value.allSatisfy(\.isWhitespace) {
            throw reject(key, "Must not be blank")
        }
        if repository.host.contains("/") { throw reject(.host, "Must be a host name, without a scheme or a path") }
        if repository.project.hasPrefix("/") || repository.project.hasSuffix("/") {
            throw reject(.project, "Must not start or end with a slash")
        }
    }

    /// Where the settings file of a session of Herdr Core is, under the home folder.
    public static func file(session: String, home: String) -> URL {
        URL(filePath: home).appending(path: "Library/Application Support/Pavonis/Cloud agents/\(session).json")
    }

    /// The settings file: a list, with one entry for each repository.
    public static func read(_ file: URL) throws -> [LabelConfig] {
        try JSONDecoder().decode([LabelConfig].self, from: Data(contentsOf: file))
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
}
