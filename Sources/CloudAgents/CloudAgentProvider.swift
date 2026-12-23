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

    /// Starts with the current agents, gives them again each time the provider answers, changed or not, and goes on
    /// after a failure, until its reader stops.
    func events() -> AsyncStream<CloudAgentEvent>
}

extension CloudAgentProvider {
    /// The `events` of a provider that can only be asked again and again: the result of every poll, as an answer says
    /// when the provider last spoke.
    public func polled(at pace: PollingPace) -> AsyncStream<CloudAgentEvent> {
        AsyncStream { continuation in
            let task = Task {
                while !Task.isCancelled {
                    let event: CloudAgentEvent
                    do throws(CloudAgentError) {
                        event = .agents(try await list())
                    } catch {
                        event = .failed(error)
                    }
                    // A poll that was stopped says nothing of the provider.
                    if Task.isCancelled { break }
                    continuation.yield(event)
                    switch event {
                    case .failed(.tooManyRequests(let until?)):
                        // A broken header can give any date at all, which must neither crash nor stop all polls.
                        let asked = until.timeIntervalSinceNow
                        await pace.pause(atLeast: .seconds(asked > 0 ? min(asked, 3600) : 0))
                    case .failed(.tooManyRequests): await pace.pause(slowly: true)
                    default: await pace.pause()
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

public enum CloudAgentEvent: Equatable, Sendable {
    /// Every agent of the provider, in place of those before. The same ones again say that it was heard again.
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
    /// Until when to wait, if the provider says it.
    case tooManyRequests(until: Date?)
    /// An answer that we cannot use.
    case badAnswer(String)

    public var errorDescription: String? {
        switch self {
        case .notAllowed: "The provider refused the token"
        case .notFound: "The provider does not know this agent or this project"
        case .unsupported(let what): "This provider does not support \(what)"
        case .unreachable(let reason): "Cannot reach the provider: \(reason)"
        case .tooManyRequests: "The provider asks to wait"
        case .badAnswer(let reason): "The provider gave an unexpected answer: \(reason)"
        }
    }
}
