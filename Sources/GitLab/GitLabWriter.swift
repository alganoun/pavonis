import Foundation

/// A ticket to create. Only what is set is sent.
public struct NewTicket: Equatable, Sendable {
    public var title: String
    public var description: String
    public var labels: [String]
    public var assignee: Person?
    /// The epic or the milestone that it belongs to.
    public var goal: Goal?

    public init(
        title: String, description: String = "", labels: [String] = [], assignee: Person? = nil, goal: Goal? = nil
    ) {
        (self.title, self.description, self.labels) = (title, description, labels)
        (self.assignee, self.goal) = (assignee, goal)
    }
}

/// Changes one project: the only type that can send something else than a GET. It sends each change once: an answer
/// that was lost does not say whether GitLab took it, so another try could do it twice.
public struct GitLabWriter: Sendable {
    public enum Outcome<Newer: Equatable & Sendable, Answer: Equatable & Sendable>: Equatable, Sendable {
        /// GitLab has something that the user has not seen: nothing was sent.
        case changed(Newer)
        case sent(Answer)
    }

    private let connection: GitLabConnection
    private let reader: GitLabReader

    /// Nil while the switch of the project is off. There is no other way to make one.
    public init?(_ settings: ProjectSettings, token: GitLabToken, session: URLSession = GitLabReader.session) {
        guard settings.allowsWriting else { return nil }
        connection = GitLabConnection(project: settings.project, token: token, session: session)
        reader = GitLabReader(project: settings.project, token: token, session: session)
    }

    /// Sends a change only to the ticket as the user saw it, which is read again first.
    public func send(_ draft: TicketDraft) async throws -> Outcome<Issue, Issue> {
        if draft.isEmpty { return .sent(draft.base) }
        let current = try await reader.issue(draft.base.iid)
        guard TicketDifference.between(draft.base, current).isEmpty else { return .changed(current) }
        let answer = try await write("PUT", "/issues/\(current.iid)", json(draft.update))
        return .sent(try connection.decode(answer))
    }

    /// Sends a comment unless people wrote others than those that the user knows. This also finds the user's own one,
    /// when the answer to a first try was lost.
    public func comment(
        _ text: String, on issue: Issue, knowing: Comments
    ) async throws -> Outcome<[Comment], Comment> {
        let known = Set(knowing.items.map(\.id))
        let unseen = try await reader.comments(of: issue).items.filter { !$0.system && !known.contains($0.id) }
        guard unseen.isEmpty else { return .changed(unseen) }
        return .sent(try await publish(text, on: issue.iid))
    }

    /// Adds a comment, whatever others wrote: the caller has looked.
    public func publish(_ text: String, on iid: Int) async throws -> Comment {
        try connection.decode(try await write("POST", "/issues/\(iid)/notes", json(["body": text])))
    }

    /// Adds a label so that GitLab says it was added now. It says nothing of a label that is there already, so that one
    /// is taken off first. The other labels are only there to stay.
    public func addAgain(_ label: String, with others: [String] = [], to issue: Issue) async throws -> Issue {
        let path = "/issues/\(issue.iid)"
        if issue.labels.contains(label) {
            _ = try await write("PUT", path, json(TicketDraft.Update(removeLabels: label)))
        }
        let answer: Issue = try connection.decode(
            try await write(
                "PUT", path, json(TicketDraft.Update(addLabels: ([label] + others).joined(separator: ",")))))
        // GitLab answers 200 and ignores what the user may not change.
        guard answer.labels.contains(label) else { throw GitLabProblem.notAllowed }
        return answer
    }

    /// Merges only what the user saw, which is read again first. GitLab also refuses when the last commit is not the
    /// one that is sent. It never asks to merge later.
    public func merge(_ draft: MergeDraft) async throws -> Outcome<MergeSight, MergeRequest> {
        let iid = draft.base.request.iid
        let current = try await reader.sight(of: iid)
        guard current.isMergeable, MergeDifference.between(draft.base, current).isEmpty,
            let acceptance = draft.acceptance
        else { return .changed(current) }
        let answer: Data
        do {
            answer = try await write("PUT", "/merge_requests/\(iid)/merge", json(acceptance))
        } catch GitLabProblem.tokenRefused {
            // The read just before worked with the same token: it is this account that may not merge.
            throw GitLabProblem.notAllowed
        } catch GitLabProblem.serverFailed(let status) where [405, 409, 422].contains(status) {
            // Something may have changed between the read and the write.
            guard let newer = try? await reader.sight(of: iid),
                !MergeDifference.between(draft.base, newer).isEmpty
            else { throw GitLabProblem.serverFailed(status: status) }
            return .changed(newer)
        }
        let merged: MergeRequest = try connection.decode(answer)
        guard merged.state == "merged" else { throw GitLabProblem.notUnderstood }
        return .sent(merged)
    }

    public func delete(_ comment: Comment, of issue: Issue) async throws {
        _ = try await write("DELETE", "/issues/\(issue.iid)/notes/\(comment.id)")
    }

    public func create(_ ticket: NewTicket) async throws -> Issue {
        struct Creation: Encodable {
            var title: String
            var description: String?
            var labels: String?
            var assigneeIds: [Int]?
            var milestoneId: Int?
            var epicId: Int?
        }
        var creation = Creation(title: ticket.title)
        if !ticket.description.isEmpty { creation.description = ticket.description }
        if !ticket.labels.isEmpty { creation.labels = ticket.labels.joined(separator: ",") }
        creation.assigneeIds = ticket.assignee.map { [$0.id] }
        switch ticket.goal?.kind {
        case .epic: creation.epicId = ticket.goal?.number
        case .milestone: creation.milestoneId = ticket.goal?.number
        case nil: break
        }
        return try connection.decode(try await write("POST", "/issues", json(creation)))
    }

    private func json(_ value: some Encodable) throws -> Data {
        let encoder = GitLabJSON.encoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }

    /// The only way out for anything else than a GET.
    private func write(_ method: String, _ path: String, _ body: Data? = nil) async throws -> Data {
        var request = try connection.request(connection.projectPath + path)
        request.httpMethod = method
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        // So that turning the switch off stops what has not left yet.
        try Task.checkCancellation()
        return try await connection.checked(connection.send(request)).data
    }
}
