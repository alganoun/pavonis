import Foundation

/// What the settings file says of one repository: its agents are started by labels, by Cursor, or by both.
///
/// ```json
/// { "host": "gitlab.com", "project": "group/project", "cursor": { "startingBranch": "main" } }
/// ```
///
/// The keys of the labels are those of `LabelConfig`, beside `cursor`.
public struct CloudSettings: Equatable, Codable, Sendable {
    public let repository: Repository
    public let labels: LabelConfig?
    public let cursor: CursorConfig?

    private enum CodingKeys: CodingKey { case cursor }

    /// Its repository is already another entry of the file.
    public struct AlreadyThere: Error, Equatable {}

    public init(repository: Repository, labels: LabelConfig? = nil, cursor: CursorConfig? = nil) {
        (self.repository, self.labels, self.cursor) = (repository, labels, cursor)
    }

    public init(from decoder: any Decoder) throws {
        repository = try Repository(from: decoder)
        cursor = try decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(CursorConfig.self, forKey: .cursor)
        // One label key without the others is a mistake to be told, not a repository without labels.
        let hasLabels = try LabelConfig.isStarted(in: decoder)
        labels = cursor == nil || hasLabels ? try LabelConfig(from: decoder) : nil
    }

    public func encode(to encoder: any Encoder) throws {
        try repository.encode(to: encoder)
        try labels?.encode(to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(cursor, forKey: .cursor)
    }

    /// Where the settings file of a session of Herdr Core is, under the home folder.
    public static func file(session: String, home: String) -> URL {
        URL(filePath: home).appending(path: "Library/Application Support/Pavonis/Cloud agents/\(session).json")
    }

    /// The settings file: a list, with one entry for each repository.
    public static func read(_ file: URL) throws -> [CloudSettings] {
        try JSONDecoder().decode([CloudSettings].self, from: Data(contentsOf: file))
    }

    /// Puts `new` in the place of the entry of `old`, or at the end without one, and gives the new list. Nil takes the
    /// entry out. The other entries are read again first, and a file that cannot be read is left as it is.
    public static func replace(_ old: Repository?, with new: CloudSettings?, in file: URL) throws -> [CloudSettings] {
        var list: [CloudSettings] = []
        do { list = try read(file) } catch CocoaError.fileReadNoSuchFile {}
        if let new, new.repository != old, list.contains(where: { $0.repository == new.repository }) {
            throw AlreadyThere()
        }
        let place = list.firstIndex { $0.repository == old } ?? list.count
        list.removeAll { $0.repository == old }
        if let new { list.insert(new, at: place) }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(list)
        // What Pavonis could not read back must never take the place of what it can.
        list = try JSONDecoder().decode([CloudSettings].self, from: data)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
        return list
    }
}

/// How Cursor works on one repository.
public struct CursorConfig: Equatable, Codable, Sendable {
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
