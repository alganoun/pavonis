import FakeServer
import Foundation
import GitLab
import Testing

@testable import CloudAgents

/// The provider of Cursor on its made-up server: what it reads, what it sends, and how often.
@Suite(.timeLimit(.minutes(1))) struct CursorProviderTests {
    private let cursor = FakeCursor()
    private let clock = ManualClock()

    private func provider(
        _ repositories: [Repository: CursorConfig]? = nil, key: String = FakeCursor.key, now: Date = FakeCursor.start
    ) throws -> (provider: CursorProvider, pace: PollingPace) {
        let pace = PollingPace(clock: clock)
        let provider = CursorProvider(
            repositories: repositories ?? [atelier: CursorConfig()], key: try #require(GitLabToken(key)),
            server: cursor.server.baseURL, session: cursor.server.session, pace: pace, now: { now })
        return (provider, pace)
    }

    private func id(_ key: String) -> CloudAgent.ID { .init(provider: "cursor", key: key) }

    private func json(_ request: FakeServer.Request?) throws -> NSDictionary {
        let body = try #require(request).body
        return try #require(JSONSerialization.jsonObject(with: body) as? NSDictionary)
    }

    private func eventually(_ what: Testing.Comment, _ isTrue: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !isTrue() {
            try #require(ContinuousClock.now < deadline, what)
            try await Task.sleep(for: .milliseconds(2))
        }
    }

    /// The events until one where this agent has this status.
    private func wait(
        for status: CloudAgentStatus, of key: String, in events: inout AsyncStream<CloudAgentEvent>.Iterator
    ) async throws -> CloudAgent {
        while let event = await events.next() {
            if let agent = event.agents?.first(where: { $0.id.key == key }), agent.status == status { return agent }
        }
        throw CloudAgentError.notFound
    }

    // MARK: Reading

    @Test func readsAnAgentWithItsLastMessageItsRequestAndItsHistory() async throws {
        cursor.add("a1", "FINISHED", result: "Which currency?")
        let asked = FakeCursor.start.addingTimeInterval(600)
        cursor.now(is: asked)
        _ = try await provider().provider.followUpOnceRead(id("a1"), "Euros")
        cursor.now(is: asked.addingTimeInterval(60))
        cursor.move(
            "a1", to: "FINISHED", result: "Done.", branch: "cursor/refund",
            request: "https://forge.test/atelier/web/-/merge_requests/3")
        let agent = try await provider().provider.get(id("a1"))
        #expect(
            agent
                == CloudAgent(
                    id: id("a1"), name: "Refund button", status: .finished, repository: atelier,
                    branch: "cursor/refund",
                    changeURL: try url("https://forge.test/atelier/web/-/merge_requests/3"),
                    webURL: try url("https://cursor.test/agents/a1"),
                    lastMessage: .init(text: "Done.", author: "Cursor", date: asked.addingTimeInterval(60)),
                    updatedAt: asked.addingTimeInterval(60),
                    history: [
                        .init(status: .running, date: FakeCursor.start),
                        .init(status: .finished, date: FakeCursor.start), .init(status: .running, date: asked),
                        .init(status: .finished, date: asked.addingTimeInterval(60)),
                    ], startedAt: asked))
    }

    @Test func everyStatusOfARunIsMappedAndNoneAsksForAnAnswer() async throws {
        let table: [(word: String, status: CloudAgentStatus)] = [
            ("CREATING", .queued), ("RUNNING", .running), ("WAITING_FOR_BACKGROUND_WORK", .running),
            ("FINISHED", .finished), ("ERROR", .error), ("EXPIRED", .error), ("CANCELLED", .cancelled),
            ("EXPLODING", .unknown),
        ]
        for (index, line) in table.enumerated().reversed() { cursor.add("a\(index)", line.word) }
        #expect(try await provider().provider.list().map(\.status) == table.map(\.status))
    }

    @Test func aRunThatGoesOnShowsTheMessageOfTheOneBefore() async throws {
        cursor.add("a1", "FINISHED", result: "Which currency?")
        let provider = try provider().provider
        try await provider.followUpOnceRead(id("a1"), "Euros")
        let agent = try await provider.get(id("a1"))
        #expect(agent.status == .queued && agent.lastMessage?.text == "Which currency?")
    }

    @Test func listsOnlyTheRepositoriesOfTheSettingsHoweverTheyAreWritten() async throws {
        let api = Repository(host: "forge.test", project: "atelier/api")
        cursor.add("elsewhere", in: "https://forge.test/atelier/secret")
        cursor.add("nowhere", in: nil)
        cursor.add("longer", in: "https://forge.test/atelier/web-old")
        cursor.add("a1", in: "https://Forge.test/Atelier/web.git")
        cursor.add("a2", in: "forge.test/atelier/api/")
        let provider = try provider([atelier: CursorConfig(), api: CursorConfig()]).provider
        let agents = try await provider.list()
        #expect(agents.map(\.id.key) == ["a2", "a1"] && agents.map(\.repository) == [api, atelier])
        #expect(!cursor.asked.contains("GET /v1/agents/elsewhere/runs"), "nothing more is read of the others")
        let mark = cursor.requests.count
        _ = try await provider.list()
        #expect(!cursor.asked[mark...].contains { $0.contains("elsewhere") || $0.contains("nowhere") })
        await #expect(throws: CloudAgentError.notFound) { try await provider.get(id("elsewhere")) }
    }

    @Test func readsEveryPageUntilOneWithNothingRecent() async throws {
        cursor.pages(of: 2)
        cursor.now(is: FakeCursor.start.addingTimeInterval(-91 * 86400))
        for index in 0..<4 { cursor.add("old\(index)") }
        cursor.now(is: FakeCursor.start)
        for index in 0..<3 { cursor.add("new\(index)") }
        #expect(try await provider().provider.list().map(\.id.key) == ["new2", "new1", "new0"])
        let lists = cursor.requests.filter { $0.path == "/v1/agents" }
        #expect(lists.map { $0.query["cursor"] } == [nil, "new0", "old2"])
        #expect(lists.allSatisfy { $0.query["includeArchived"] == "false" && $0.query["limit"] == "100" })
    }

    @Test func anAgentThatEndedLongAgoCostsNothingUntilItGoesOn() async throws {
        cursor.add("done", "FINISHED")
        cursor.add("going")
        let provider = try provider(now: FakeCursor.start.addingTimeInterval(3600)).provider
        _ = try await provider.list()
        var mark = cursor.requests.count
        _ = try await provider.list()
        #expect(cursor.asked[mark...] == ["GET /v1/agents", "GET /v1/agents/going/runs"])

        cursor.now(is: FakeCursor.start.addingTimeInterval(3600))
        cursor.move("done", to: "RUNNING")
        mark = cursor.requests.count
        #expect(try await provider.list().map(\.status) == [.running, .running])
        #expect(cursor.asked[mark...].contains("GET /v1/agents/done/runs"))
    }

    /// The merge request can come after the end, without a word in the list.
    @Test func anAgentThatJustEndedIsReadAgain() async throws {
        cursor.add("a1", "FINISHED")
        let provider = try provider(now: FakeCursor.start.addingTimeInterval(60)).provider
        #expect(try await provider.list().first?.changeURL == nil)
        cursor.move("a1", to: "FINISHED", branch: "cursor/refund", request: "https://forge.test/r/-/merge_requests/3")
        #expect(try await provider.list().first?.changeURL?.lastPathComponent == "3")
    }

    @Test func anAgentDeletedWhileTheListIsReadLosesNoOther() async throws {
        cursor.add("a1")
        cursor.add("gone")
        cursor.answers { $0.path.hasPrefix("/v1/agents/gone") ? FakeCursor.refusal(404, "agent_not_found") : nil }
        #expect(try await provider().provider.list().map(\.id.key) == ["a1"])
    }

    @Test func anAgentThatCannotBeReadDoesNotHoldBackTheOthers() async throws {
        cursor.add("a1")
        cursor.add("broken")
        let provider = try provider().provider
        _ = try await provider.list()
        cursor.move("a1", to: "FINISHED")
        cursor.answers { $0.path == "/v1/agents/broken/runs" ? .reply(status: 500) : nil }
        #expect(try await provider.list().map(\.status) == [.running, .finished])
        cursor.answers { $0.path.hasSuffix("/runs") ? .reply(status: 500) : nil }
        await #expect(throws: CloudAgentError.badAnswer("HTTP 500")) { try await provider.list() }
    }

    @Test func aKeyThatMayNotReadIsRefusedWhateverTheWords() async throws {
        cursor.answers { _ in FakeCursor.refusal(403, "role_forbidden", "No") }
        await #expect(throws: CloudAgentError.notAllowed) { try await provider().provider.list() }
    }

    @Test func saysWhyItCannotRead() async throws {
        await #expect(throws: CloudAgentError.notAllowed) { try await provider(key: "refused").provider.list() }
        let cases: [(FakeServer.Answer, CloudAgentError)] = [
            (.reply(status: 500), .badAnswer("HTTP 500")), (.reply(body: "<html>"), .badAnswer("")),
            (.failure(URLError(.notConnectedToInternet)), .unreachable("no network")),
            (.reply(status: 429, headers: ["Retry-After": "120"]), .tooManyRequests(until: nil)),
        ]
        for (answer, expected) in cases {
            cursor.answers { _ in answer }
            let error = try await #require(throws: CloudAgentError.self) { try await provider().provider.list() }
            switch (error, expected) {
            case (.badAnswer, .badAnswer): break
            case (.tooManyRequests(let until), .tooManyRequests):
                #expect(abs(try #require(until).timeIntervalSinceNow - 120) < 10)
            default: #expect(error == expected)
            }
        }
    }

    /// Whatever the server says, the key goes nowhere else.
    @Test func theKeyFollowsNoRedirection() async throws {
        let other = FakeServer { _ in .reply() }
        cursor.answers { _ in .reply(status: 302, headers: ["Location": other.baseURL.absoluteString]) }
        await #expect(throws: CloudAgentError.self) { try await provider().provider.list() }
        cursor.add("a1")
        cursor.answers {
            $0.path.hasSuffix("/stream")
                ? .reply(status: 302, headers: ["Location": other.baseURL.absoluteString]) : nil
        }
        var events = try provider().provider.events().makeAsyncIterator()
        _ = await events.next()
        try await eventually("tried") { cursor.asked.last?.hasSuffix("/stream") == true }
        try await Task.sleep(for: .milliseconds(100))
        #expect(other.requests.isEmpty)
        #expect(CursorProvider.account() == "api.cursor.com")
        #expect(CursorProvider.account(on: try url("http://127.0.0.1:8930")) == "127.0.0.1:8930")
    }

    // MARK: Starting

    private func launch(_ text: String = "Fix the footer") -> CloudAgentLaunch {
        CloudAgentLaunch(repository: atelier, work: .prompt(text, startingRef: nil), name: "#12 Footer")
    }

    @Test func startsAnAgentAsTheSettingsSay() async throws {
        let config = CursorConfig(startingBranch: "release", opensMergeRequest: false)
        let provider = try provider([atelier: config]).provider
        let agent = try await provider.launch(launch())
        #expect(agent.status == .queued && agent.name == "#12 Footer" && agent.repository == atelier)
        #expect(cursor.asked == ["POST /v1/agents"])
        #expect(agent.id.key.wholeMatch(of: /bc-[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}/) != nil)
        let sent: NSDictionary = [
            "agentId": agent.id.key, "name": "#12 Footer", "prompt": ["text": "Fix the footer"],
            "repos": [["url": "https://forge.test/atelier/web", "startingRef": "release"]], "autoCreatePR": false,
        ]
        #expect(try json(cursor.sent.first) == sent)
        #expect(try await provider.list().map(\.id) == [agent.id])
    }

    @Test func withoutABranchInTheSettingsCursorChooses() async throws {
        let long = String(repeating: "x", count: 120)
        let work = CloudAgentLaunch(repository: atelier, work: .prompt("Go", startingRef: nil), name: long)
        _ = try await provider().provider.launch(work)
        let body = try json(cursor.sent.first)
        #expect(body["repos"] as? NSArray == [["url": "https://forge.test/atelier/web"]])
        #expect(body["autoCreatePR"] as? Bool == true && (body["name"] as? String)?.count == 100)
    }

    @Test func aStartWhoseAnswerIsLostStartsOneAgentOnly() async throws {
        let provider = try provider().provider
        cursor.losesAnswers(true)
        let wanted = launch()
        let error = try await #require(throws: CloudAgentError.self) { try await provider.launch(wanted) }
        #expect(error.mayHaveArrived && cursor.agents.count == 1)
        cursor.losesAnswers(false)
        // A try that fails for sure says nothing of the one before.
        cursor.answers { $0.method == "POST" ? .reply(status: 429) : nil }
        await #expect(throws: CloudAgentError.tooManyRequests(until: nil)) { try await provider.launch(wanted) }
        cursor.answers { _ in nil }
        let agent = try await provider.launch(wanted)
        #expect(cursor.agents.map(\.id) == [agent.id.key])
        // The same words in another start are another agent.
        #expect(try await provider.launch(launch()).id != agent.id)
    }

    @Test func aRefusalIsGivenInTheWordsOfCursor() async throws {
        let provider = try provider().provider
        cursor.answers { $0.method == "POST" ? FakeCursor.refusal(400, "validation_error", "Too many agents") : nil }
        await #expect(throws: CloudAgentError.refused("Too many agents")) { try await provider.launch(launch()) }
        cursor.answers { $0.method == "POST" ? FakeCursor.refusal(403, "plan_required", "Upgrade") : nil }
        await #expect(throws: CloudAgentError.refused("Upgrade")) { try await provider.launch(launch()) }
    }

    @Test func refusesWhatItCannotDoWithoutAskingAnything() async throws {
        let elsewhere = Repository(host: "forge.test", project: "atelier/secret")
        for work in [
            CloudAgentLaunch(repository: atelier, work: .issue(12)),
            CloudAgentLaunch(repository: elsewhere, work: .prompt("Go", startingRef: nil)),
        ] {
            let error = try await #require(throws: CloudAgentError.self) { try await provider().provider.launch(work) }
            guard case .unsupported = error else { throw error }
        }
        #expect(cursor.requests.isEmpty)
    }

    /// The list that was asked for before the start does not have the new agent.
    @Test func anAgentStartedDuringAPollStays() async throws {
        cursor.add("a1")
        let provider = try provider().provider
        let (answers, late) = AsyncStream.makeStream(of: FakeServer.Answer.self)
        cursor.answers { $0.path == "/v1/agents" && $0.method == "GET" ? .later(answers) : nil }
        async let listed = provider.list()
        try await eventually("asked") { cursor.asked == ["GET /v1/agents"] }
        let agent = try await provider.launch(launch())
        late.yield(.reply(body: #"{"items":[]}"#))
        #expect(try await listed.map(\.id) == [agent.id])
    }

    // MARK: Answering

    @Test func aMessageStartsARun() async throws {
        cursor.add("a1", "FINISHED")
        try await provider().provider.followUpOnceRead(id("a1"), " Use euros\n")
        #expect(cursor.sent.map(\.path) == ["/v1/agents/a1/runs"])
        #expect(try json(cursor.sent.first) == ["prompt": ["text": "Use euros"]])
    }

    @Test func aMessageWhoseAnswerIsLostIsSentOnce() async throws {
        cursor.add("a1", "FINISHED")
        let provider = try provider().provider
        cursor.losesAnswers(true)
        let error = try await #require(throws: CloudAgentError.self) {
            try await provider.followUpOnceRead(id("a1"), "Euros")
        }
        #expect(error.mayHaveArrived)
        cursor.losesAnswers(false)
        try await provider.followUp(id("a1"), message: "Euros")
        #expect(cursor.sent.count == 1 && cursor.agents.first?.runs.count == 2)
    }

    @Test func theSameWordsAreSentAgainOnceTheLostOnesWereSeen() async throws {
        cursor.add("a1", "FINISHED")
        let provider = try provider().provider
        cursor.losesAnswers(true)
        await #expect(throws: CloudAgentError.self) { try await provider.followUpOnceRead(id("a1"), "Go on") }
        cursor.losesAnswers(false)
        cursor.move("a1", to: "FINISHED")
        try await provider.followUpOnceRead(id("a1"), "Go on")
        #expect(cursor.agents.first?.runs.count == 3)
    }

    @Test func aLostMessageIsFoundBehindALaterRun() async throws {
        cursor.add("a1", "FINISHED")
        let provider = try provider().provider
        cursor.losesAnswers(true)
        await #expect(throws: CloudAgentError.self) { try await provider.followUpOnceRead(id("a1"), "Euros") }
        cursor.losesAnswers(false)
        cursor.move("a1", to: "FINISHED")
        cursor.now(is: FakeCursor.start.addingTimeInterval(600))
        try await self.provider().provider.followUpOnceRead(id("a1"), "From the web")
        cursor.move("a1", to: "FINISHED")
        try await provider.followUp(id("a1"), message: "Euros")
        #expect(cursor.agents.first?.runs.count == 3)
    }

    /// The provider read the new run, but the window never got it.
    @Test func nothingIsSentAfterAPollThatFailedOnAnotherAgent() async throws {
        cursor.add("a2")
        cursor.add("a1", "FINISHED")
        let provider = try provider().provider
        _ = try await provider.list()
        try await self.provider().provider.followUpOnceRead(id("a1"), "From the web")
        cursor.move("a1", to: "FINISHED", result: "Next?")
        cursor.answers { $0.path == "/v1/agents/a2/runs" ? .reply(status: 429) : nil }
        await #expect(throws: CloudAgentError.self) { try await provider.list() }
        await #expect(throws: CloudAgentError.changed) { try await provider.followUp(id("a1"), message: "Euros") }
        #expect(cursor.agents.first { $0.id == "a1" }?.runs.count == 2)
    }

    @Test func aMessageThatNeverArrivedIsSentAgain() async throws {
        cursor.add("a1", "FINISHED")
        let provider = try provider().provider
        cursor.answers { $0.method == "POST" ? .failure(URLError(.timedOut)) : nil }
        await #expect(throws: CloudAgentError.self) { try await provider.followUpOnceRead(id("a1"), "Euros") }
        cursor.answers { _ in nil }
        try await provider.followUp(id("a1"), message: "Euros")
        #expect(cursor.agents.first?.runs.count == 2)
    }

    /// A run that came much later is not the message that was lost, even with the same words.
    @Test func aLaterRunFromElsewhereDoesNotSwallowTheSameWords() async throws {
        cursor.add("a1", "FINISHED")
        let provider = try provider().provider
        cursor.answers { $0.method == "POST" ? .failure(URLError(.timedOut)) : nil }
        await #expect(throws: CloudAgentError.self) { try await provider.followUpOnceRead(id("a1"), "Go on") }
        cursor.answers { _ in nil }
        cursor.now(is: FakeCursor.start.addingTimeInterval(3600))
        try await self.provider().provider.followUpOnceRead(id("a1"), "From the web")
        cursor.move("a1", to: "FINISHED", result: "Next?")
        _ = try await provider.get(id("a1"))
        try await provider.followUp(id("a1"), message: "Go on")
        #expect(cursor.agents.first?.runs.count == 3)
    }

    @Test func nothingIsSentToAnAgentThatWentOnSinceItWasShown() async throws {
        cursor.add("a1", "FINISHED")
        let provider = try provider().provider
        _ = try await provider.list()
        try await self.provider().provider.followUpOnceRead(id("a1"), "From the web")
        await #expect(throws: CloudAgentError.changed) { try await provider.followUp(id("a1"), message: "Euros") }
        cursor.move("a1", to: "FINISHED", result: "Next?")
        _ = try await provider.get(id("a1"))
        #expect(cursor.sent.count == 1)
        // It went on between the reading and the message.
        cursor.answers { $0.method == "POST" ? FakeCursor.refusal(409, "agent_busy") : nil }
        await #expect(throws: CloudAgentError.changed) { try await provider.followUp(id("a1"), message: "Euros") }
        cursor.answers { _ in nil }
        try await provider.followUp(id("a1"), message: "Euros")
        #expect(cursor.agents.first?.runs.count == 3, "the refused one is not taken for sent")
    }

    // MARK: Following

    /// What the ticket asks: started elsewhere, it appears, runs, finishes, and gives its merge request.
    @Test func anAgentStartedElsewhereAppearsRunsAndFinishesLive() async throws {
        var events = try provider().provider.events().makeAsyncIterator()
        #expect(await events.next()?.agents == [])
        cursor.add("a1", "CREATING")
        try await clock.sleeping { $0 == [.seconds(60)] }
        clock.advance(by: .seconds(60))
        #expect(try await wait(for: .queued, of: "a1", in: &events).changeURL == nil)

        // From here, the clock does not move: only the stream can say it.
        try await eventually("listening") { cursor.asked.contains("GET /v1/agents/a1/runs/run-a1-1/stream") }
        cursor.move("a1", to: "RUNNING")
        _ = try await wait(for: .running, of: "a1", in: &events)
        cursor.say("assistant", ["text": "Working on it"], to: "a1")
        cursor.move(
            "a1", to: "FINISHED", result: "Done.", branch: "cursor/refund",
            request: "https://forge.test/atelier/web/-/merge_requests/3")
        let agent = try await wait(for: .finished, of: "a1", in: &events)
        #expect(agent.lastMessage?.text == "Done.")
        #expect(agent.changeURL?.absoluteString == "https://forge.test/atelier/web/-/merge_requests/3")
        #expect(cursor.asked.filter { $0.hasSuffix("/stream") }.count == 1)
    }

    /// The clock does not move: the next poll does not wait for its time, so the new run is followed at once.
    @Test func whatIsStartedFromHereIsFollowedAtOnce() async throws {
        cursor.add("a1", "FINISHED")
        let provider = try provider().provider
        var events = provider.events().makeAsyncIterator()
        _ = await events.next()
        try await provider.followUp(id("a1"), message: "Euros")
        _ = try await wait(for: .queued, of: "a1", in: &events)
        try await eventually("listening") { cursor.asked.contains("GET /v1/agents/a1/runs/run-a1-2/stream") }
        cursor.move("a1", to: "FINISHED")
        _ = try await wait(for: .finished, of: "a1", in: &events)

        let agent = try await provider.launch(launch())
        _ = try await wait(for: .queued, of: agent.id.key, in: &events)
        try await eventually("listening") { cursor.asked.last?.hasSuffix("/run-\(agent.id.key)-1/stream") == true }
        #expect(clock.now.elapsed == .zero)
    }

    @Test func aHiddenWindowHasNoStreamAndAsksEveryFiveMinutes() async throws {
        cursor.add("a1")
        let (provider, pace) = try provider()
        var events = provider.events().makeAsyncIterator()
        _ = await events.next()
        try await eventually("listening") { cursor.asked.last?.hasSuffix("/stream") == true }
        pace.setHidden(true)
        for await request in cursor.server.cancelled where request.path.hasSuffix("/stream") { break }
        try await clock.sleeping { $0 == [.seconds(300)] }
        let mark = cursor.requests.count
        cursor.move("a1", to: "FINISHED")
        clock.advance(by: .seconds(299))
        #expect(cursor.requests.count == mark && clock.delays == [.seconds(1)])

        // Seen again after more than a minute: it asks at once.
        pace.setHidden(false)
        _ = try await wait(for: .finished, of: "a1", in: &events)
    }

    @Test func aWindowSeenAgainSoonListensAgain() async throws {
        cursor.add("a1")
        let (provider, pace) = try provider()
        var events = provider.events().makeAsyncIterator()
        _ = await events.next()
        try await eventually("listening") { cursor.asked.last?.hasSuffix("/stream") == true }
        pace.setHidden(true)
        for await request in cursor.server.cancelled where request.path.hasSuffix("/stream") { break }
        cursor.move("a1", to: "FINISHED")
        pace.setHidden(false)
        // Its first word is what it came to meanwhile.
        _ = try await wait(for: .finished, of: "a1", in: &events)
        #expect(clock.now.elapsed == .zero)
    }

    @Test func aStreamThatFailsLeavesThePollsAlone() async throws {
        cursor.add("a1")
        cursor.answers { $0.path.hasSuffix("/stream") ? FakeCursor.refusal(410, "stream_expired") : nil }
        var events = try provider().provider.events().makeAsyncIterator()
        _ = await events.next()
        try await eventually("tried") { cursor.asked.last?.hasSuffix("/stream") == true }
        try await clock.sleeping { $0 == [.seconds(60)] }
        cursor.move("a1", to: "FINISHED")
        let mark = cursor.requests.count
        clock.advance(by: .seconds(60))
        _ = try await wait(for: .finished, of: "a1", in: &events)
        #expect(cursor.asked[mark...].filter { $0 == "GET /v1/agents" }.count == 1)
    }

    /// The runs can be late on their stream. That must not have the server asked again and again.
    @Test func aStreamAheadOfTheListIsBelievedOnce() async throws {
        cursor.add("a1")
        var events = try provider().provider.events().makeAsyncIterator()
        _ = await events.next()
        try await eventually("listening") { cursor.asked.last?.hasSuffix("/stream") == true }
        cursor.say("status", ["status": "FINISHED"], to: "a1")
        #expect(await events.next()?.agents?.map(\.status) == [.running])
        try await clock.sleeping { $0 == [.seconds(60)] }
        cursor.say("status", ["status": "FINISHED"], to: "a1")
        try await Task.sleep(for: .milliseconds(100))
        #expect(cursor.asked.filter { $0 == "GET /v1/agents" }.count == 2)
    }

    @Test func listensToAFewRunsAtOnce() async throws {
        for index in 0..<7 {
            cursor.now(is: FakeCursor.start.addingTimeInterval(Double(index)))
            cursor.add("a\(index)")
        }
        var events = try provider().provider.events().makeAsyncIterator()
        _ = await events.next()
        func streams() -> Set<String> { Set(cursor.asked.filter { $0.hasSuffix("/stream") }) }
        try await eventually("listening") { streams().count == 4 }
        try await Task.sleep(for: .milliseconds(100))
        #expect(streams() == Set((3..<7).map { "GET /v1/agents/a\($0)/runs/run-a\($0)-1/stream" }))
    }

    @Test func stopsListeningWhenItsReaderStops() async throws {
        cursor.add("a1")
        do {
            var events = try provider().provider.events().makeAsyncIterator()
            _ = await events.next()
            try await eventually("listening") { cursor.asked.last?.hasSuffix("/stream") == true }
        }
        for await request in cursor.server.cancelled where request.path.hasSuffix("/stream") { break }
        try await clock.sleeping { $0.isEmpty }
    }
}

extension CursorProvider {
    /// As the window does: the agent was read before the user writes to it.
    fileprivate func followUpOnceRead(_ id: CloudAgent.ID, _ text: String) async throws {
        _ = try await get(id)
        try await followUp(id, message: text)
    }
}
