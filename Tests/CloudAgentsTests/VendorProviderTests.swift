import CloudAgents
import FakeServer
import Foundation
import Synchronization
import Testing

@Suite(.timeLimit(.minutes(1))) struct VendorProviderTests {
    private typealias Feed = (
        stream: AsyncThrowingStream<String, any Error>,
        continuation: AsyncThrowingStream<String, any Error>.Continuation
    )

    private func provider(_ server: FakeServer, name: String = "fake-vendor") -> FakeVendorProvider {
        FakeVendorProvider(name: name, server: server, retry: .milliseconds(5))
    }

    /// A vendor that answers the list with each of `lists` in turn, and the events with each of `feeds`.
    private func vendor(lists: [String], feeds: [Feed]) -> FakeServer {
        let lists = Script(lists)
        let streams = Script(feeds.map(\.stream))
        return FakeServer { request in
            switch request.path {
            case "/agents": .reply(body: lists.next() ?? "[]")
            case "/events": streams.next().map { .stream($0) } ?? .reply(status: 503)
            default: .reply(status: 404)
            }
        }
    }

    private func message(_ agent: String) -> String { "data: \(agent)\n\n" }

    @Test func everyWordOfTheVendorIsMapped() async throws {
        let table: [(word: String, status: CloudAgentStatus)] = [
            ("CREATING", .queued), ("RUNNING", .running), ("FINISHED", .finished), ("IDLE", .finished),
            ("ERROR", .error), ("CANCELLED", .cancelled), ("EXPLODING", .unknown),
        ]
        // This vendor has no word for an agent that waits for an answer.
        #expect(Set(table.map(\.status)) == Set(CloudAgentStatus.allCases).subtracting([.needsInput]))
        let agents = table.enumerated().map { vendorAgentJSON(String($0.offset), $0.element.word) }
        let server = FakeServer(answering: [.reply(body: "[" + agents.joined(separator: ",") + "]")])
        #expect(try await provider(server).list().map(\.status) == table.map(\.status))
    }

    @Test func followsAnAgentThroughTheStreamToFinished() async throws {
        let feed: Feed = AsyncThrowingStream.makeStream()
        let server = vendor(lists: [jsonArray(vendorAgentJSON("a1", "CREATING"))], feeds: [feed])
        var events = provider(server).events().makeAsyncIterator()
        #expect(try #require(await events.next()?.agents).map(\.status) == [.queued])
        feed.continuation.yield(message(vendorAgentJSON("a1", "RUNNING")))
        #expect(try #require(await events.next()?.agents).map(\.status) == [.running])
        feed.continuation.yield(message(vendorAgentJSON("a1", "FINISHED")))
        #expect(try #require(await events.next()?.agents).map(\.status) == [.finished])
    }

    @Test func aMessageThatNamesAnotherAgentChangesOnlyThatOne() async throws {
        let feed: Feed = AsyncThrowingStream.makeStream()
        let list = jsonArray(vendorAgentJSON("a1", "RUNNING"), vendorAgentJSON("a2", "RUNNING"))
        let server = vendor(lists: [list], feeds: [feed])
        var events = provider(server).events().makeAsyncIterator()
        _ = await events.next()
        feed.continuation.yield(message(vendorAgentJSON("a2", "ERROR")) + message(vendorAgentJSON("a3", "CREATING")))
        #expect(try #require(await events.next()?.agents).map(\.status) == [.running, .error])
        let agents = try #require(await events.next()?.agents)
        #expect(agents.map(\.id.key) == ["a1", "a2", "a3"])
        #expect(agents.map(\.status) == [.running, .error, .queued])
    }

    @Test func aBrokenStreamIsAFailureThenTheListIsReadAgainAndTheStreamJoinedAgain() async throws {
        let (first, second): (Feed, Feed) = (AsyncThrowingStream.makeStream(), AsyncThrowingStream.makeStream())
        let lists = [jsonArray(vendorAgentJSON("a1", "RUNNING")), jsonArray(vendorAgentJSON("a1", "FINISHED"))]
        let server = vendor(lists: lists, feeds: [first, second])
        var events = provider(server).events().makeAsyncIterator()
        #expect(try #require(await events.next()?.agents).map(\.status) == [.running])
        first.continuation.finish(throwing: URLError(.networkConnectionLost))
        #expect(try #require(await events.next()?.failure).isUnreachable)
        // It finished while the stream was down.
        #expect(try #require(await events.next()?.agents).map(\.status) == [.finished])
        second.continuation.yield(message(vendorAgentJSON("a2", "RUNNING")))
        #expect(try #require(await events.next()?.agents).map(\.status) == [.finished, .running])
    }

    @Test func aStreamThatEndsIsAFailure() async throws {
        let (first, second): (Feed, Feed) = (AsyncThrowingStream.makeStream(), AsyncThrowingStream.makeStream())
        let server = vendor(lists: ["[]"], feeds: [first, second])
        var events = provider(server).events().makeAsyncIterator()
        _ = await events.next()
        first.continuation.finish()
        #expect(try #require(await events.next()?.failure).isUnreachable)
        #expect(try #require(await events.next()?.agents) == [])
    }

    @Test func stopsAskingWhenItsReaderStops() async throws {
        let feed: Feed = AsyncThrowingStream.makeStream()
        let server = vendor(lists: ["[]"], feeds: [feed])
        do {
            var events = provider(server).events().makeAsyncIterator()
            _ = await events.next()
            for await request in server.arrived where request.path == "/events" { break }
        }
        for await _ in server.cancelled { break }
        #expect(server.requests.map(\.path) == ["/agents", "/events"])
        feed.continuation.finish()
    }

    @Test func getsOneAgent() async throws {
        let json = vendorAgentJSON(
            "a1", "RUNNING", branch: "agent/refund", pullRequest: "https://forge.test/atelier/web/-/merge_requests/3",
            summary: "Writing the test")
        let server = FakeServer(answering: [.reply(body: json)])
        let agent = try await provider(server).get(.init(provider: "fake-vendor", key: "a1"))
        #expect(
            agent
                == CloudAgent(
                    id: .init(provider: "fake-vendor", key: "a1"), name: "Refund button", status: .running,
                    repository: atelier, branch: "agent/refund",
                    changeURL: try url("https://forge.test/atelier/web/-/merge_requests/3"),
                    webURL: try url("https://vendor.test/agents/a1"), lastMessage: .init(text: "Writing the test"),
                    updatedAt: Date(timeIntervalSince1970: 1_797_760_800)))
        let request = try #require(server.requests.first)
        #expect((request.method, request.path) == ("GET", "/agents/a1"))
    }

    @Test func launchesAPromptFromABranch() async throws {
        let server = FakeServer(answering: [.reply(body: vendorAgentJSON("a7", "CREATING"))])
        let work = CloudAgentLaunch.Work.prompt("Fix the footer", startingRef: "release")
        let agent = try await provider(server).launch(.init(repository: atelier, work: work))
        #expect(agent.id == .init(provider: "fake-vendor", key: "a7"))
        #expect(agent.status == .queued)
        let request = try #require(server.requests.first)
        #expect((request.method, request.path) == ("POST", "/agents"))
        #expect(try words(request) == ["prompt": "Fix the footer", "repository": "atelier/web", "ref": "release"])
    }

    @Test func launchesAPromptFromTheDefaultBranchWithoutARef() async throws {
        let server = FakeServer(answering: [.reply(body: vendorAgentJSON("a7", "CREATING"))])
        let work = CloudAgentLaunch.Work.prompt("Fix the footer", startingRef: nil)
        _ = try await provider(server).launch(.init(repository: atelier, work: work))
        let request = try #require(server.requests.first)
        #expect(try words(request) == ["prompt": "Fix the footer", "repository": "atelier/web"])
    }

    @Test func followsUpWithAMessage() async throws {
        let server = FakeServer(answering: [.reply(status: 202)])
        try await provider(server).followUp(.init(provider: "fake-vendor", key: "a1"), message: "Use Postgres")
        let request = try #require(server.requests.first)
        #expect((request.method, request.path) == ("POST", "/agents/a1/follow-up"))
        #expect(try words(request) == ["message": "Use Postgres"])
    }

    @Test func refusesAnIssueWithoutAskingAnything() async throws {
        let server = FakeServer(answering: [.reply()])
        await #expect(throws: CloudAgentError.unsupported("an issue")) {
            try await provider(server).launch(.init(repository: atelier, work: .issue(12)))
        }
        #expect(server.requests.isEmpty)
    }
}
