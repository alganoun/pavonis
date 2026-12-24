import Foundation
import Synchronization

/// How often the forges are asked, one pace for all the providers: less often while nobody sees the window.
public final class PollingPace: Sendable {
    private struct State {
        var isHidden = false
        var sleeps: [UUID: Task<Void, Never>] = [:]
        var watchers: [UUID: AsyncStream<Bool>.Continuation] = [:]
    }

    private let visible: Duration
    private let hidden: Duration
    /// Since the pace was made.
    private let now: @Sendable () -> Duration
    private let sleep: @Sendable (_ until: Duration, _ tolerance: Duration) async throws -> Void
    private let state = Mutex(State())

    /// `ContinuousClock` runs while the Mac sleeps, so an old answer is asked again on waking.
    public init(
        visible: Duration = .seconds(60), hidden: Duration = .seconds(300),
        clock: some Clock<Duration> = ContinuousClock()
    ) {
        (self.visible, self.hidden) = (visible, hidden)
        let origin = clock.now
        now = { origin.duration(to: clock.now) }
        sleep = { try await clock.sleep(until: origin.advanced(by: $0), tolerance: $1) }
    }

    public func setHidden(_ isHidden: Bool) {
        state.withLock { state in
            guard state.isHidden != isHidden else { return }
            state.isHidden = isHidden
            // Each pause works out its end again.
            for sleep in state.sleeps.values { sleep.cancel() }
            for watcher in state.watchers.values { watcher.yield(isHidden) }
        }
    }

    /// Does the work while the window is seen: it is cancelled when the window is hidden, and starts over when it is seen
    /// again. Returns once the work has ended by itself, or when the task is cancelled.
    func whileVisible(_ work: @escaping @Sendable () async -> Void) async {
        let id = UUID()
        let (changes, watcher) = AsyncStream.makeStream(of: Bool.self, bufferingPolicy: .bufferingNewest(1))
        state.withLock { state in
            state.watchers[id] = watcher
            watcher.yield(state.isHidden)
        }
        defer { state.withLock { $0.watchers[id] = nil } }
        var working: Task<Void, Never>?
        for await isHidden in changes {
            working?.cancel()
            working =
                isHidden
                ? nil
                : Task {
                    await work()
                    if !Task.isCancelled { watcher.finish() }
                }
        }
        working?.cancel()
    }

    /// Ends the current interval after now, or `least` after it if that is later. `slowly` takes the interval of a
    /// hidden window. A change of `setHidden` moves the end, still counted from the start. Returns early only when the
    /// task is cancelled.
    public func pause(atLeast least: Duration = .zero, slowly: Bool = false) async {
        let (id, start) = (UUID(), now())
        defer { state.withLock { $0.sleeps[id] = nil } }
        while !Task.isCancelled {
            // Under the lock, so that no change is lost between the end and the sleep until it.
            let sleeping: Task<Void, Never>? = state.withLock { state in
                let wait = max(least, slowly || state.isHidden ? hidden : visible)
                let end = start + wait
                guard now() < end else { return nil }
                // macOS can group the wake-ups that have some room.
                let task = Task { [sleep] in _ = try? await sleep(end, wait / 10) }
                state.sleeps[id] = task
                return task
            }
            guard let sleeping else { return }
            await withTaskCancellationHandler {
                await sleeping.value
            } onCancel: {
                sleeping.cancel()
            }
        }
    }
}
