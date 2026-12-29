import FakeGitLab
import Foundation
import Testing

@testable import GitLab
@testable import Pavonis

/// What the model sends to GitLab to merge, request by request, and what it shows.
@MainActor
@Suite struct MergeWritingTests {
    private let request = "/api/v4/projects/atelier%2Fweb/merge_requests/328"
    private let sha = "0000000000000000000000000000000000032801"
    private let newSha = "1111111111111111111111111111111111111111"

    /// The made-up project in space "one", read, where !328 can be merged unless `ready` is false. With `writes` false,
    /// anything but a read fails the test.
    private func withProject(
        writes: Bool = true, ready: Bool = true, _ body: (FakeGitLab, SpaceTickets) async throws -> Void
    ) async throws {
        try await FakeGitLab.with(writes: writes) { server in
            if ready { server.change(request: 328, to: FakeGitLab.ready) }
            let tickets = SpaceTickets(
                tokens: FakeTokens([server.host: try server.token]), session: server.session, now: { FakeGitLab.now })
            try await tickets.save(try settings(server), token: nil, for: "one")
            try await read(tickets)
            try await body(server, tickets)
        }
    }

    private func settings(_ server: FakeGitLab, allowed: Bool = true) throws -> ProjectSettings {
        ProjectSettings(project: try server.project, labels: FakeGitLab.rules, allowsWriting: allowed)
    }

