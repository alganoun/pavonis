import CloudAgents
import FakeGitLab
import FakeServer
import Foundation
import GitLab
import Testing

/// Following the agents of the made-up project poll after poll, on a clock of the test.
@Suite(.timeLimit(.minutes(1))) struct GitLabFollowingTests {
    private let clock = ManualClock()

    private func events(_ server: FakeGitLab) throws -> AsyncStream<CloudAgentEvent>.Iterator {
        try GitLabLabelProvider(
            config: agentsConfig(host: server.host), token: server.token, session: server.session,
            pace: PollingPace(clock: clock), now: { FakeGitLab.now }
        ).events().makeAsyncIterator()
    }

    /// The next poll, after the pause.
    private func next(
        _ events: inout AsyncStream<CloudAgentEvent>.Iterator, after pause: Duration = .seconds(60)
    ) async throws -> CloudAgentEvent {
        try await clock.sleeping()
        clock.advance(by: pause)
        return try #require(await events.next())
    }

    private func asked(_ server: FakeGitLab, since mark: Int) -> [String] {
        server.requests.dropFirst(mark).map(\.path)
    }

    @Test func aPollWhereNothingChangedAsksOnlyForTheSearches() async throws {
        try await FakeGitLab.with(agents: true) { server in
            var events = try events(server)
            let first = try #require(await events.next()?.agents)
            let mark = server.requests.count
            #expect(try await next(&events).agents == first)
            let again = server.requests.dropFirst(mark)
            // Two labels, open and closed.
            #expect(again.count == 4)
            #expect(again.allSatisfy { $0.path.hasSuffix("/issues") && $0.query["labels"] != nil })
        }
    }

    @Test func readsAgainOnlyTheIssueThatChanged() async throws {
        try await FakeGitLab.with(agents: true) { server in
            var events = try events(server)
            _ = await events.next()
            let mark = server.requests.count
            server.change(1812, to: ["labels": ["agent::done", "cloud-agent"]])
            let agents = try #require(await next(&events).agents)
            #expect(agents.first { $0.id.key == "1812" }?.status == .finished)
            #expect(agents.map(\.id.key) == ["1830", "1829", "1812"])
            let ofIssues = asked(server, since: mark).filter { !$0.hasSuffix("/issues") }
            #expect(ofIssues.count == 3 && ofIssues.allSatisfy { $0.contains("/issues/1812/") }, "\(ofIssues)")
        }
    }

    @Test func dropsAnAgentThatIsNoLongerListed() async throws {
        try await FakeGitLab.with(agents: true) { server in
            var events = try events(server)
            _ = await events.next()
            server.change(1812, to: ["labels": [String]()])
            #expect(try await next(&events).agents?.map(\.id.key) == ["1830", "1829"])
        }
    }

    @Test func waitsUntilTheServerAllows() async throws {
        try await FakeGitLab.with(agents: true) { server in
            server.answers { _ in .status(429, headers: ["Retry-After": "600"]) }
            var events = try events(server)
            guard case .tooManyRequests(until: .some)? = await events.next()?.failure else {
                Issue.record("No time to wait until")
                return
            }
            try await clock.sleeping { $0.count == 1 && $0[0] > .seconds(590) && $0[0] <= .seconds(600) }
            let mark = server.requests.count
            server.answers { _ in .project }
            clock.advance(by: .seconds(590))
            #expect(clock.delays.count == 1 && server.requests.count == mark, "longer than the interval")
            clock.advance(by: .seconds(10))
            #expect(await events.next()?.agents?.count == 3)
        }
    }

    @Test func asksAsSlowlyAsWhenHiddenIfTheServerSaysNoTime() async throws {
        try await FakeGitLab.with(agents: true) { server in
            server.answers { _ in .status(429) }
            var events = try events(server)
            #expect(await events.next()?.failure == .tooManyRequests(until: nil))
            try await clock.sleeping { $0 == [.seconds(300)] }
        }
    }

    @Test(arguments: [("1e300", 3600), ("inf", 3600), ("nan", 60), ("-100", 60)])
    func aBrokenRetryAfterNeitherCrashesNorStopsThePolls(header: String, seconds: Int) async throws {
        try await FakeGitLab.with(agents: true) { server in
            server.answers { _ in .status(429, headers: ["Retry-After": header]) }
            var events = try events(server)
            guard case .tooManyRequests? = await events.next()?.failure else {
                Issue.record("Not told to wait")
                return
            }
            try await clock.sleeping { $0 == [.seconds(seconds)] }
            server.answers { _ in .project }
            #expect(try await next(&events, after: .seconds(seconds)).agents?.count == 3)
        }
    }

    @Test func aLostConnectionIsAFailureAtEachPollAndNeverAFinishedAgent() async throws {
        try await FakeGitLab.with(agents: true) { server in
            var events = try events(server)
            let before = try #require(await events.next()?.agents)
            server.answers { _ in .failure(.networkConnectionLost) }
            for _ in 1...3 { #expect(try #require(await next(&events).failure).isUnreachable) }
            server.answers { _ in .project }
            #expect(try await next(&events).agents == before)
        }
    }
}
