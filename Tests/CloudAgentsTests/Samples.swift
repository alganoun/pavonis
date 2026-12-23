import CloudAgents
import FakeServer
import Foundation
import Testing

/// Made-up data only.
func configJSON(_ overrides: [String: String] = [:]) throws -> Data {
    var object: [String: Any] = [
        "host": "forge.test", "project": "atelier/web", "triggerLabel": "agent::start", "botMarker": "atelier-bot",
        "statuses": [
            "agent::working": "running", "agent::question": "needsInput", "agent::done": "finished",
            "agent::failed": "error", "agent::stopped": "cancelled",
        ],
    ]
    object.merge(overrides) { $1 }
    return try JSONSerialization.data(withJSONObject: object)
}

func sampleConfig() throws -> LabelConfig { try JSONDecoder().decode(LabelConfig.self, from: configJSON()) }

/// For the tests that do not mind the time between two polls.
func quickPace() -> PollingPace { PollingPace(visible: .milliseconds(5), hidden: .milliseconds(5)) }

func url(_ text: String) throws -> URL { try #require(URL(string: text)) }

let atelier = Repository(host: "forge.test", project: "atelier/web")

private func quoted(_ text: String) -> String { "\"\(text)\"" }

func issueJSON(
    _ number: Int, labels: [String], title: String = "Add a refund button", updatedAt: String = "2026-12-20T10:00:00Z",
    comments: [String] = []
) -> String {
    let labels = labels.map(quoted).joined(separator: ",")
    let comments = comments.map { #"{"body":\#(quoted($0))}"# }.joined(separator: ",")
    return #"{"number":\#(number),"title":\#(quoted(title)),"labels":[\#(labels)],"updated_at":\#(quoted(updatedAt)),"#
        + #""url":"https://forge.test/atelier/web/-/issues/\#(number)","comments":[\#(comments)]}"#
}

func vendorAgentJSON(
    _ id: String, _ status: String, name: String = "Refund button", branch: String? = nil, pullRequest: String? = nil,
    summary: String? = nil
) -> String {
    let optional = [("branch", branch), ("pr_url", pullRequest), ("summary", summary)].compactMap { key, value in
        value.map { #","\#(key)":\#(quoted($0))"# }
    }.joined()
    return #"{"id":\#(quoted(id)),"name":\#(quoted(name)),"status":\#(quoted(status)),"#
        + #""repository":{"host":"forge.test","project":"atelier/web"},"url":"https://vendor.test/agents/\#(id)","#
        + #""updated_at":"2026-12-20T10:00:00Z"\#(optional)}"#
}

func jsonArray(_ items: String...) -> String { "[" + items.joined(separator: ",") + "]" }

/// What the server received, as a dictionary of words.
func words(_ request: FakeServer.Request) throws -> [String: String] {
    try JSONDecoder().decode([String: String].self, from: request.body)
}

extension CloudAgentEvent {
    var agents: [CloudAgent]? {
        if case .agents(let agents) = self { agents } else { nil }
    }

    var failure: CloudAgentError? {
        if case .failed(let error) = self { error } else { nil }
    }
}

extension CloudAgentError {
    var isUnreachable: Bool {
        if case .unreachable = self { true } else { false }
    }
}
