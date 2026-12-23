import FakeServer
import Foundation

/// What the fake holds: the files of the made-up project, and in memory what was written to them.
struct FakeStore {
    /// Made-up issues come again until there are that many.
    let tickets: Int?
    /// Whether cloud agents work on some issues, as `agents.json` says.
    let agents: Bool
    /// What the pipeline of !328 is.
    var pipeline = "success"
    /// The lists that were written to, by the name of their file, as JSON.
    private var written: [String: Data] = [:]
    private var changes = 0

    init(tickets: Int?, agents: Bool) { (self.tickets, self.agents) = (tickets, agents) }

    func list(_ file: String) -> [[String: Any]]? {
        let data = written[file] ?? Self.data(of: file)
        let items = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: Any]] }
        guard file == "issues", written[file] == nil else { return items }
        let all = tickets.flatMap { count in items.map { Self.repeated($0, count) } } ?? items
        return agents ? all?.map(labelled) : all
    }

    /// What cloud agents add to one issue: "labels", "label_events", "notes" and "related_merge_requests".
    func agent(_ iid: Int) -> [String: Any] {
        agents ? Self.object(of: "agents")?[String(iid)] as? [String: Any] ?? [:] : [:]
    }

    /// The label events of an issue, those of `agents.json` first.
    func labelEvents(of iid: Int) -> [[String: Any]] {
        let later = list("label_events")?.filter { $0["iid"] as? Int == iid } ?? []
        return (agent(iid)["label_events"] as? [[String: Any]] ?? []) + later
    }

    /// Changes the labels of an issue as this person, or the bot, would: its label events say so. Of the labels of one
    /// scope, the last one stays.
    mutating func relabel(
        _ iid: Int, by user: [String: Any], _ edit: (inout [String: Any]) -> Void
    ) -> [String: Any]? {
        var (before, after): ([String], [String]) = ([], [])
        let issue = change(iid) { issue in
            before = issue["labels"] as? [String] ?? []
            edit(&issue)
            after = issue["labels"] as? [String] ?? []
            func scope(_ label: String) -> Substring? {
                label.range(of: "::", options: .backwards).map { label[..<$0.lowerBound] }
            }
            for added in after where !before.contains(added) {
                after.removeAll { $0 != added && scope($0) != nil && scope($0) == scope(added) }
            }
            issue["labels"] = after
        }
        guard let issue, let date = issue["updated_at"] else { return issue }
        var events = list("label_events") ?? []
        let changes =
            before.filter { !after.contains($0) }.map { ($0, "remove") }
            + after.filter { !before.contains($0) }.map { ($0, "add") }
        for (name, action) in changes {
            events.append([
                "id": 100_000 + events.count, "iid": iid, "user": user, "created_at": date, "action": action,
                "label": ["id": 300, "name": name],
            ])
        }
        keep("label_events", events)
        return issue
    }

    private func labelled(_ issue: [String: Any]) -> [String: Any] {
        var issue = issue
        let added = (issue["iid"] as? Int).flatMap { agent($0)["labels"] as? [String] } ?? []
        issue["labels"] = (issue["labels"] as? [String] ?? []) + added
        return issue
    }

    /// Changes a ticket as anyone would: it is updated later than before.
    mutating func change(_ iid: Int, _ edit: (inout [String: Any]) -> Void) -> [String: Any]? {
        var issues = list("issues") ?? []
        guard let index = issues.firstIndex(where: { $0["iid"] as? Int == iid }) else { return nil }
        edit(&issues[index])
        issues[index]["updated_at"] = time()
        keep("issues", issues)
        return issues[index]
    }

    /// Changes a merge request as anyone would: it is updated later than before. False when there is no such one.
    mutating func change(request iid: Int, _ edit: (inout [String: Any]) -> Void) -> Bool {
        var requests = list("merge_requests") ?? []
        guard let index = requests.firstIndex(where: { $0["iid"] as? Int == iid }) else { return false }
        edit(&requests[index])
        requests[index]["updated_at"] = time()
        keep("merge_requests", requests)
        return true
    }

    /// A new comment of this person. Nil when there is no such ticket.
    mutating func comment(_ body: String, on iid: Int, by author: [String: Any]) -> [String: Any]? {
        guard change(iid, { $0["user_notes_count"] = ($0["user_notes_count"] as? Int ?? 0) + 1 }) != nil else {
            return nil
        }
        var comments = list("comments") ?? []
        let note: [String: Any] = [
            "id": Self.next("id", in: comments), "body": body, "author": author, "created_at": time(), "system": false,
            "noteable_iid": iid,
        ]
        comments.append(note)
        keep("comments", comments)
        return note
    }

    func member(_ id: Int) -> [String: Any]? { list("members")?.first { $0["id"] as? Int == id } }

    /// As GitLab answers to what `GitLabWriter` sends. Without `agents`, scoped labels are left as they are.
    mutating func write(_ request: FakeServer.Request) -> FakeServer.Answer {
        let fields = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any] ?? [:]
        guard request.body.isEmpty || request.headers["Content-Type"] == "application/json" else {
            return .reply(status: 415)
        }
        let merging = /\/api\/v4\/projects\/atelier%2Fweb\/merge_requests\/([0-9]+)\/merge/
        if request.method == "PUT", let iid = request.path.wholeMatch(of: merging).flatMap({ Int($0.1) }) {
            return merge(iid, fields)
        }
        let path = /\/api\/v4\/projects\/atelier%2Fweb\/issues(?:\/([0-9]+)(\/notes(?:\/([0-9]+))?)?)?/
        guard let match = request.path.wholeMatch(of: path) else { return Self.notFound }
        let (iid, comment) = (match.1.flatMap { Int($0) }, match.3.flatMap { Int($0) })
        switch (request.method, iid, match.2 != nil, comment) {
        case ("POST", nil, false, nil): return create(fields)
        case ("PUT", let iid?, false, nil):
            let members = list("members") ?? []
            let edit = { (issue: inout [String: Any]) in Self.apply(fields, to: &issue, among: members) }
            let changed = agents ? relabel(iid, by: Self.object(of: "user") ?? [:], edit) : change(iid, edit)
            return changed.map { Self.reply(200, $0) } ?? Self.notFound
        case ("POST", let iid?, true, nil):
            guard let body = fields["body"] as? String, !body.isEmpty else { return .reply(status: 400) }
            let me = Self.object(of: "user") ?? [:]
            return self.comment(body, on: iid, by: me).map { Self.reply(201, $0) } ?? Self.notFound
        case ("DELETE", let iid?, true, let comment?): return remove(comment, of: iid)
        default: return .reply(status: 405)
        }
    }

    private static func apply(
        _ fields: [String: Any], to issue: inout [String: Any], among members: [[String: Any]]
    ) {
        for key in ["title", "description"] { issue[key] = fields[key] ?? issue[key] }
        let removed = Self.names(fields["remove_labels"])
        var labels = (issue["labels"] as? [String] ?? []).filter { !removed.contains($0) }
        labels += Self.names(fields["add_labels"] ?? fields["labels"]).filter { !labels.contains($0) }
        issue["labels"] = labels
        // Zero is nobody.
        if let ids = fields["assignee_ids"] as? [Int] {
            issue["assignees"] = ids.compactMap { id in members.first { $0["id"] as? Int == id } }
        }
        switch fields["state_event"] as? String {
        case "close": (issue["state"], issue["closed_at"]) = ("closed", issue["updated_at"])
        case "reopen": (issue["state"], issue["closed_at"]) = ("opened", NSNull())
        default: break
        }
    }

    private mutating func create(_ fields: [String: Any]) -> FakeServer.Answer {
        guard let title = fields["title"] as? String, !title.isEmpty else { return .reply(status: 400) }
        var issues = list("issues") ?? []
        let iid = Self.next("iid", in: issues)
        let now = time()
        var issue: [String: Any] = [
            "id": Self.next("id", in: issues), "iid": iid, "project_id": 42, "title": title, "description": NSNull(),
            "state": "opened", "labels": [String](), "assignees": [Any](), "author": Self.object(of: "user") ?? [:],
            "due_date": NSNull(), "created_at": now, "updated_at": now, "closed_at": NSNull(),
            "web_url": "https://gitlab.example/atelier/web/-/issues/\(iid)", "user_notes_count": 0,
            "merge_requests_count": 0,
        ]
        Self.apply(fields, to: &issue, among: list("members") ?? [])
        if let id = fields["milestone_id"] as? Int {
            issue["milestone"] = issues.compactMap { $0["milestone"] as? [String: Any] }.first {
                $0["id"] as? Int == id
            }
        }
        if let id = fields["epic_id"] as? Int {
            issue["epic"] = list("epics")?.first { $0["id"] as? Int == id }
        }
        issues.append(issue)
        keep("issues", issues)
        return Self.reply(201, issue)
    }

    private mutating func remove(_ id: Int, of iid: Int) -> FakeServer.Answer {
        var comments = list("comments") ?? []
        guard let index = comments.firstIndex(where: { $0["id"] as? Int == id && $0["noteable_iid"] as? Int == iid })
        else { return Self.notFound }
        comments.remove(at: index)
        keep("comments", comments)
        _ = change(iid) { $0["user_notes_count"] = max(($0["user_notes_count"] as? Int ?? 0) - 1, 0) }
        return .reply(status: 204)
    }

    private mutating func keep(_ file: String, _ items: [[String: Any]]) {
        written[file] = try? JSONSerialization.data(withJSONObject: items)
    }

    /// Later at each call.
    private mutating func time() -> String {
        changes += 1
        let date = FakeGitLab.now.addingTimeInterval(Double(changes))
        return date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }

    static let notFound = FakeServer.Answer.reply(status: 404, body: #"{"message":"404 Not Found"}"#)

    static func reply(_ status: Int, _ value: Any) -> FakeServer.Answer {
        .reply(status: status, body: (try? JSONSerialization.data(withJSONObject: value)) ?? Data())
    }

    static func data(of file: String, _ kind: String = "json") -> Data? {
        Bundle.module.url(forResource: file, withExtension: kind, subdirectory: "Project").flatMap {
            try? Data(contentsOf: $0)
        }
    }

    static func object(of file: String) -> [String: Any]? {
        data(of: file).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    private static func names(_ text: Any?) -> [String] {
        (text as? String)?.split(separator: ",").map(String.init) ?? []
    }

    private static func next(_ key: String, in items: [[String: Any]]) -> Int {
        (items.compactMap { $0[key] as? Int }.max() ?? 0) + 1
    }

    /// The copies have numbers of their own, and were updated up to two months before. `fake-gitlab.py` does the same.
    private static func repeated(_ issues: [[String: Any]], _ count: Int) -> [[String: Any]] {
        let format = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        return (0..<count).map { index in
            var issue = issues[index % issues.count]
            guard index >= issues.count, let iid = issue["iid"] as? Int, let page = issue["web_url"] as? String,
                let updated = (issue["updated_at"] as? String).flatMap({ try? format.parse($0) })
            else { return issue }
            let new = 2000 + index
            issue["id"] = 60000 + index
            issue["iid"] = new
            issue["web_url"] = page.replacingOccurrences(of: "/\(iid)", with: "/\(new)")
            issue["updated_at"] = updated.addingTimeInterval(-Double(index * 7 % 60) * 86400).formatted(format)
            return issue
        }
    }
}
