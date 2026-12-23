import FakeGitLab
import Foundation
import GitLab
import Testing

/// All that is read of one merge request, on the fake server.
@Suite struct MergeRequestTests {
    private func withReader(_ body: (FakeGitLab, GitLabReader) async throws -> Void) async throws {
        try await FakeGitLab.with { server in
            // Small pages, so that the jobs take several.
            try await body(
                server,
                GitLabReader(project: server.project, token: server.token, session: server.session, pageSize: 20))
        }
    }

    @Test func aMergeRequestHasItsPipelineItsJobsItsPeopleAndItsFiles() async throws {
        try await withReader { _, reader in
            let details = try await reader.details(of: 328)
            #expect(details.request.title == "Plafond de remboursement" && details.request.readiness == .draft)
            #expect(details.request.reviewers?.map(\.name) == ["Camille Marin"])
            #expect(details.pipeline?.id == 8421 && details.pipeline?.state == .passed)
            #expect(details.pipeline?.duration == 736 && !details.isMoving)
            let jobs = try #require(details.jobs)
            #expect(jobs.count == 55 && jobs.first?.name == "unit:payments")
            #expect(jobs.count { $0.state == .passed } == 45 && jobs.count { $0.state == .manual } == 8)
            #expect(details.approvals?.left == 1 && details.approvals?.people == [])
            #expect(details.files?.map(\.newPath) == ["src/payments/refund.ts", "tests/refund.spec.ts"])
        }
    }

    @Test(arguments: [("running", PipelineStatus.running, true), ("failed", .failed, false)])
    func thePipelineIsAsGitLabSaysNow(_ word: String, _ state: PipelineStatus, _ isMoving: Bool) async throws {
        try await withReader { server, reader in
            server.pipeline(word)
            let details = try await reader.details(of: 328)
            #expect(details.pipeline?.state == state && details.isMoving == isMoving)
            #expect(details.jobs?.first { $0.name == "integration:refund" }?.state == state)
        }
    }

    @Test func aJobThatMayFailDoesNotReadAsAFailure() async throws {
        try await withReader { server, reader in
            let jobs =
                #"[{"id":1,"name":"lint","stage":"test","status":"failed","allow_failure":true,"duration":null},"#
                + #"{"id":2,"name":"new","stage":"test","status":"a_new_word"}]"#
            server.answers { $0.path.hasSuffix("/jobs") ? .status(200, body: jobs) : .project }
            let read = try await reader.details(of: 328).jobs
            #expect(read?.map(\.state) == [.tolerated, .waiting])
        }
    }

    @Test func aPipelineThatStartsAnotherOneCountsAmongTheJobs() async throws {
        try await withReader { server, reader in
            let bridge = #"[{"id":1,"name":"child","stage":"deploy","status":"failed","allow_failure":false}]"#
            server.answers { $0.path.hasSuffix("/bridges") ? .status(200, body: bridge) : .project }
            let jobs = try await reader.details(of: 328).jobs
            #expect(jobs?.count == 56 && jobs?.first?.name == "child" && jobs?.first?.state == .failed)
        }
    }

    @Test func whatTheProjectDoesNotShowIsLeftOut() async throws {
        try await withReader { server, reader in
            server.answers { request in
                ["/approvals", "/jobs", "/diffs"].contains { request.path.hasSuffix($0) } ? .status(403) : .project
            }
            let details = try await reader.details(of: 328)
            #expect(details.pipeline?.state == .passed)
            #expect(details.jobs == nil && details.approvals == nil && details.files == nil)

            // Anything else is a failure, not a project without jobs.
            server.answers { $0.path.hasSuffix("/jobs") ? .status(500) : .project }
            await #expect(throws: GitLabProblem.serverFailed(status: 500)) { try await reader.details(of: 328) }
            await #expect(throws: GitLabProblem.projectNotFound) { try await reader.details(of: 9) }
        }
    }

    @Test func theFilesAreReadAgainOnlyAfterNewCommits() async throws {
        try await withReader { server, reader in
            let first = try await reader.details(of: 328)
            let diffs = { server.requests.count { $0.path.hasSuffix("/diffs") } }
            #expect(diffs() == 1)
            let second = try await reader.details(of: 328, after: first)
            #expect(second.files == first.files && diffs() == 1)
            let other = try await reader.details(of: 319)
            let third = try await reader.details(of: 328, after: other)
            #expect(third.files == first.files && diffs() == 3)
        }
    }

