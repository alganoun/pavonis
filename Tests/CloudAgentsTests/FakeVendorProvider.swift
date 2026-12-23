import CloudAgents
import FakeServer
import Foundation

/// A vendor with an API and a stream of events: a small proof of the protocol, not the real provider.
struct FakeVendorProvider: CloudAgentProvider {
    /// An agent, as the fake vendor gives it.
    private struct Wire: Decodable {
        var id: String
        var name: String
        var status: String
        var repository: Repository
        var branch: String?
        var prUrl: URL?
        var url: URL
        var summary: String?
        var updatedAt: Date
    }

    static let statuses: StatusMap = [
        "CREATING": .queued, "RUNNING": .running, "FINISHED": .finished, "IDLE": .finished, "ERROR": .error,
        "CANCELLED": .cancelled,
    ]

    let name: String
    let server: FakeServer
    /// Before the stream is joined again.
    let retry: Duration

    private var fetch: Fetch { Fetch(server: server) }

    init(name: String = "fake-vendor", server: FakeServer, retry: Duration) {
        (self.name, self.server, self.retry) = (name, server, retry)
    }

    func list() async throws(CloudAgentError) -> [CloudAgent] {
        try fetch.decode([Wire].self, from: try await fetch.send("GET", "/agents")).map(agent)
    }

    func get(_ id: CloudAgent.ID) async throws(CloudAgentError) -> CloudAgent {
        try agent(fetch.decode(Wire.self, from: try await fetch.send("GET", "/agents/\(id.key)")))
    }

    func launch(_ launch: CloudAgentLaunch) async throws(CloudAgentError) -> CloudAgent {
        guard case .prompt(let prompt, let startingRef) = launch.work else { throw .unsupported("an issue") }
        var body = ["prompt": prompt, "repository": launch.repository.project]
        body["ref"] = startingRef
        return try agent(fetch.decode(Wire.self, from: try await fetch.send("POST", "/agents", body: body)))
    }

    func followUp(_ id: CloudAgent.ID, message: String) async throws(CloudAgentError) {
        _ = try await fetch.send("POST", "/agents/\(id.key)/follow-up", body: ["message": message])
    }

    func events() -> AsyncStream<CloudAgentEvent> {
        AsyncStream { continuation in
            let task = Task {
                var failing = false
                while !Task.isCancelled {
                    do throws(CloudAgentError) {
                        var agents = try await list()
                        failing = false
                        continuation.yield(.agents(agents))
                        try await follow(&agents, into: continuation)
                    } catch {
                        if !failing { continuation.yield(.failed(error)) }
                        failing = true
                    }
                    try? await Task.sleep(for: retry)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Each message of the stream is one agent that changed. Never returns: a stream that ends is a failure.
    private func follow(
        _ agents: inout [CloudAgent], into continuation: AsyncStream<CloudAgentEvent>.Continuation
    ) async throws(CloudAgentError) -> Never {
        do {
            let (bytes, response) = try await server.session.bytes(for: fetch.request("GET", "/events"))
            try fetch.check(response)
            for try await line in bytes.lines where line.hasPrefix("data: ") {
                let changed = try agent(fetch.decode(Wire.self, from: Data(line.dropFirst(6).utf8)))
                if let index = agents.firstIndex(where: { $0.id == changed.id }) {
                    agents[index] = changed
                } else {
                    agents.append(changed)
                }
                continuation.yield(.agents(agents))
            }
        } catch let error as CloudAgentError {
            throw error
        } catch {
            throw fetch.unreachable(error)
        }
        throw .unreachable("the stream ended")
    }

    private func agent(_ wire: Wire) -> CloudAgent {
        CloudAgent(
            id: .init(provider: name, key: wire.id), name: wire.name, status: Self.statuses.status(of: [wire.status]),
            repository: wire.repository, branch: wire.branch, changeURL: wire.prUrl, webURL: wire.url,
            lastMessage: wire.summary.map { .init(text: $0) }, updatedAt: wire.updatedAt)
    }
}
