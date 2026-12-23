import FakeServer
import Foundation

extension FakeStore {
    /// One merge request as GitLab gives it alone. What was changed wins over the file of the details.
    func request(_ iid: Int) -> [String: Any]? {
        let details = Self.object(of: "merge_request_details") as? [String: [String: Any]] ?? [:]
        guard var found = list("merge_requests")?.first(where: { $0["iid"] as? Int == iid }),
            let one = details[String(iid)]
        else { return nil }
        found.merge(one["more"] as? [String: Any] ?? [:]) { own, _ in own }
        if let pipeline = found["head_pipeline"] as? [String: Any] { found["head_pipeline"] = inPipeline(pipeline) }
        return found
    }

    /// Merges as GitLab does: only the commit that is named, and only what can be merged.
    mutating func merge(_ iid: Int, _ fields: [String: Any]) -> FakeServer.Answer {
        guard let found = request(iid) else { return Self.notFound }
        guard fields["sha"] as? String == found["sha"] as? String else {
            return .reply(status: 409, body: #"{"message":"SHA does not match HEAD of source branch"}"#)
        }
        guard found["state"] as? String == "opened", found["detailed_merge_status"] as? String == "mergeable",
            found["draft"] as? Bool != true
        else { return .reply(status: 405, body: #"{"message":"405 Method Not Allowed"}"#) }
        _ = change(request: iid) { ($0["state"], $0["detailed_merge_status"]) = ("merged", "not_open") }
        return request(iid).map { Self.reply(200, $0) } ?? Self.notFound
    }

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
        guard let iid = Int(match.1), let found = self.request(iid), let one = details[String(match.1)] else {
            return Self.notFound
        }
        switch match.2 {
        case "diffs": return Self.page(of: one["diffs"] as? [[String: Any]] ?? [], for: request)
        case "approvals":
            guard found["draft"] as? Bool == false else { return Self.reply(200, one["approvals"] ?? [:]) }
            // Once it is no draft, its reviewers have approved it.
            let people = found["reviewers"] as? [[String: Any]] ?? []
            return Self.reply(
                200, ["approvals_required": 1, "approvals_left": 0, "approved_by": people.map { ["user": $0] }])
        default: return Self.reply(200, found)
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
