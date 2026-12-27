import CloudAgents
import Foundation
import Observation

/// The quota of each agent program, as last read, for as long as the app runs.
@MainActor
@Observable
final class AgentQuotas {
    struct Reading: Equatable {
        var windows: [QuotaWindow] = []
        /// When these windows were read. Nil before any.
        var readAt: Date?
        /// The last try failed.
        var hasFailed = false
    }

    typealias Reader = @Sendable (AgentProgram, [String: String]) async throws -> [QuotaWindow]

    /// A program is not asked again sooner, also when the agents change.
    private static let age: TimeInterval = 300

    private(set) var readings: [AgentProgram: Reading] = [:]
    /// When the last try of each program started, failed or not.
    @ObservationIgnored private var tried: [AgentProgram: Date] = [:]
    private let pace: PollingPace
    private let now: @Sendable () -> Date
    private let read: Reader

    init(
        pace: PollingPace = PollingPace(visible: .seconds(300), hidden: .seconds(1800)),
        now: @escaping @Sendable () -> Date = { Date() },
        read: @escaping Reader = { try await QuotaReader.read($0, environment: $1) }
    ) {
        (self.pace, self.now, self.read) = (pace, now, read)
    }

    /// Reads these programs, one after the other, until cancelled. Without any, starts nothing.
    func follow(_ programs: Set<AgentProgram>, environment: @escaping @Sendable () async -> [String: String]) async {
        guard !programs.isEmpty else { return }
        while !Task.isCancelled {
            for program in QuotaReader.agents where programs.contains(program) {
                await readIfDue(program, environment)
            }
            dropPast()
            await pace.pause()
        }
    }

    func setHidden(_ isHidden: Bool) { pace.setHidden(isHidden) }

    private func readIfDue(_ program: AgentProgram, _ environment: @Sendable () async -> [String: String]) async {
        let start = now()
        if let last = tried[program], start.timeIntervalSince(last) < Self.age { return }
        let variables = await environment()
        guard !Task.isCancelled else { return }
        let windows = try? await read(program, variables)
        // Cut off: what came says nothing.
        guard !Task.isCancelled else { return }
        tried[program] = start
        var reading = readings[program] ?? Reading()
        reading.hasFailed = windows == nil
        // None can also mean that the program could not get them: the former ones stay.
        if let windows, !windows.isEmpty { (reading.windows, reading.readAt) = (windows, now()) }
        readings[program] = reading
    }

    /// The figure of a window that has started again is no longer true.
    private func dropPast() {
        let now = now()
        for (program, reading) in readings {
            var kept = reading
            kept.windows.removeAll { window in window.resetsAt.map { $0 <= now } ?? false }
            if kept != reading { readings[program] = kept }
        }
    }
}
