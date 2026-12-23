import FakeGitLab
import Foundation
import Synchronization
import Testing

@testable import GitLab

private let project = "/api/v4/projects/atelier%2Fweb"
private let request = "\(project)/merge_requests/328"
private let sha = "0000000000000000000000000000000000032801"
private let newSha = "1111111111111111111111111111111111111111"
private let message =
    #"Merge branch 'feat/1842-refund' into 'main'\n\nPlafond de remboursement\n\n"#
    + #"See merge request atelier/web!328"#

private func settings(of server: FakeGitLab, allowsWriting: Bool = true) throws -> ProjectSettings {
    try ProjectSettings(project: server.project, labels: FakeGitLab.rules, allowsWriting: allowsWriting)
}

private func writer(of server: FakeGitLab) throws -> GitLabWriter {
    try #require(GitLabWriter(settings(of: server), token: server.token, session: server.session))
}

private func reader(of server: FakeGitLab) throws -> GitLabReader {
    try GitLabReader(project: server.project, token: server.token, session: server.session)
}

/// What the user sees of !328 and of its project when the merge is prepared.
private func draft(of server: FakeGitLab) async throws -> MergeDraft {
    let reader = try reader(of: server)
    return try await MergeDraft(reader.sight(of: 328), rules: reader.mergeRules())
}

/// The requests since `mark`: the method, the path and the body.
private func requests(_ server: FakeGitLab, since mark: Int) -> [String] {
    server.requests.dropFirst(mark).map { request in
        let body = String(decoding: request.body, as: UTF8.self)
        return "\(request.method) \(request.path)" + (body.isEmpty ? "" : " \(body)")
    }
}

private func changed(_ outcome: GitLabWriter.Outcome<MergeSight, MergeRequest>) throws -> MergeSight {
    guard case .changed(let current) = outcome else {
        Testing.Issue.record("\(outcome)")
        throw CancellationError()
    }
    return current
}

private func sent(_ outcome: GitLabWriter.Outcome<MergeSight, MergeRequest>) throws -> MergeRequest {
    guard case .sent(let merged) = outcome else {
        Testing.Issue.record("\(outcome)")
        throw CancellationError()
    }
    return merged
}

/// A server where !328 can be merged.
private func withReady(_ body: (FakeGitLab) async throws -> Void) async throws {
    try await FakeGitLab.with(writes: true) { server in
        server.change(request: 328, to: FakeGitLab.ready)
        try await body(server)
    }
}

