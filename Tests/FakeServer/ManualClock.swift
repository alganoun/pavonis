import Foundation
import Synchronization

/// A clock that only a test moves.
public final class ManualClock: Clock, Sendable {
    public struct Instant: InstantProtocol {
        /// Since the clock was made.
        public var elapsed = Duration.zero

        public func advanced(by duration: Duration) -> Instant { Instant(elapsed: elapsed + duration) }
        public func duration(to other: Instant) -> Duration { other.elapsed - elapsed }
        public static func < (one: Instant, other: Instant) -> Bool { one.elapsed < other.elapsed }
    }

    /// What the test waited for did not happen.
    public struct NeverAsleep: Error {
        public let delays: [Duration]
    }

    private struct State {
        var now = Instant()
        var made = 0
        var sleepers: [Int: (deadline: Instant, wake: CheckedContinuation<Void, any Error>)] = [:]
    }

    private let state = Mutex(State())

    public init() {}

    public var now: Instant { state.withLock { $0.now } }
    public var minimumResolution: Duration { .zero }

    /// How long each sleeper still has to sleep, the shortest first.
    public var delays: [Duration] {
        state.withLock { state in state.sleepers.values.map { state.now.duration(to: $0.deadline) }.sorted() }
    }

    /// Wakes those that are due.
    public func advance(by duration: Duration) {
        let due = state.withLock { state in
            state.now = state.now.advanced(by: duration)
            let now = state.now
            let due = state.sleepers.filter { $0.value.deadline <= now }
            for id in due.keys { state.sleepers[id] = nil }
            return due.values.map(\.wake)
        }
        for wake in due { wake.resume() }
    }

    /// Waits until those that sleep are as expected, somebody by default.
    public nonisolated(nonsending) func sleeping(_ expected: ([Duration]) -> Bool = { !$0.isEmpty }) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !expected(delays) {
            guard ContinuousClock.now < deadline else { throw NeverAsleep(delays: delays) }
            try await Task.sleep(for: .milliseconds(2))
        }
    }

    public func sleep(until deadline: Instant, tolerance: Duration? = nil) async throws {
        let id = state.withLock { state in
            state.made += 1
            return state.made
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (wake: CheckedContinuation<Void, any Error>) in
                state.withLock { state in
                    if Task.isCancelled {
                        wake.resume(throwing: CancellationError())
                    } else if deadline <= state.now {
                        wake.resume()
                    } else {
                        state.sleepers[id] = (deadline, wake)
                    }
                }
            }
        } onCancel: {
            state.withLock { $0.sleepers.removeValue(forKey: id) }?.wake.resume(throwing: CancellationError())
        }
    }
}
