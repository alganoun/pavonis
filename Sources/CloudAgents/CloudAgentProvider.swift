import Foundation

/// Where cloud agents come from: a forge where labels start them, or the API of a vendor.
/// It gives the agents of the user only.
public protocol CloudAgentProvider: Sendable {
    /// Unique among the providers in use.
    var name: String { get }

    func list() async throws(CloudAgentError) -> [CloudAgent]
    func get(_ id: CloudAgent.ID) async throws(CloudAgentError) -> CloudAgent
    func launch(_ launch: CloudAgentLaunch) async throws(CloudAgentError) -> CloudAgent
    func followUp(_ id: CloudAgent.ID, message: String) async throws(CloudAgentError)

    /// Starts with the current agents, and goes on after a failure, until its reader stops.
    func events() -> AsyncStream<CloudAgentEvent>
}

public enum CloudAgentEvent: Equatable, Sendable {
    /// Every agent of the provider, in place of those before.
    case agents([CloudAgent])
    /// The provider could not be followed. This says nothing about its agents: keep the last ones.
    case failed(CloudAgentError)
}

/// What to start. A provider refuses work that it cannot do with `unsupported`.
public struct CloudAgentLaunch: Equatable, Sendable {
    public enum Work: Equatable, Sendable {
        /// The number of an issue that says what to do.
        case issue(Int)
        /// `startingRef` is a branch, a tag or a commit. Nil for the default branch.
        case prompt(String, startingRef: String?)
    }

    public var repository: Repository
    public var work: Work

    public init(repository: Repository, work: Work) {
        (self.repository, self.work) = (repository, work)
    }
}

public enum CloudAgentError: Error, Equatable, LocalizedError {
    /// The token is missing, has expired or lacks a right.
    case notAllowed
    case notFound
    case unsupported(String)
    /// No answer.
    case unreachable(String)
    /// An answer that we cannot use.
    case badAnswer(String)

    public var errorDescription: String? {
        switch self {
        case .notAllowed: "The provider refused the token"
        case .notFound: "The provider does not know this agent"
        case .unsupported(let what): "This provider does not support \(what)"
        case .unreachable(let reason): "Cannot reach the provider: \(reason)"
        case .badAnswer(let reason): "The provider gave an unexpected answer: \(reason)"
        }
    }
}
