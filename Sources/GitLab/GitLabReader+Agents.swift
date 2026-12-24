import Foundation

/// What following the cloud agents of a project reads.
extension GitLabReader {
    /// Whose token this is.
    public func user() async throws -> Person { try await decode(answer("/user").data) }

    /// The open tickets with this label, and those closed lately.
    public func issues(labelled label: String, now: Date = .now) async throws -> [Issue] {
        let path = "\(projectPath)/issues"
        async let open = all(path, ["labels": label, "state": "opened"], as: Issue.self)
        async let closed = all(
            path, ["labels": label, "state": "closed", "updated_after": Self.closedLimit(now)], as: Issue.self)
        return try await Self.latest(open + closed)
    }

    /// Who added and removed which label.
    public func labelEvents(of iid: Int) async throws -> [LabelEvent] {
        try await all("\(projectPath)/issues/\(iid)/resource_label_events", as: LabelEvent.self)
    }

    /// The merge requests that GitLab links to the ticket, one that only names it too. Empty when the project does not
    /// show them.
    public func relatedRequests(of iid: Int) async throws -> [MergeRequest] {
        try await ifAny {
            try await all("\(projectPath)/issues/\(iid)/related_merge_requests", as: MergeRequest.self)
        } ?? []
    }

    /// The newest comment that matches, of those that people or programs wrote. Older pages are not read.
    public func lastComment(of iid: Int, where matches: (Comment) -> Bool) async throws -> Comment? {
        var next: Int? = 1
        while let number = next {
            let page = try await page(
                number, of: "\(projectPath)/issues/\(iid)/notes", ["sort": "desc", "order_by": "created_at"],
                as: Entry<Comment>.self)
            if let found = page.items.compactMap(\.item).first(where: { !$0.system && matches($0) }) {
                return found
            }
            next = page.next.flatMap { $0 > number ? $0 : nil }
        }
        return nil
    }
}
