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
    public var description: String?
    /// Nil in what was kept before Pavonis read it.
    public var state: String?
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

    /// The web address of its project: what comes before the ticket in its own.
    public var projectPage: URL? { webUrl.before(["/-/issues/", "/-/work_items/", "/issues/"]) }
}

extension URL {
    /// What comes before the first of these marks that it holds.
    fileprivate func before(_ marks: [String]) -> URL? {
        for mark in marks {
            if let place = absoluteString.range(of: mark, options: .backwards) {
                return URL(string: String(absoluteString[..<place.lowerBound]))
            }
        }
        return nil
    }
}

public struct Comment: Codable, Equatable, Sendable, Identifiable {
    public let id: Int
    public var body: String
    public var author: Person
    public var createdAt: Date
    /// Written by GitLab itself, such as a change of labels.
    public var system: Bool
}

/// The comments of a ticket.
public struct Comments: Equatable, Sendable {
    public var items: [Comment]
    /// How many GitLab gave in a form that cannot be read.
    public var unreadable: Int

    public init(items: [Comment], unreadable: Int = 0) { (self.items, self.unreadable) = (items, unreadable) }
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
    public var author: Person?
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
    /// Another project than the target for one that comes from a fork.
    var sourceProjectId: Int?
    var targetProjectId: Int?
    public var author: Person?
    public var assignees: [Person]?
    /// Nil in what was kept before Pavonis read it.
    public var createdAt: Date?
    /// Nil, as the next one, in what was kept before Pavonis read it.
    public var reviewers: [Person]?
    /// In the words of GitLab. `readiness` says what they mean.
    var detailedMergeStatus: String?
    /// The last commit of the source branch. Nil, as the next four, when GitLab does not say.
    var sha: String?
    var squash: Bool?
    /// Whether it would be squashed, the rule of the project counted. Only newer servers say it.
    var squashOnMerge: Bool?
    var forceRemoveSourceBranch: Bool?
    var shouldRemoveSourceBranch: Bool?
    public var updatedAt: Date
    public var webUrl: URL

    /// The web address of its project.
    public var projectPage: URL? { webUrl.before(["/-/merge_requests/", "/merge_requests/"]) }
}

/// One change of the labels of a ticket.
public struct LabelEvent: Decodable, Equatable, Sendable, Identifiable {
    public struct Name: Decodable, Equatable, Sendable {
        public var name: String
    }

    public let id: Int
    public var user: Person?
    public var createdAt: Date
    /// Nil once the label was deleted.
    public var label: Name?
    /// `add` or `remove`.
    public var action: String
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
    /// Nil also in what was kept before Pavonis read it.
    public var inbox: Inbox?
    /// Why a part of the inbox is not from this reading. Not kept on the disk: the next reading tells again.
    public var inboxProblem: GitLabProblem? = nil

    private enum CodingKeys: CodingKey {
        case project, readAt, issues, labels, members, epics, mergeRequests, me, inbox
    }
}

/// The JSON of GitLab, for its answers and for the cache.
public enum GitLabJSON {
    private static let withFractions = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    public static func decoder() -> JSONDecoder {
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