    @Test func aFileThatIsTooBigSaysSo() async throws {
        try await withReader { _, reader in
            let files = try #require(try await reader.details(of: 319).files)
            #expect(files.map(\.isLeftOut) == [false, false, true])
            #expect(files.map(\.newFile) == [true, false, false] && files.map(\.renamedFile) == [false, true, false])
        }
    }

    @Test func anOlderGitLabDoesNotSayThatAFileIsTooBig() async throws {
        try await withReader { server, reader in
            func file(_ path: String, isRenamed: Bool) -> String {
                #"{"old_path":"a","new_path":"\#(path)","a_mode":"100644","b_mode":"100644","new_file":false,"#
                    + #""renamed_file":\#(isRenamed),"deleted_file":false,"diff":""}"#
            }
            let body = "[\(file("big.json", isRenamed: false)),\(file("moved.ts", isRenamed: true))]"
            server.answers { $0.path.hasSuffix("/diffs") ? .status(200, body: body) : .project }
            let files = try await reader.details(of: 328).files
            #expect(files?.map(\.isLeftOut) == [true, false])
        }
    }

    @Test func aForkWithABranchOfTheSameNameIsNotTheOneOfASession() async throws {
        try await withReader { server, reader in
            func request(_ iid: Int, from project: Int) -> String {
                #"{"id":\#(iid),"iid":\#(iid),"title":"a","state":"opened","source_branch":"main","#
                    + #""target_branch":"main","source_project_id":\#(project),"target_project_id":42,"#
                    + #""updated_at":"2026-12-01T15:02:00.000Z","#
                    + #""web_url":"https://gitlab.example/atelier/web/-/merge_requests/\#(iid)"}"#
            }
            let body = "[\(request(340, from: 42)),\(request(341, from: 99))]"
            server.answers { $0.path.hasSuffix("/42/merge_requests") ? .status(200, body: body) : .project }
            let list = TicketList(try await reader.tickets(now: FakeGitLab.now), rules: FakeGitLab.rules)
            #expect(list.request(ofBranch: "main")?.iid == 340)
        }
    }

    @Test(arguments: [
        ("mergeable", MergeRequest.Readiness.ready), ("not_approved", .approval), ("ci_must_pass", .pipelineNeeded),
        ("conflict", .conflict), ("unchecked", .checking), ("a_new_rule", .blocked),
    ])
    func whatIsMissingComesFromGitLab(_ word: String, _ readiness: MergeRequest.Readiness) async throws {
        try await withReader { server, reader in
            let request =
                #"{"id":1,"iid":328,"title":"a","state":"opened","source_branch":"b","target_branch":"main","#
                + #""updated_at":"2026-12-01T15:02:00.000Z","web_url":"https://gitlab.example/a/b/-/merge_requests/328","#
                + #""detailed_merge_status":"\#(word)"}"#
            server.answers { $0.path.hasSuffix("/328") ? .status(200, body: request) : .project }
            let details = try await reader.details(of: 328)
            #expect(details.request.readiness == readiness && details.isMoving == (readiness == .checking))
        }
    }

    @Test func theListHasTheOpenOnesFirstWithTheirTickets() async throws {
        try await withReader { _, reader in
            var tickets = try await reader.tickets(now: FakeGitLab.now)
            // The merged one was updated last.
            #expect(TicketList(tickets, rules: FakeGitLab.rules).requests?.map(\.iid) == [328, 319])
            func linked() throws -> [Int] {
                let list = TicketList(tickets, rules: FakeGitLab.rules)
                return list.tickets(of: try #require(list.request(328))).map(\.issue.iid)
            }
            var found = try linked()
            #expect(found == [1842])
            tickets.mergeRequests?[0].description = "Closes #1843"
            found = try linked()
            #expect(found == [1843])
            // Without a word that closes, the branch says it.
            tickets.mergeRequests?[0].description = nil
            found = try linked()
            #expect(found == [1842])

            let list = TicketList(tickets, rules: FakeGitLab.rules)
            #expect(list.request(ofBranch: "feat/1842-refund")?.iid == 328)
            #expect(list.request(ofBranch: "feat/1829-log") == nil, "it is merged")
        }
    }
}