@Suite struct MergeTests {
    @Test func aMergeIsSentOnceAfterTheMergeRequestIsReadAgain() async throws {
        try await withReady { server in
            let draft = try await draft(of: server)
            #expect(draft.base.isMergeable && draft.base.canMerge == true && draft.base.pipeline?.state == .passed)
            #expect(!draft.squashes && draft.removesSource)
            let mark = server.requests.count

            let merged = try sent(try await writer(of: server).merge(draft))

            #expect(
                requests(server, since: mark) == [
                    "GET \(request)",
                    #"PUT \#(request)/merge {"merge_commit_message":"\#(message)","sha":"\#(sha)","#
                        + #""should_remove_source_branch":true,"squash":false}"#,
                ])
            let put = try #require(server.writes.first)
            #expect(put.headers["PRIVATE-TOKEN"] == FakeGitLab.secret)
            #expect(put.headers["Content-Type"] == "application/json" && put.query.isEmpty)
            #expect(merged.state == "merged" && merged.sha == sha && merged.readiness == nil)
            #expect(merged.updatedAt > draft.base.request.updatedAt)
            #expect(try await reader(of: server).sight(of: 328).request == merged)
        }
    }

    @Test(
        arguments: [
            (["sha": newSha], MergeDifference.commits),
            (["target_branch": "release"], .target),
            (["source_branch": "feat/other"], .source),
            (["title": "Autre titre"], .title),
            (["description": "Réécrite"], .description),
            (["draft": true], .readiness),
            (["state": "closed"], .state),
            (["detailed_merge_status": "ci_still_running"], .readiness),
            (["user": ["can_merge": false]], .canMerge),
        ] as [([String: any Sendable], MergeDifference)])
    func aMergeRequestThatChangedMeanwhileIsNotMerged(
        _ theirs: [String: any Sendable], _ difference: MergeDifference
    ) async throws {
        try await withReady { server in
            let draft = try await draft(of: server)
            server.change(request: 328, to: theirs)
            let mark = server.requests.count
            let current = try changed(try await writer(of: server).merge(draft))
            #expect(MergeDifference.between(draft.base, current).contains(difference))
            #expect(requests(server, since: mark) == ["GET \(request)"])
        }
    }

    @Test func aPipelineThatStartedAgainStopsTheMerge() async throws {
        try await withReady { server in
            let draft = try await draft(of: server)
            server.pipeline("running")
            let current = try changed(try await writer(of: server).merge(draft))
            #expect(MergeDifference.between(draft.base, current) == [.pipeline])
            #expect(server.writes.isEmpty)
        }
    }

    @Test func aCommentOrTheDateOfAChangeDoesNotStopIt() async throws {
        try await withReady { server in
            let draft = try await draft(of: server)
            server.change(request: 328, to: ["user_notes_count": 3])
            #expect(try await reader(of: server).sight(of: 328).request.updatedAt > draft.base.request.updatedAt)
            #expect(try sent(try await writer(of: server).merge(draft)).state == "merged")
        }
    }

    @Test func whatGitLabWouldNotMergeIsNotAsked() async throws {
        try await FakeGitLab.with(writes: true) { server in
            let draft = try await draft(of: server)
            #expect(!draft.base.isMergeable)
            let mark = server.requests.count
            #expect(try changed(try await writer(of: server).merge(draft)) == draft.base)
            #expect(requests(server, since: mark) == ["GET \(request)"])
        }
    }

    @Test func aCommitThatArrivesBetweenTheReadAndTheWriteIsNotMerged() async throws {
        try await withReady { server in
            let draft = try await draft(of: server)
            let writer = try writer(of: server)
            server.answers { $0.method == "PUT" ? .held : .project }
            let mark = server.requests.count
            let merging = Task { try await writer.merge(draft) }
            let deadline = ContinuousClock.now + .seconds(10)
            while server.writes.isEmpty {
                try #require(ContinuousClock.now < deadline)
                try await Task.sleep(for: .milliseconds(5))
            }
            server.change(request: 328, to: ["sha": newSha])
            server.release()

            let current = try changed(try await merging.value)
            #expect(current.request.sha == newSha && current.request.state == "opened")
            let lines = server.requests.dropFirst(mark).map { "\($0.method) \($0.path)" }
            #expect(lines == ["GET \(request)", "PUT \(request)/merge", "GET \(request)"])
        }
    }

    @Test(arguments: [405, 409, 422])
    func aRefusalWithoutADifferenceIsAnError(_ status: Int) async throws {
        try await withReady { server in
            let draft = try await draft(of: server)
            server.answers { $0.method == "PUT" ? .status(status) : .project }
            let mark = server.requests.count
            await #expect(throws: GitLabProblem.serverFailed(status: status)) {
                try await writer(of: server).merge(draft)
            }
            let methods = server.requests.dropFirst(mark).map(\.method)
            #expect(methods == ["GET", "PUT", "GET"])
        }
    }

    @Test func aRefusalStaysOneWhenItCannotBeReadAgain() async throws {
        try await withReady { server in
            let draft = try await draft(of: server)
            let reads = Mutex(0)
            server.answers { request in
                if request.method == "PUT" { return .status(405) }
                let read = reads.withLock { count in
                    count += 1
                    return count
                }
                return read > 1 ? .failure(.timedOut) : .project
            }
            await #expect(throws: GitLabProblem.serverFailed(status: 405)) {
                try await writer(of: server).merge(draft)
            }
        }
    }

    @Test(
        arguments: [
            (FakeGitLab.Answer.status(401), GitLabProblem.notAllowed),
            (.status(403), .notAllowed),
            (.status(500), .serverFailed(status: 500)),
            (.failure(.timedOut), .unreachable),
            (.lost, .noNetwork),
            (.status(200, body: "{}"), .notUnderstood),
        ])
    func aMergeThatFailsSaysWhyAndIsNotTriedAgain(
        _ answer: FakeGitLab.Answer, _ problem: GitLabProblem
    ) async throws {
        try await withReady { server in
            let draft = try await draft(of: server)
            server.answers { $0.method == "PUT" ? answer : .project }
            let mark = server.requests.count
            await #expect(throws: problem) { try await writer(of: server).merge(draft) }
            #expect(server.requests.dropFirst(mark).map(\.method) == ["GET", "PUT"])
        }
    }

    @Test func anAnswerThatDoesNotSayMergedIsNotASuccess() async throws {
        try await withReady { server in
            let draft = try await draft(of: server)
            // What the server says of the merge request before anything is merged.
            let opened =
                #"{"id":70328,"iid":328,"title":"Plafond de remboursement","state":"opened","#
                + #""source_branch":"feat/1842-refund","target_branch":"main","#
                + #""updated_at":"2026-12-01T15:02:00.000Z","#
                + #""web_url":"https://gitlab.example/atelier/web/-/merge_requests/328"}"#
            server.answers { $0.method == "PUT" ? .status(200, body: opened) : .project }
            await #expect(throws: GitLabProblem.notUnderstood) { try await writer(of: server).merge(draft) }
            #expect(server.writes.count == 1)
        }
    }

    @Test func aMergeThatIsCancelledBeforeItLeavesIsNotSent() async throws {
        try await FakeGitLab.with { server in
            server.change(request: 328, to: FakeGitLab.ready)
            let draft = try await draft(of: server)
            let writer = try writer(of: server)
            let task = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                return try await writer.merge(draft)
            }
            await #expect(throws: CancellationError.self) { try await task.value }
        }
    }

    @Test func thereIsNoWayToMergeWhileTheSwitchIsOff() async throws {
        try await FakeGitLab.with { server in
            let off = try settings(of: server, allowsWriting: false)
            #expect(GitLabWriter(off, token: try server.token, session: server.session) == nil)
        }
    }

    /// What the project says, and what !328 asks for, give what is sent.
    @Test(
        arguments: [
            // A fast-forward makes no merge commit.
            (#""merge_method":"ff","squash_option":"default_off""#, false, #""squash":false}"#),
            (
                #""merge_method":"ff","squash_option":"always""#, false,
                #""squash":true,"squash_commit_message":"Plafond de remboursement"}"#
            ),
            (
                #""merge_method":"rebase_merge","squash_option":"always""#, false,
                #""squash":true,"squash_commit_message":"Plafond de remboursement"}"#
            ),
            // The merge request asks for it, the project never does it.
            (#""merge_method":"merge","squash_option":"never""#, true, #""squash":false}"#),
            (
                #""merge_method":"merge","squash_option":"default_off""#, true,
                #""squash":true,"squash_commit_message":"Plafond de remboursement"}"#
            ),
        ])
    func theProjectDecidesWhatIsSent(_ rules: String, _ squashOnMerge: Bool, _ end: String) async throws {
        try await withReady { server in
            server.change(request: 328, to: ["squash_on_merge": squashOnMerge])
            let body = #"{"path_with_namespace":"atelier/web",\#(rules)}"#
            server.answers { $0.path == project ? .status(200, body: body) : .project }
            let draft = try await draft(of: server)
            _ = try sent(try await writer(of: server).merge(draft))
            let mergeCommit = rules.contains(#""ff""#) ? "" : #""merge_commit_message":"\#(message)","#
            let sentBody = server.writes.first.map { String(decoding: $0.body, as: UTF8.self) }
            #expect(sentBody == #"{\#(mergeCommit)"sha":"\#(sha)","should_remove_source_branch":true,\#(end)"#)
        }
    }

    @Test func aProjectWithItsOwnModelsWritesTheMessagesItself() async throws {
        try await withReady { server in
            let rules =
                #"{"merge_method":"merge","squash_option":"always","#
                + #""merge_commit_template":"%{title}","squash_commit_template":"%{title} (%{reference})"}"#
            server.answers { $0.path == project ? .status(200, body: rules) : .project }
            var draft = try await draft(of: server)
            #expect(draft.message.isEmpty && draft.squashMessage.isEmpty)
            #expect(draft.rules.hasMergeTemplate && draft.rules.hasSquashTemplate)
            draft.removesSource = false
            _ = try sent(try await writer(of: server).merge(draft))
            #expect(
                server.writes.first.map { String(decoding: $0.body, as: UTF8.self) }
                    == #"{"sha":"\#(sha)","should_remove_source_branch":false,"squash":true}"#)
        }
    }

    @Test func whatTheUserTypedStaysOnANewerMergeRequest() async throws {
        try await withReady { server in
            var draft = try await draft(of: server)
            draft.squashMessage = "Mon message"
            draft.removesSource = false
            server.change(request: 328, to: ["title": "Plafond revu", "sha": newSha, "squash": true])
            let rebased = draft.rebased(on: try await reader(of: server).sight(of: 328))
            #expect(rebased.base.request.sha == newSha)
            #expect(rebased.message.contains("Plafond revu"), "not touched: written again")
            #expect(rebased.squashMessage == "Mon message" && !rebased.removesSource)
            #expect(rebased.squashes, "not touched: it follows the merge request")

            var typed = draft
            typed.message = "Tapé"
            #expect(typed.rebased(on: rebased.base).message == "Tapé")
        }
    }
}
