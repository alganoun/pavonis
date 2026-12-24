import Foundation

/// What the settings file says of one repository: its agents are started by labels, by Cursor, or by both.
///
/// ```json
/// { "host": "gitlab.com", "project": "group/project", "cursor": { "startingBranch": "main" } }
/// ```
///
/// The keys of the labels are those of `LabelConfig`, beside `cursor`.
public struct CloudSettings: Equatable, Decodable, Sendable {
    public let repository: Repository
    public let labels: LabelConfig?
    public let cursor: CursorConfig?

    private enum CodingKeys: CodingKey { case cursor }

    public init(from decoder: any Decoder) throws {
        repository = try Repository(from: decoder)
        cursor = try decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(CursorConfig.self, forKey: .cursor)
        // One label key without the others is a mistake to be told, not a repository without labels.
        let hasLabels = try LabelConfig.isStarted(in: decoder)
        labels = cursor == nil || hasLabels ? try LabelConfig(from: decoder) : nil
    }

    /// Where the settings file of a session of Herdr Core is, under the home folder.
    public static func file(session: String, home: String) -> URL {
        URL(filePath: home).appending(path: "Library/Application Support/Pavonis/Cloud agents/\(session).json")
    }

    /// The settings file: a list, with one entry for each repository.
    public static func read(_ file: URL) throws -> [CloudSettings] {
        try JSONDecoder().decode([CloudSettings].self, from: Data(contentsOf: file))
    }
}

/// How Cursor works on one repository.
public struct CursorConfig: Equatable, Decodable, Sendable {
    /// The branch that an agent starts from. Nil for the default one of the repository.
    public let startingBranch: String?
    /// Whether Cursor opens a merge request when an agent finishes. It does unless the settings say no.
    public let opensMergeRequest: Bool

    private enum CodingKeys: CodingKey { case startingBranch, opensMergeRequest }

    public init(startingBranch: String? = nil, opensMergeRequest: Bool = true) {
        (self.startingBranch, self.opensMergeRequest) = (startingBranch, opensMergeRequest)
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        startingBranch = try container.decodeIfPresent(String.self, forKey: .startingBranch)
        opensMergeRequest = try container.decodeIfPresent(Bool.self, forKey: .opensMergeRequest) ?? true
        if let startingBranch, startingBranch.isEmpty || startingBranch.contains(where: \.isWhitespace) {
            throw DecodingError.dataCorruptedError(
                forKey: .startingBranch, in: container, debugDescription: "Must be the name of a branch")
        }
    }
}
