import FakeServer
import Foundation

extension FakeStore {
    /// What GitLab says of one merge request, of its pipeline, or of a part of it. Nil for a request about anything else.
    func mergeRequest(_ request: FakeServer.Request) -> FakeServer.Answer? {
        let details = Self.object(of: "merge_request_details") as? [String: [String: Any]] ?? [:]
        func head(_ one: [String: Any]?) -> [String: Any]? {
            (one?["more"] as? [String: Any])?["head_pipeline"] as? [String: Any]
        }
        if let match = request.path.wholeMatch(of: /\/api\/v4\/projects\/42\/pipelines\/([0-9]+)\/(jobs|bridges)/) {
            guard let one = details.values.first(where: { head($0)?["id"] as? Int == Int(match.1) }) else {
                return Self.notFound
            }
            let jobs = match.2 == "jobs" ? one["jobs"] as? [[String: Any]] ?? [] : []
            return Self.page(of: jobs.map(inPipeline), for: request)
        }
        let path = /\/api\/v4\/projects\/atelier%2Fweb\/merge_requests\/([0-9]+)(?:\/(approvals|diffs))?/
        guard let match = request.path.wholeMatch(of: path) else { return nil }
        guard var found = list("merge_requests")?.first(where: { $0["iid"] as? Int == Int(match.1) }),
            let one = details[String(match.1)]
        else { return Self.notFound }
        switch match.2 {
        case "diffs": return Self.page(of: one["diffs"] as? [[String: Any]] ?? [], for: request)
        case "approvals": return Self.reply(200, one["approvals"] ?? [:])
        default:
            found.merge(one["more"] as? [String: Any] ?? [:]) { $1 }
            if let pipeline = head(one) { found["head_pipeline"] = inPipeline(pipeline) }
            return Self.reply(200, found)
        }
    }

    /// "when" holds what differs while the pipeline is as asked.
    private func inPipeline(_ item: [String: Any]) -> [String: Any] {
        var item = item
        let when = item.removeValue(forKey: "when") as? [String: [String: Any]]
        return item.merging(when?[pipeline] ?? [:]) { $1 }
    }

    static func page(of items: [[String: Any]], for request: FakeServer.Request) -> FakeServer.Answer {
        let page = request.query["page"].flatMap(Int.init) ?? 1
        let size = request.query["per_page"].flatMap(Int.init) ?? 20
        let shown = Array(items.dropFirst((page - 1) * size).prefix(size))
        let body = try? JSONSerialization.data(withJSONObject: shown)
        return .reply(headers: ["X-Next-Page": page * size < items.count ? "\(page + 1)" : ""], body: body ?? Data())
    }
}
