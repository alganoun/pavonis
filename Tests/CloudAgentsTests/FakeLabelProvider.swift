import CloudAgents
import FakeServer
import Foundation

/// A forge where labels start the agents: a small proof of the protocol, not the real provider.
struct FakeLabelProvider: CloudAgentProvider {
    /// An issue, as the fake forge gives it.
    private struct Issue: Decodable {
        struct Comment: Decodable { var body: String }
        var number: Int
        var title: String
        var labels: [String]
        var updatedAt: Date
        var url: URL
        var comments: [Comment]
    }

    let name: String
    let config: LabelConfig
    let server: FakeServer
    /// Between two polls.
    let interval: Duration

    private var fetch: Fetch { Fetch(server: server) }
    private var issues: String { "/projects/\(config.repository.project)/issues" }

    init(name: String = "fake-labels", config: LabelConfig, server: FakeServer, interval: Duration) {
        (self.name, self.config, self.server, self.interval) = (name, config, server, interval)
    }

    func list() async throws(CloudAgentError) -> [CloudAgent] {
        try fetch.decode([Issue].self, from: try await fetch.send("GET", issues)).map(agent)
    }

    func get(_ id: CloudAgent.ID) async throws(CloudAgentError) -> CloudAgent {
        try agent(fetch.decode(Issue.self, from: try await fetch.send("GET", "\(issues)/\(id.key)")))
    }

    func launch(_ launch: CloudAgentLaunch) async throws(CloudAgentError) -> CloudAgent {
        guard case .issue(let number) = launch.work else { throw .unsupported("a prompt") }
        return try await addTriggerLabel(to: String(number))
    }

    func followUp(_ id: CloudAgent.ID, message: String) async throws(CloudAgentError) {
        _ = try await fetch.send("POST", "\(issues)/\(id.key)/comments", body: ["body": message])
        _ = try await addTriggerLabel(to: id.key)
    }

    func events() -> AsyncStream<CloudAgentEvent> {
        AsyncStream { continuation in
            let task = Task {
                var last: [CloudAgent]?
                var failing = false
                while !Task.isCancelled {
                    do throws(CloudAgentError) {
                        let agents = try await list()
                        if agents != last { continuation.yield(.agents(agents)) }
                        (last, failing) = (agents, false)
                    } catch {
                        if !failing { continuation.yield(.failed(error)) }
                        // The list after an outage is given again, even if it did not change: it says the outage is over.
                        (last, failing) = (nil, true)
                    }
                    try? await Task.sleep(for: interval)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func addTriggerLabel(to key: String) async throws(CloudAgentError) -> CloudAgent {
        let body = ["label": config.triggerLabel]
        return try agent(
            fetch.decode(Issue.self, from: try await fetch.send("POST", "\(issues)/\(key)/labels", body: body)))
    }

    private func agent(_ issue: Issue) -> CloudAgent {
        CloudAgent(
            id: .init(provider: name, key: String(issue.number)), name: issue.title,
            status: config.status(of: issue.labels), repository: config.repository, webURL: issue.url,
            lastMessage: issue.comments.last { $0.body.contains(config.botMarker) }?.body, updatedAt: issue.updatedAt)
    }
}
