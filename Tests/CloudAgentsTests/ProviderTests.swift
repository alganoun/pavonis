import CloudAgents
import FakeServer
import Foundation
import Testing

/// What every provider owes, whatever it speaks to.
@Suite(.timeLimit(.minutes(1))) struct ProviderTests {
    enum Kind: CaseIterable, CustomTestStringConvertible {
        case labels, vendor

        var testDescription: String { "\(self)" }

        func provider(_ server: FakeServer, name: String? = nil) throws -> any CloudAgentProvider {
            switch self {
            case .labels:
                FakeLabelProvider(
                    name: name ?? "fake-labels", config: try sampleConfig(), server: server, interval: .milliseconds(5))
            case .vendor:
                FakeVendorProvider(name: name ?? "fake-vendor", server: server, retry: .milliseconds(5))
            }
        }

        /// One agent, as this provider's server tells it.
        var oneAgent: String {
            switch self {
            case .labels: issueJSON(12, labels: ["agent::start"])
            case .vendor: vendorAgentJSON("12", "CREATING")
            }
        }
    }

    private func id(_ provider: String) -> CloudAgent.ID { .init(provider: provider, key: "12") }

    @Test(
        arguments: [(401, CloudAgentError.notAllowed), (403, .notAllowed), (404, .notFound)] as [(Int, CloudAgentError)]
    )
    func tellsWhyTheProviderRefused(status: Int, error: CloudAgentError) async throws {
        for kind in Kind.allCases {
            let provider = try kind.provider(FakeServer(answering: [.reply(status: status)]), name: "p")
            await #expect(throws: error) { try await provider.list() }
            await #expect(throws: error) { try await provider.get(id("p")) }
            await #expect(throws: error) { try await provider.followUp(id("p"), message: "Go on") }
        }
    }

    @Test(arguments: Kind.allCases)
    func saysWhenItCannotBeReached(kind: Kind) async throws {
        let provider = try kind.provider(FakeServer(answering: [.failure(URLError(.notConnectedToInternet))]))
        let error = try await #require(throws: CloudAgentError.self) { try await provider.list() }
        #expect(error.isUnreachable)
    }

    @Test(arguments: Kind.allCases)
    func saysWhenTheAnswerIsOfNoUse(kind: Kind) async throws {
        for answer in [FakeServer.Answer.reply(status: 500), .reply(body: "<html>"), .reply(body: "{}")] {
            let provider = try kind.provider(FakeServer(answering: [answer]))
            let error = try await #require(throws: CloudAgentError.self) { try await provider.list() }
            guard case .badAnswer = error else {
                Issue.record("Not a bad answer: \(error)")
                return
            }
        }
    }

    @Test(arguments: Kind.allCases)
    func theSameKeyInTwoProvidersMakesTwoIds(kind: Kind) async throws {
        let first = try kind.provider(FakeServer(answering: [.reply(body: kind.oneAgent)]), name: "one")
        let second = try kind.provider(FakeServer(answering: [.reply(body: kind.oneAgent)]), name: "two")
        let (a, b) = try await (first.get(id("one")), second.get(id("two")))
        #expect(a.id.key == b.id.key)
        #expect(a.id != b.id)
        #expect(Set([a.id, b.id]).count == 2)
    }

    @Test func providersOfAnyKindWorkSideBySide() async throws {
        let labels = FakeServer(answering: [.reply(body: jsonArray(issueJSON(12, labels: ["agent::working"])))])
        let vendor = FakeServer(answering: [.reply(body: jsonArray(vendorAgentJSON("a1", "IDLE")))])
        let providers: [any CloudAgentProvider] = [
            try Kind.labels.provider(labels), try Kind.vendor.provider(vendor),
        ]
        #expect(providers.map(\.name) == ["fake-labels", "fake-vendor"])
        var agents: [CloudAgent] = []
        for provider in providers { agents += try await provider.list() }
        #expect(
            agents.map(\.id) == [.init(provider: "fake-labels", key: "12"), .init(provider: "fake-vendor", key: "a1")])
        #expect(agents.map(\.status) == [.running, .finished])
        for provider in providers {
            var events = provider.events().makeAsyncIterator()
            #expect(try #require(await events.next()?.agents).count == 1)
        }
    }
}
