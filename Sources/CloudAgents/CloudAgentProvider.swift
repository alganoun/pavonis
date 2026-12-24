import Foundation

/// Where cloud agents come from: a forge where labels start them, or the API of a vendor.
/// It gives the agents of the user only.
public protocol CloudAgentProvider: Sendable {
    /// Unique among the providers in use.
    var name: String { get }

    func list() async throws(CloudAgentError) -> [CloudAgent]
    func get(_ id: CloudAgent.ID) async throws(CloudAgentError) -> CloudAgent
    /// The same one once more after a failure starts no second agent.
    func launch(_ launch: CloudAgentLaunch) async throws(CloudAgentError) -> CloudAgent
    /// Gives a message to an agent and has it go on. Once more after a failure, it does only what is missing.
    func followUp(_ id: CloudAgent.ID, message: String) async throws(CloudAgentError)

    /// Starts with the current agents, gives them again each time the provider answers, changed or not, and goes on
    /// after a failure, until its reader stops.
    func events() -> AsyncStream<CloudAgentEvent>
}

extension CloudAgentProvider {
    /// The `events` of a provider that can only be asked again and again: the result of every poll, as an answer says
    /// when the provider last spoke. `rest` is what comes between an answer and the next poll, in place of the pace.
    public func polled(
        at pace: PollingPace, rest: (@Sendable () async -> Void)? = nil
    ) -> AsyncStream<CloudAgentEvent> {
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
                    case .agents: if let rest { await rest() } else { await pace.pause() }
                    case .failed: await pace.pause()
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
public struct CloudAgentLaunch: Hashable, Sendable {
    public enum Work: Hashable, Sendable {
        /// The number of an issue that says what to do.
        case issue(Int)
        /// `startingRef` is a branch, a tag or a commit. Nil for the one of the settings, else the default branch.
        case prompt(String, startingRef: String?)
    }

    /// What tells it from another one with the same words. A second try has the same.
    public let id = UUID()
    public var repository: Repository
    public var work: Work
    /// How to call the agent, for a provider that takes a name. Nil to let it choose.
    public var name: String?

    public init(repository: Repository, work: Work, name: String? = nil) {
        (self.repository, self.work, self.name) = (repository, work, name)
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
    /// The provider understood what was asked and said no, in its own words: nothing was started.
    case refused(String)
    /// Someone else's agent is at work there: nothing was sent.
    case busy
    /// The agent is no longer as it was last given: nothing was sent.
    case changed
    /// The message is there, but the agent was not started again.
    indirect case onlyPublished(CloudAgentError)

    /// Whether what was sent may have been taken all the same.
    public var mayHaveArrived: Bool {
        switch self {
        case .unreachable, .badAnswer: true
        default: false
        }
    }

    public var errorDescription: String? {
        switch self {
        case .notAllowed: "The provider refused the token"
        case .notFound: "The provider does not know this agent or this project"
        case .unsupported(let what): "This provider does not support \(what)"
        case .unreachable(let reason): "Cannot reach the provider: \(reason)"
        case .tooManyRequests: "The provider asks to wait"
        case .badAnswer(let reason): "The provider gave an unexpected answer: \(reason)"
        case .refused(let reason): "The provider refused: \(reason)"
        case .busy: "Another agent is at work there"
        case .changed: "The agent has changed since"
        case .onlyPublished(let reason): "The message is there, but the agent did not start again: \(reason)"
        }
    }
}
