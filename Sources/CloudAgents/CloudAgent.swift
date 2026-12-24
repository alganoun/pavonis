import Foundation

/// A repository on a forge.
public struct Repository: Hashable, Decodable, Sendable {
    /// Without a scheme: `gitlab.com`.
    public let host: String
    /// With its groups: `group/subgroup/project`.
    public let project: String

    public init(host: String, project: String) {
        (self.host, self.project) = (host, project)
    }

    private enum CodingKeys: CodingKey { case host, project }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        host = try container.decode(String.self, forKey: .host)
        project = try container.decode(String.self, forKey: .project)
        func reject(_ key: CodingKeys, _ reason: String) -> DecodingError {
            .dataCorruptedError(forKey: key, in: container, debugDescription: reason)
        }
        for (key, value) in [(CodingKeys.host, host), (.project, project)] where value.allSatisfy(\.isWhitespace) {
            throw reject(key, "Must not be blank")
        }
        if host.contains("/") { throw reject(.host, "Must be a host name, without a scheme or a path") }
        if project.hasPrefix("/") || project.hasSuffix("/") {
            throw reject(.project, "Must not start or end with a slash")
        }
    }
}

/// Who runs an agent.
public enum CloudService: Sendable {
    /// A bot that labels start on a GitLab project.
    case gitLab
    /// Cursor, with the key of the user.
    case cursor
}

/// An agent that runs on someone else's machine, in the same words whatever runs it.
public struct CloudAgent: Equatable, Sendable, Identifiable {
    public struct ID: Hashable, Sendable {
        /// The `name` of its provider.
        public let provider: String
        /// What the provider calls it. Unique within the provider only.
        public let key: String

        public init(provider: String, key: String) {
            (self.provider, self.key) = (provider, key)
        }

        public var service: CloudService { provider == CursorProvider.name ? .cursor : .gitLab }
    }

    /// What the agent wrote.
    public struct Message: Equatable, Sendable {
        public var text: String
        /// The name that people see.
        public var author: String?
        public var date: Date?

        public init(text: String, author: String? = nil, date: Date? = nil) {
            (self.text, self.author, self.date) = (text, author, date)
        }
    }

    /// A status, and when the agent came to it.
    public struct Step: Equatable, Sendable {
        public var status: CloudAgentStatus
        public var date: Date

        public init(status: CloudAgentStatus, date: Date) {
            (self.status, self.date) = (status, date)
        }
    }

    public let id: ID
    public var name: String
    public var status: CloudAgentStatus
    public var repository: Repository
    public var branch: String?
    /// The merge request or pull request.
    public var changeURL: URL?
    /// The agent at its provider, or the issue it works on.
    public var webURL: URL
    public var lastMessage: Message?
    public var updatedAt: Date
    /// Oldest first.
    public var history: [Step]
    /// All those of its issue. Empty without an issue.
    public var labels: [String]
    /// When the user last asked for it, by adding the trigger label or with a message.
    public var startedAt: Date?

    public init(
        id: ID, name: String, status: CloudAgentStatus, repository: Repository, branch: String? = nil,
        changeURL: URL? = nil, webURL: URL, lastMessage: Message? = nil, updatedAt: Date, history: [Step] = [],
        labels: [String] = [], startedAt: Date? = nil
    ) {
        (self.id, self.name, self.status, self.repository) = (id, name, status, repository)
        (self.branch, self.changeURL, self.webURL) = (branch, changeURL, webURL)
        (self.lastMessage, self.updatedAt) = (lastMessage, updatedAt)
        (self.history, self.labels, self.startedAt) = (history, labels, startedAt)
    }
}