    private func eventually(_ what: Testing.Comment, _ isTrue: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !isTrue() {
            try #require(ContinuousClock.now < deadline, what)
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    private func read(_ tickets: SpaceTickets) async throws {
        try await eventually("the reading ends") { tickets.entries["one"]?.reading == .done }
    }

    /// Prepares the merge of !328, and waits for what it reads, its page too.
    private func prepare(_ tickets: SpaceTickets) async throws {
        tickets.prepareMerge(328, in: "one")
        await tickets.mergeReadings["one"]?.value
        try await eventually("the page is read") { tickets.entries["one"]?.requests[328]?.details != nil }
        try #require(tickets.entries["one"]?.merge?.draft != nil)
    }

    /// Until all that was sent has its answer, and the project is read again.
    private func sent(_ tickets: SpaceTickets) async throws {
        for sending in tickets.writings.values { await sending.value }
        try await read(tickets)
    }

    private func pageRead(_ tickets: SpaceTickets) async {
        await tickets.readRequest(328, in: "one")?.value
    }

    private func merge(_ tickets: SpaceTickets) -> PendingMerge? { tickets.entries["one"]?.merge }
    private func step(_ tickets: SpaceTickets) -> PendingMerge.Step? { merge(tickets)?.step }
    private func draft(_ tickets: SpaceTickets) throws -> MergeDraft { try #require(merge(tickets)?.draft) }

    private func since(_ tickets: SpaceTickets) throws -> MergeSight {
        guard case .changed(let since) = step(tickets) else {
            Issue.record("\(String(describing: step(tickets)))")
            throw CancellationError()
        }
        return since
    }

    /// What the list and the page say of !328.
    private func states(_ tickets: SpaceTickets) -> [String?] {
        let entry = tickets.entries["one"]
        return [entry?.list?.request(328)?.state, entry?.requests[328]?.details?.request.state]
    }

    /// The requests since `mark`: the method, the path and the body.
    private func requests(_ server: FakeGitLab, since mark: Int) -> [String] {
        server.requests.dropFirst(mark).map { request in
            let body = String(decoding: request.body, as: UTF8.self)
            return "\(request.method) \(request.path)" + (body.isEmpty ? "" : " \(body)")
        }
    }

    private func put(_ sha: String) -> String {
        #"PUT \#(request)/merge {"merge_commit_message":"Merge branch 'feat/1842-refund' into 'main'\n\n"#
            + #"Plafond de remboursement\n\nSee merge request atelier/web!328","sha":"\#(sha)","#
            + #""should_remove_source_branch":true,"squash":false}"#
    }

    // MARK: Nothing by surprise

    @Test func openingEditingAskingAndCancellingSendNothing() async throws {
        try await withProject(writes: false) { server, tickets in
            tickets.openRequests(in: "one")
            tickets.open(.request(328), in: "one")
            try await prepare(tickets)
            #expect(step(tickets) == .editing)
            tickets.editMerge(in: "one") { $0.message = "Un message" }
            tickets.askMerge(in: "one")
            #expect(step(tickets) == .confirming)
            tickets.editMerge(in: "one") { $0.message = "Trop tard" }
            #expect(try draft(tickets).message == "Un message")
            tickets.backToMerge(in: "one")
            #expect(step(tickets) == .editing)

            server.pipeline("running")
            await pageRead(tickets)
            let following = Task { await tickets.followRequest(328, in: "one", every: .milliseconds(5)) }
            let mark = server.requests.count
            try await eventually("asked again") { server.requests.count > mark + 4 }
            server.pipeline("success")
            await following.value
            #expect(step(tickets) == .editing && merge(tickets) != nil)

            tickets.cancelMerge(in: "one")
            #expect(merge(tickets) == nil)
            try await prepare(tickets)
            tickets.askMerge(in: "one")
            tickets.cancelMerge(in: "one")
            tickets.merge(in: "one")
            try await sent(tickets)
            #expect(merge(tickets) == nil && tickets.writings.isEmpty && server.writes.isEmpty)
        }
    }

    @Test func onlyAConfirmedMergeIsSent() async throws {
        try await withProject(writes: false) { server, tickets in
            tickets.merge(in: "one")
            server.answers { $0.path.hasSuffix("/merge_requests/328") ? .held : .project }
            tickets.prepareMerge(328, in: "one")
            #expect(merge(tickets)?.state == .reading)
            tickets.askMerge(in: "one")
            tickets.merge(in: "one")
            server.release()
            await tickets.mergeReadings["one"]?.value

            let draft = try draft(tickets)
            let steps: [PendingMerge.Step] = [
                .editing, .changed(since: draft.base), .failed(.unreachable), .sending,
            ]
            for step in steps {
                tickets.entries["one"]?.merge?.state = .drafted(draft, step)
                tickets.merge(in: "one")
            }
            // While one is being sent, nothing touches it.
            tickets.editMerge(in: "one") { $0.message = "Trop tard" }
            tickets.askMerge(in: "one")
            tickets.backToMerge(in: "one")
            tickets.cancelMerge(in: "one")
            tickets.prepareMerge(328, in: "one")
            #expect(merge(tickets)?.state == .drafted(draft, .sending))
            #expect(tickets.writings.isEmpty && server.writes.isEmpty)
        }
    }

    @Test func aConfirmedMergeIsReadAgainThenSentOnce() async throws {
        try await withProject { server, tickets in
            tickets.openRequests(in: "one")
            tickets.open(.request(328), in: "one")
            try await prepare(tickets)
            tickets.askMerge(in: "one")
            let mark = server.requests.count

            tickets.merge(in: "one")
            tickets.merge(in: "one")
            #expect(step(tickets) == .sending)
            try await sent(tickets)
            await pageRead(tickets)

            let all = requests(server, since: mark)
            #expect(Array(all.prefix(2)) == ["GET \(request)", put(sha)])
            #expect(all.dropFirst(2).allSatisfy { $0.hasPrefix("GET ") })
            #expect(all.dropFirst(2).contains("GET /api/v4/projects/atelier%2Fweb"), "the project is read again")
            #expect(merge(tickets) == nil)
            #expect(states(tickets) == ["merged", "merged"])
            #expect(tickets.entries["one"]?.openedRequest?.state == "merged")

            tickets.merge(in: "one")
            tickets.prepareMerge(328, in: "one")
            #expect(merge(tickets) == nil, "it is no longer open")
        }
    }

    @Test(arguments: [AppLanguage.french, .english])
    func theMergeThatIsSentIsTheSameInBothLanguages(_ language: AppLanguage) async throws {
        try await AppLanguage.$current.withValue(language) {
            try await withProject { server, tickets in
                try await prepare(tickets)
                tickets.askMerge(in: "one")
                let mark = server.requests.count
                tickets.merge(in: "one")
                try await sent(tickets)
                #expect(requests(server, since: mark).filter { $0.hasPrefix("PUT") } == [put(sha)])
            }
        }
    }

    @Test func theListAndThePageSayMergedAsSoonAsGitLabAnswers() async throws {
        try await withProject { server, tickets in
            try await prepare(tickets)
            tickets.askMerge(in: "one")
            // Nothing can be read once it is merged.
            server.answers { request in
                request.method == "PUT" ? .project : server.writes.isEmpty ? .project : .status(500)
            }
            tickets.merge(in: "one")
            for sending in tickets.writings.values { await sending.value }
            #expect(merge(tickets) == nil && states(tickets) == ["merged", "merged"])
        }
    }

    @Test func whatGitLabWouldNotMergeCannotBeAsked() async throws {
        try await withProject(writes: false, ready: false) { server, tickets in
            try await prepare(tickets)
            #expect(try draft(tickets).base.request.readiness == .draft)
            tickets.askMerge(in: "one")
            #expect(step(tickets) == .editing)
            tickets.merge(in: "one")

            tickets.prepareMerge(319, in: "one")
            #expect(merge(tickets)?.iid == 328, "a merged one is not prepared")
            try await sent(tickets)
            #expect(server.writes.isEmpty)
        }
    }

    // MARK: Changed meanwhile

    @Test func aMergeRequestThatChangedIsNotMergedUntilItIsConfirmedAgain() async throws {
        try await withProject { server, tickets in
            try await prepare(tickets)
            tickets.editMerge(in: "one") { $0.removesSource = true }
            tickets.askMerge(in: "one")
            server.change(request: 328, to: ["sha": newSha])
            tickets.merge(in: "one")
            try await sent(tickets)
            await pageRead(tickets)
            #expect(server.writes.isEmpty)
            #expect(try since(tickets).request.sha == sha)
            #expect(try draft(tickets).base.request.sha == newSha)

            tickets.merge(in: "one")
            try await sent(tickets)
            #expect(server.writes.isEmpty, "not without another confirmation")

            tickets.askMerge(in: "one")
            let mark = server.requests.count
            tickets.merge(in: "one")
            try await sent(tickets)
            #expect(Array(requests(server, since: mark).prefix(2)) == ["GET \(request)", put(newSha)])
            #expect(server.writes.count == 1 && merge(tickets) == nil)
        }
    }

    @Test func newCommitsSeenByThePageTakeTheConfirmationBack() async throws {
        try await withProject(writes: false) { server, tickets in
            try await prepare(tickets)
            tickets.askMerge(in: "one")
            server.change(request: 328, to: ["sha": newSha])
            await pageRead(tickets)
            #expect(try since(tickets).request.sha == sha)
            tickets.merge(in: "one")
            try await sent(tickets)
            #expect(server.writes.isEmpty)
        }
    }

    @Test func thePreparedMergeFollowsWhatThePageReads() async throws {
        try await withProject(writes: false) { server, tickets in
            try await prepare(tickets)
            tickets.editMerge(in: "one") { $0.squashMessage = "Tapé" }

            // What GitLab thinks of it changes nothing that was written.
            server.pipeline("running")
            await pageRead(tickets)
            #expect(step(tickets) == .editing)
            #expect(try draft(tickets).base.pipeline?.state == .running)

            server.change(request: 328, to: ["title": "Autre titre"])
            await pageRead(tickets)
            #expect(try since(tickets).request.title == "Plafond de remboursement")
            #expect(try draft(tickets).message.contains("Autre titre"))
            #expect(try draft(tickets).squashMessage == "Tapé")

            // The user is told what changed since what they had seen, until they ask again.
            server.change(request: 328, to: ["target_branch": "release"])
            await pageRead(tickets)
            #expect(try since(tickets).request.title == "Plafond de remboursement")
            await pageRead(tickets)
            #expect(try since(tickets).request.targetBranch == "main")

            // Under a confirmation, even the pipeline takes it back.
            tickets.askMerge(in: "one")
            server.pipeline("success")
            await pageRead(tickets)
            #expect(try since(tickets).pipeline?.state == .running)

            // After a failure too.
            let draft = try draft(tickets)
            tickets.entries["one"]?.merge?.state = .drafted(draft, .failed(.notAllowed))
            await pageRead(tickets)
            #expect(step(tickets) == .failed(.notAllowed), "nothing changed")
            server.pipeline("failed")
            await pageRead(tickets)
            #expect(try since(tickets) == draft.base)
        }
    }

    // MARK: Failures

    @Test func aMergeWhoseAnswerIsLostIsNotSentTwice() async throws {
        try await withProject { server, tickets in
            try await prepare(tickets)
            tickets.askMerge(in: "one")
            server.answers { $0.method == "PUT" ? .lost : .project }
            tickets.merge(in: "one")
            try await sent(tickets)
            try await eventually("the page says it") { step(tickets) != .failed(.noNetwork) }

            #expect(server.writes.count == 1)
            #expect(try draft(tickets).base.request.state == "merged")
            #expect(try since(tickets).request.state == "opened")
            #expect(states(tickets) == ["merged", "merged"])
            tickets.askMerge(in: "one")
            tickets.merge(in: "one")
            try await sent(tickets)
            #expect(server.writes.count == 1)
        }
    }

    @Test func aRefusalSaysWhyAndCanBeConfirmedAgain() async throws {
        try await withProject { server, tickets in
            try await prepare(tickets)
            tickets.askMerge(in: "one")
            server.answers { $0.method == "PUT" ? .status(401) : .project }
            tickets.merge(in: "one")
            try await sent(tickets)
            #expect(step(tickets) == .failed(.notAllowed))
            tickets.merge(in: "one")
            try await sent(tickets)
            #expect(server.writes.count == 1, "not without another confirmation")
            tickets.askMerge(in: "one")
            #expect(step(tickets) == .confirming)
        }
    }

    // MARK: The switch

    @Test func turningTheSwitchOffDropsTheMergeAndNothingIsSent() async throws {
        try await withProject(writes: false) { server, tickets in
            try await prepare(tickets)
            tickets.askMerge(in: "one")
            let draft = try draft(tickets)
            try await tickets.save(try settings(server, allowed: false), token: nil, for: "one")
            #expect(merge(tickets) == nil)
            tickets.merge(in: "one")
            tickets.prepareMerge(328, in: "one")
            #expect(merge(tickets) == nil)

            // As if one had been left there: each method checks the switch by itself.
            tickets.entries["one"]?.merge = PendingMerge(iid: 328, state: .drafted(draft, .confirming))
            tickets.merge(in: "one")
            tickets.editMerge(in: "one") { $0.message = "Interdit" }
            tickets.backToMerge(in: "one")
            #expect(merge(tickets)?.state == .drafted(draft, .confirming))
            tickets.entries["one"]?.merge?.state = .drafted(draft, .editing)
            tickets.askMerge(in: "one")
            #expect(step(tickets) == .editing)
            try await sent(tickets)
            #expect(tickets.writings.isEmpty && server.writes.isEmpty)
        }
    }

    @Test func stoppingWhatIsSentLeavesAFailure() async throws {
        try await withProject(writes: false) { server, tickets in
            try await prepare(tickets)
            tickets.askMerge(in: "one")
            server.answers { $0.path.hasSuffix("/merge_requests/328") ? .held : .project }
            tickets.merge(in: "one")
            for stopped in tickets.stopWritings("one") { await stopped.value }
            #expect(step(tickets) == .failed(.unreachable))
            server.release()
            try await read(tickets)
            #expect(server.writes.isEmpty)
        }
    }

    @Test func aReadingThatIsCancelledSaysNothing() async throws {
        try await withProject(writes: false) { server, tickets in
            server.answers { $0.path.hasSuffix("/merge_requests/328") ? .held : .project }
            tickets.prepareMerge(328, in: "one")
            let reading = tickets.mergeReadings["one"]
            tickets.cancelMerge(in: "one")
            server.release()
            await reading?.value
            #expect(merge(tickets) == nil)
        }
    }

    @Test func aReadingThatFailsSaysWhy() async throws {
        try await withProject(writes: false) { server, tickets in
            server.answers { $0.path.hasSuffix("/merge_requests/328") ? .status(500) : .project }
            tickets.prepareMerge(328, in: "one")
            await tickets.mergeReadings["one"]?.value
            #expect(merge(tickets)?.state == .unread(.serverFailed(status: 500)))
            server.answers { _ in .project }
            try await prepare(tickets)
            #expect(step(tickets) == .editing)
        }
    }
}
