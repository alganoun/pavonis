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
    }

    public let id: ID
    public var name: String
    public var status: CloudAgentStatus
    public var repository: Repository
    public var branch: String?
    /// The merge request or pull request.
    public var changeURL: URL?
    /// The agent, or the issue it works on.
    public var webURL: URL
    public var lastMessage: String?
    public var updatedAt: Date

    public init(
        id: ID, name: String, status: CloudAgentStatus, repository: Repository, branch: String? = nil,
        changeURL: URL? = nil, webURL: URL, lastMessage: String? = nil, updatedAt: Date
    ) {
        (self.id, self.name, self.status, self.repository) = (id, name, status, repository)
        (self.branch, self.changeURL, self.webURL) = (branch, changeURL, webURL)
        (self.lastMessage, self.updatedAt) = (lastMessage, updatedAt)
    }
}
