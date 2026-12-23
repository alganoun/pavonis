import CloudAgents
import FakeServer
import Testing

@Suite(.timeLimit(.minutes(1))) struct PollingPaceTests {
    private let clock = ManualClock()

    private func paused(
        _ pace: PollingPace, atLeast least: Duration = .zero, slowly: Bool = false
    ) -> Task<Void, Never> {
        Task { await pace.pause(atLeast: least, slowly: slowly) }
    }

    /// Waits for the end of the pause, not for ever.
    private func ends(_ pause: Task<Void, Never>) async {
        let limit = Task {
            try await Task.sleep(for: .seconds(10))
            Issue.record("The pause does not end")
            pause.cancel()
        }
        await pause.value
        limit.cancel()
    }

    @Test(arguments: [(false, 60), (true, 300)])
    func lastsTheIntervalOfTheWindow(isHidden: Bool, seconds: Int) async throws {
        let pace = PollingPace(clock: clock)
        pace.setHidden(isHidden)
        let pause = paused(pace)
        try await clock.sleeping { $0 == [.seconds(seconds)] }
        clock.advance(by: .seconds(seconds - 1))
        #expect(clock.delays == [.seconds(1)], "still asleep")
        clock.advance(by: .seconds(1))
        await ends(pause)
        #expect(clock.delays == [])
    }

    @Test func aWindowShownAgainSoonWaitsForTheRestOfTheShortInterval() async throws {
        let pace = PollingPace(clock: clock)
        pace.setHidden(true)
        let pause = paused(pace)
        try await clock.sleeping { $0 == [.seconds(300)] }
        clock.advance(by: .seconds(30))
        pace.setHidden(false)
        try await clock.sleeping { $0 == [.seconds(30)] }
        clock.advance(by: .seconds(29))
        #expect(clock.delays == [.seconds(1)])
        clock.advance(by: .seconds(1))
        await ends(pause)
    }

    @Test func aWindowShownAgainLateEndsThePauseAtOnce() async throws {
        let pace = PollingPace(clock: clock)
        pace.setHidden(true)
        let pause = paused(pace)
        try await clock.sleeping()
        clock.advance(by: .seconds(90))
        pace.setHidden(false)
        await ends(pause)
        #expect(clock.delays == [])
    }

    @Test func aWindowHiddenDuringAPauseLengthensIt() async throws {
        let pace = PollingPace(clock: clock)
        let pause = paused(pace)
        try await clock.sleeping()
        clock.advance(by: .seconds(30))
        pace.setHidden(true)
        try await clock.sleeping { $0 == [.seconds(270)] }
        pause.cancel()
        await ends(pause)
    }

    @Test func endsAtOnceWhenItsTaskIsCancelled() async throws {
        let pace = PollingPace(clock: clock)
        let pause = paused(pace)
        try await clock.sleeping()
        pause.cancel()
        await ends(pause)
        #expect(clock.delays == [])
    }

    @Test func aLongerWaitOrASlowOneHoldsWhateverTheWindow() async throws {
        let pace = PollingPace(clock: clock)
        let (long, slow) = (paused(pace, atLeast: .seconds(600)), paused(pace, slowly: true))
        try await clock.sleeping { $0 == [.seconds(300), .seconds(600)] }
        pace.setHidden(true)
        pace.setHidden(false)
        try await clock.sleeping { $0 == [.seconds(300), .seconds(600)] }
        clock.advance(by: .seconds(600))
        await ends(long)
        await ends(slow)
    }
}
