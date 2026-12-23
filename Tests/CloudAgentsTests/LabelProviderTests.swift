import CloudAgents
import FakeServer
import Foundation
import Testing

@Suite(.timeLimit(.minutes(1))) struct LabelProviderTests {
    private func provider(_ server: FakeServer, name: String = "fake-labels") throws -> FakeLabelProvider {
        FakeLabelProvider(name: name, config: try sampleConfig(), server: server, pace: quickPace())
    }

    private func reply(_ body: String) -> FakeServer.Answer { .reply(body: body) }

    @Test func everyStatusComesOutOfTheList() async throws {
        let table: [(status: CloudAgentStatus, labels: [String])] = [
            (.queued, ["agent::start"]), (.running, ["agent::start", "agent::working"]),
            (.finished, ["agent::start", "agent::done"]), (.needsInput, ["agent::question"]),
            (.error, ["agent::failed"]), (.cancelled, ["agent::stopped"]), (.unknown, ["bug"]),
        ]
        #expect(Set(table.map(\.status)) == Set(CloudAgentStatus.allCases))
        let issues = table.enumerated().map { issueJSON($0.offset + 1, labels: $0.element.labels) }
        let server = FakeServer(answering: [reply("[" + issues.joined(separator: ",") + "]")])
        let agents = try await provider(server).list()
        #expect(agents.map(\.status) == table.map(\.status))
        #expect(agents.map(\.id.key) == ["1", "2", "3", "4", "5", "6", "7"])
    }

    @Test func listsTheIssuesOfItsProject() async throws {
        let server = FakeServer(answering: [reply("[]")])
        #expect(try await provider(server).list() == [])
        let request = try #require(server.requests.first)
        #expect((request.method, request.path) == ("GET", "/projects/atelier/web/issues"))
        #expect(server.requests.count == 1)
    }

    @Test func followsAnAgentFromQueuedToRunningToFinished() async throws {
        let server = FakeServer(answering: [
            reply(jsonArray(issueJSON(12, labels: ["agent::start"]))),
            reply(jsonArray(issueJSON(12, labels: ["agent::start", "agent::working"]))),
            reply(jsonArray(issueJSON(12, labels: ["agent::start", "agent::done"]))),
        ])
        var events = try provider(server).events().makeAsyncIterator()
        for status in [CloudAgentStatus.queued, .running, .finished] {
            let agents = try #require(await events.next()?.agents)
            #expect(agents.map(\.status) == [status])
        }
    }

    @Test func givesTheListAtEachAnswerAlsoWhenNothingChanged() async throws {
        let queued = reply(jsonArray(issueJSON(12, labels: ["agent::start"])))
        let running = reply(jsonArray(issueJSON(12, labels: ["agent::start", "agent::working"])))
        let server = FakeServer(answering: [queued, queued, queued, running])
        var events = try provider(server).events().makeAsyncIterator()
        for status in [CloudAgentStatus.queued, .queued, .queued, .running] {
            #expect(try #require(await events.next()?.agents).map(\.status) == [status])
        }
    }

    @Test(
        arguments: [(["agent::start"], CloudAgentStatus.queued), (["agent::start", "agent::working"], .running)]
            as [([String], CloudAgentStatus)])
    func silenceNeverChangesAStatus(labels: [String], status: CloudAgentStatus) async throws {
        let issue = issueJSON(12, labels: labels, updatedAt: "2020-01-01T00:00:00Z")
        let server = FakeServer(answering: [reply(jsonArray(issue))])
        let agent = try #require(await provider(server).list().first)
        #expect(agent.status == status)
        #expect(agent.updatedAt == Date(timeIntervalSince1970: 1_577_836_800))
    }

    @Test func aQuestionInTheLastCommentDoesNotChangeTheStatusButTheLabelDoes() async throws {
        let comments = ["[atelier-bot] I start", "[atelier-bot] Which database should I use?", "Thanks, I will see"]
        let asking = reply(jsonArray(issueJSON(12, labels: ["agent::start", "agent::working"], comments: comments)))
        let labelled = reply(jsonArray(issueJSON(12, labels: ["agent::start", "agent::question"], comments: comments)))
        let silent = try #require(await provider(FakeServer(answering: [asking])).list().first)
        let waiting = try #require(await provider(FakeServer(answering: [labelled])).list().first)
        #expect(silent.status == .running)
        #expect(waiting.status == .needsInput)
        #expect(silent.lastMessage?.text == "[atelier-bot] Which database should I use?")
        #expect(waiting.lastMessage == silent.lastMessage)
    }

    @Test func noCommentOfTheBotMeansNoMessage() async throws {
        let issue = issueJSON(12, labels: ["agent::start"], comments: ["Please do it soon"])
        let server = FakeServer(answering: [reply(jsonArray(issue))])
        #expect(try await provider(server).list().first?.lastMessage == nil)
    }

    @Test func aLostConnectionIsAFailureAndNeverAFinishedAgent() async throws {
        let running = reply(jsonArray(issueJSON(12, labels: ["agent::start", "agent::working"])))
        let lost = FakeServer.Answer.failure(URLError(.networkConnectionLost))
        let server = FakeServer(answering: [running, lost, lost, lost, running])
        var events = try provider(server).events().makeAsyncIterator()
        #expect(try #require(await events.next()?.agents).map(\.status) == [.running])
        for _ in 1...3 { #expect(try #require(await events.next()?.failure).isUnreachable) }
        // The list again says that the outage is over.
        #expect(try #require(await events.next()?.agents).map(\.status) == [.running])
    }

    @Test func failsAtOnceWhenTheForgeIsNotThereAtTheStart() async throws {
        let server = FakeServer(answering: [.failure(URLError(.cannotConnectToHost)), reply("[]")])
        var events = try provider(server).events().makeAsyncIterator()
        #expect(try #require(await events.next()?.failure).isUnreachable)
        #expect(try #require(await events.next()?.agents) == [])
    }

    @Test func stopsAskingWhenItsReaderStops() async throws {
        let (hang, hold) = AsyncThrowingStream<String, any Error>.makeStream()
        let server = FakeServer(answering: [reply("[]"), .stream(hang)])
        do {
            var events = try provider(server).events().makeAsyncIterator()
            _ = await events.next()
            // The second poll is under way, and waits for an answer that does not come.
            var polls = 0
            for await _ in server.arrived {
                polls += 1
                if polls == 2 { break }
            }
        }
        for await _ in server.cancelled { break }
        #expect(server.requests.count == 2)
        hold.finish()
    }

    @Test func getsOneAgent() async throws {
        let comments = ["[atelier-bot] On it"]
        let issue = issueJSON(12, labels: ["agent::start", "agent::working"], comments: comments)
        let server = FakeServer(answering: [reply(issue)])
        let agent = try await provider(server).get(.init(provider: "fake-labels", key: "12"))
        #expect(
            agent
                == CloudAgent(
                    id: .init(provider: "fake-labels", key: "12"), name: "Add a refund button", status: .running,
                    repository: atelier, webURL: try url("https://forge.test/atelier/web/-/issues/12"),
                    lastMessage: .init(text: "[atelier-bot] On it"),
                    updatedAt: Date(timeIntervalSince1970: 1_797_760_800)))
        let request = try #require(server.requests.first)
        #expect((request.method, request.path) == ("GET", "/projects/atelier/web/issues/12"))
    }

    @Test func launchesAnIssueByAddingTheTriggerLabel() async throws {
        let server = FakeServer(answering: [reply(issueJSON(12, labels: ["agent::start"]))])
        let agent = try await provider(server).launch(.init(repository: atelier, work: .issue(12)))
        #expect(agent.id == .init(provider: "fake-labels", key: "12"))
        #expect(agent.status == .queued)
        let request = try #require(server.requests.first)
        #expect((request.method, request.path) == ("POST", "/projects/atelier/web/issues/12/labels"))
        #expect(try words(request) == ["label": "agent::start"])
        #expect(server.requests.count == 1)
    }

    @Test func followsUpWithACommentThenTheTriggerLabel() async throws {
        let server = FakeServer(answering: [
            reply("{}"), reply(issueJSON(12, labels: ["agent::start", "agent::working"])),
        ])
        try await provider(server).followUp(.init(provider: "fake-labels", key: "12"), message: "Use Postgres")
        let requests = server.requests
        #expect(requests.map(\.method) == ["POST", "POST"])
        #expect(
            requests.map(\.path) == [
                "/projects/atelier/web/issues/12/comments", "/projects/atelier/web/issues/12/labels",
            ])
        #expect(try words(requests[0]) == ["body": "Use Postgres"])
        #expect(try words(requests[1]) == ["label": "agent::start"])
    }

    @Test func refusesAPromptWithoutAskingAnything() async throws {
        let server = FakeServer(answering: [reply("{}")])
        let work = CloudAgentLaunch.Work.prompt("Fix the footer", startingRef: nil)
        await #expect(throws: CloudAgentError.unsupported("a prompt")) {
            try await provider(server).launch(.init(repository: atelier, work: work))
        }
        #expect(server.requests.isEmpty)
    }
}
