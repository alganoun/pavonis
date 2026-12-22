import Foundation

// What GitLab says, with its names. The cache keeps the same form.

public struct Person: Codable, Equatable, Sendable, Identifiable {
    public let id: Int
    public var username: String
    public var name: String
}

public struct Label: Codable, Equatable, Sendable, Identifiable {
    public let id: Int
    public var name: String
    /// `#RRGGBB`.
    public var color: String
    public var description: String?
}

public struct Milestone: Codable, Equatable, Sendable, Identifiable {
    public let id: Int
    public var iid: Int
    public var title: String
    /// `YYYY-MM-DD`: a day, without a time zone.
    public var dueDate: String?
}

public struct Issue: Codable, Equatable, Sendable, Identifiable {
    /// The epic, as an issue names it.
    public struct Parent: Codable, Equatable, Sendable {
        public let id: Int
        public var iid: Int
        public var title: String
    }

    public let id: Int
    /// The number that people see: `#1842`.
    public let iid: Int
    public var title: String
    public var description: String?
    public var state: String
    public var labels: [String]
    public var assignees: [Person]
    public var author: Person?
    public var milestone: Milestone?
    public var epic: Parent?
    /// `YYYY-MM-DD`.
    public var dueDate: String?
    public var createdAt: Date
    public var updatedAt: Date
    public var closedAt: Date?
    public var webUrl: URL
    public var userNotesCount: Int?
    public var mergeRequestsCount: Int?

    public var isClosed: Bool { state == "closed" }
}

public struct Comment: Codable, Equatable, Sendable, Identifiable {
    public let id: Int
    public var body: String
    public var author: Person
    public var createdAt: Date
    /// Written by GitLab itself, such as a change of labels.
    public var system: Bool
}

public struct Epic: Codable, Equatable, Sendable, Identifiable {
    public let id: Int
    public var iid: Int
    public var title: String
    public var description: String?
    public var state: String
    public var labels: [String]
    /// `YYYY-MM-DD`.
    public var dueDate: String?
    public var webUrl: URL
}

public struct MergeRequest: Codable, Equatable, Sendable, Identifiable {
    public let id: Int
    /// The number that people see: `!328`.
    public let iid: Int
    public var title: String
    public var description: String?
    public var state: String
    public var draft: Bool?
    public var sourceBranch: String
    public var targetBranch: String
    public var author: Person?
    public var assignees: [Person]?
    public var updatedAt: Date
    public var webUrl: URL
}

/// Everything known of a project after one reading.
public struct Tickets: Codable, Equatable, Sendable {
    public var project: GitLabProject
    public var readAt: Date
    public var issues: [Issue]
    public var labels: [Label]
    /// Nil, here and below, when the project does not have them or does not show them to this user.
    public var members: [Person]?
    public var epics: [Epic]?
    public var mergeRequests: [MergeRequest]?
    /// Whose token read them.
    public var me: Person?
}

/// The JSON of GitLab, for its answers and for the cache.
enum GitLabJSON {
    private static let withFractions = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            if let date = (try? withFractions.parse(text)) ?? (try? Date.ISO8601FormatStyle().parse(text)) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "not a date")
        }
        return decoder
    }

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(withFractions))
        }
        return encoder
    }
}
