import FakeGitLab
import Foundation
import GitLab
import Testing

@testable import Pavonis

/// What the model sends to GitLab when the user asks, request by request, and what it shows.
@MainActor
@Suite struct TicketWritingTests {
    private let ticket = "/api/v4/projects/atelier%2Fweb/issues/1842"

    /// The made-up project in space "one", read. With `writes` false, anything but a read fails the test.
    private func withProject(
        writes: Bool = true, allowed: Bool = true, _ body: (FakeGitLab, SpaceTickets) async throws -> Void
    ) async throws {
        try await FakeGitLab.with(writes: writes) { server in
            let tickets = SpaceTickets(
                tokens: FakeTokens([server.host: try server.token]), session: server.session, now: { FakeGitLab.now })
            try await tickets.save(try settings(server, allowed: allowed), token: nil, for: "one")
            try await read(tickets)
            try await body(server, tickets)
        }
    }

    private func settings(_ server: FakeGitLab, allowed: Bool) throws -> ProjectSettings {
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

    /// Until all that was sent has its answer.
    private func sent(_ tickets: SpaceTickets) async {
        for sending in tickets.writings.values { await sending.value }
    }

    private func opened(_ tickets: SpaceTickets, _ iid: Int) async throws {
        tickets.open(iid, in: "one")
        try await eventually("the comments are read") { tickets.entries["one"]?.discussions[iid]?.comments != nil }
    }

    private func entry(_ tickets: SpaceTickets) throws -> SpaceTickets.Entry { try #require(tickets.entries["one"]) }

    private func row(_ tickets: SpaceTickets, _ iid: Int) throws -> TicketList.Row {
        try #require(tickets.entries["one"]?.list?.row(iid))
    }

    private func comments(_ tickets: SpaceTickets, _ iid: Int) -> [String] {
        (tickets.entries["one"]?.discussions[iid]?.comments?.items ?? []).filter { !$0.system }.map(\.body)
    }

    /// The requests since `mark`: the method, the path and the body.
    private func requests(_ server: FakeGitLab, since mark: Int) -> [String] {
        server.requests.dropFirst(mark).map { request in
            let body = String(decoding: request.body, as: UTF8.self)
            return "\(request.method) \(request.path)" + (body.isEmpty ? "" : " \(body)")
        }
    }

    private func writes(_ server: FakeGitLab) -> [String] { server.writes.map(\.method) }

    // MARK: Nothing by surprise

    @Test func readingOpeningPreparingAndCancellingSendNothing() async throws {
        try await withProject(writes: false) { server, tickets in
            try await opened(tickets, 1842)
            tickets.open(goal: "epic 61", in: "one")
            try await opened(tickets, 1843)
            tickets.read("one")
            try await read(tickets)

            #expect(tickets.move(1842, to: .inReview, in: "one"))
            tickets.edit(1842, in: "one") { $0.assignees = [] }
            tickets.toggleBox(line: 7, of: 1842, in: "one")
            #expect(try entry(tickets).change?.draft.differences.count == 3)
            tickets.type("Un commentaire", on: 1842, in: "one")
            tickets.cancelChange(in: "one")
            #expect(try entry(tickets).change == nil)
            tickets.readIfDue("one")
            tickets.read("one")
            try await read(tickets)
            await sent(tickets)
            #expect(tickets.writings.isEmpty && server.writes.isEmpty)
        }
    }

    @Test func withTheSwitchOffNothingIsPreparedNorSent() async throws {
        try await withProject(writes: false, allowed: false) { server, tickets in
            try await opened(tickets, 1842)
            let row = try row(tickets, 1842)
            tickets.move(1842, to: .inReview, in: "one")
            tickets.edit(1842, in: "one") { $0.state = "closed" }
            tickets.toggleBox(line: 7, of: 1842, in: "one")
            tickets.type("Un commentaire", on: 1842, in: "one")
            #expect(try entry(tickets).change == nil && entry(tickets).commentDrafts.isEmpty)

            // As if something had been left prepared: each method that sends checks the switch by itself.
            var wanted = row.issue
            wanted.state = "closed"
            let draft = TicketDraft(base: row.issue, wanted: wanted)
            let comment = try #require(tickets.entries["one"]?.discussions[1842]?.comments?.items.last)
            tickets.entries["one"]?.change = PendingChange(draft: draft)
            tickets.entries["one"]?.commentDrafts[1842] = CommentDraft(text: "Un commentaire")
            tickets.sendChange(in: "one")
            tickets.sendComment(of: 1842, in: "one")
            tickets.entries["one"]?.change = PendingChange(
                draft: draft, step: .sent(.init(undo: draft, missing: [])))
            tickets.entries["one"]?.commentDrafts[1842] = CommentDraft(step: .sent(PostedComment(comment: comment)))
            tickets.undoChange(in: "one")
            tickets.undoComment(of: 1842, in: "one")
            await #expect(throws: CancellationError.self) {
                try await tickets.create(NewTicket(title: "Interdit"), in: "one")
            }
            await sent(tickets)
            #expect(tickets.writings.isEmpty && server.writes.isEmpty)
        }
    }

    // MARK: A change

    @Test func aChangeIsReadAgainThenSentAndCanBeUndone() async throws {
        try await withProject { server, tickets in
            try await opened(tickets, 1842)
            #expect(tickets.move(1842, to: .inReview, in: "one"))
            // The list and the page show what GitLab has until the change is sent.
            #expect(try row(tickets, 1842).group == .inProgress)

            var mark = server.requests.count
            tickets.sendChange(in: "one")
            tickets.sendChange(in: "one")
            #expect(try entry(tickets).change?.step == .running)
            await sent(tickets)
            #expect(
                requests(server, since: mark) == [
                    "GET \(ticket)",
                    #"PUT \#(ticket) {"add_labels":"statut::en revue","remove_labels":"statut::en cours"}"#,
                ])
            #expect(try row(tickets, 1842).group == .inReview)
            guard case .sent(let receipt) = try entry(tickets).change?.step else {
                Issue.record("\(String(describing: try entry(tickets).change))")
                return
            }
            #expect(receipt.missing.isEmpty && !receipt.undo.isEmpty)

            mark = server.requests.count
            tickets.undoChange(in: "one")
            await sent(tickets)
            #expect(
                requests(server, since: mark) == [
                    "GET \(ticket)",
                    #"PUT \#(ticket) {"add_labels":"statut::en cours","remove_labels":"statut::en revue"}"#,
                ])
            #expect(try row(tickets, 1842).group == .inProgress)
            tickets.cancelChange(in: "one")
            #expect(try entry(tickets).change == nil)
        }
    }

    @Test func aChangeGoesOnUntilItIsSentAndGoesAwayWhenNothingIsLeft() async throws {
        try await withProject(writes: false) { _, tickets in
            tickets.move(1842, to: .inReview, in: "one")
            tickets.edit(1842, in: "one") { $0.assignees = [] }
            var change = try #require(try entry(tickets).change)
            #expect(change.draft.differences.count == 2 && change.step == .ready)

            // Back to what GitLab has.
            let alex = try row(tickets, 1842).issue.assignees
            tickets.move(1842, to: .inProgress, in: "one")
            tickets.edit(1842, in: "one") { $0.assignees = alex }
            #expect(try entry(tickets).change == nil)

            // Another ticket takes the place, but one that changes nothing does not.
            tickets.move(1842, to: .done, in: "one")
            tickets.move(1843, to: .inProgress, in: "one")
            change = try #require(try entry(tickets).change)
            #expect(change.draft.base.iid == 1842)
            tickets.move(1843, to: .done, in: "one")
            #expect(try entry(tickets).change?.draft.base.iid == 1843)
        }
    }

    @Test func aStatusThatNoLabelMeansIsNotPrepared() async throws {
        try await withProject(writes: false) { server, tickets in
            let settings = ProjectSettings(project: try server.project, allowsWriting: true)
            try await tickets.save(settings, token: nil, for: "one")
            try await read(tickets)
            #expect(!tickets.move(1842, to: .inReview, in: "one"))
            #expect(try entry(tickets).change == nil)
            #expect(tickets.move(1842, to: .done, in: "one"), "closing needs no label")
        }
    }

    @Test func whatChangedMeanwhileIsShownAndAskedAgain() async throws {
        try await withProject { server, tickets in
            tickets.move(1842, to: .done, in: "one")
            server.change(1842, to: ["title": "Autoriser deux remboursements"])
            tickets.sendChange(in: "one")
            await sent(tickets)
            #expect(server.writes.isEmpty)
            #expect(try row(tickets, 1842).issue.title == "Autoriser deux remboursements")
            var change = try #require(try entry(tickets).change)
            guard case .changed(let meanwhile) = change.step else {
                Issue.record("\(change)")
                return
            }
            #expect(meanwhile.seen.title == "Autoriser le remboursement partiel" && !meanwhile.dropsText)
            #expect(change.draft.base.title == "Autoriser deux remboursements")
            #expect(change.draft.differences == [.state(isClosed: true)])

            // More can be chosen, and the warning stays.
            tickets.edit(1842, in: "one") { $0.assignees = [] }
            change = try #require(try entry(tickets).change)
            #expect(change.step == .changed(meanwhile) && change.draft.differences.count == 2)

            tickets.sendChange(in: "one")
            await sent(tickets)
            #expect(writes(server) == ["PUT"])
            #expect(try row(tickets, 1842).group == .done)
        }
    }

    @Test func ticksAreNeverSentOverANewerDescription() async throws {
        try await withProject { server, tickets in
            tickets.toggleBox(line: 7, of: 1842, in: "one")
            #expect(try entry(tickets).change?.draft.changesText == true)
            server.change(1842, to: ["description": "Récrite par une autre personne."])
            tickets.sendChange(in: "one")
            await sent(tickets)
            let change = try #require(try entry(tickets).change)
            guard case .changed(let meanwhile) = change.step else {
                Issue.record("\(change)")
                return
            }
            #expect(meanwhile.dropsText && change.draft.isEmpty)
            #expect(try entry(tickets).description(of: row(tickets, 1842).issue) == "Récrite par une autre personne.")
            tickets.sendChange(in: "one")
            await sent(tickets)
            #expect(server.writes.isEmpty)
        }
    }

    @Test func aBoxIsTickedOnTheTextInSight() async throws {
        try await withProject { server, tickets in
            let shown = { try entry(tickets).description(of: row(tickets, 1842).issue) }
            // The status is prepared, then a reading brings another description.
            tickets.move(1842, to: .inReview, in: "one")
            server.change(1842, to: ["description": "- [ ] Une autre case"])
            tickets.read("one")
            try await read(tickets)
            tickets.toggleBox(line: 1, of: 1842, in: "one")
            try #expect(shown() == "- [x] Une autre case")
            #expect(try entry(tickets).change?.draft.base.description == "- [ ] Une autre case")
            // The user has seen that text: nothing is left to ask.
            tickets.sendChange(in: "one")
            await sent(tickets)
            #expect(writes(server) == ["PUT"])
            #expect(try row(tickets, 1842).issue.description == "- [x] Une autre case")
        }
    }

    @Test(arguments: [
        (403, GitLabProblem.notAllowed, false), (401, .tokenRefused, false), (422, .serverFailed(status: 422), false),
        (502, .serverFailed(status: 502), true), (0, .noNetwork, true),
    ])
    func aFailureKeepsTheChangeAndSaysWhetherItMayHaveArrived(
        status: Int, problem: GitLabProblem, mayHaveArrived: Bool
    ) async throws {
        try await withProject { server, tickets in
            tickets.move(1842, to: .done, in: "one")
            server.answers { request in
                guard request.method == "PUT" else { return .project }
                return status == 0 ? .failure(.notConnectedToInternet) : .status(status)
            }
            let readings = server.requests.count { $0.path.hasSuffix("/labels") }
            tickets.sendChange(in: "one")
            await sent(tickets)
            #expect(try entry(tickets).change?.step == .failed(problem))
            #expect(problem.mayHaveBeenReceived == mayHaveArrived)
            #expect(try entry(tickets).change?.draft.differences == [.state(isClosed: true)])
            // A lost answer: the list is read again, to show what GitLab has.
            try await read(tickets)
            #expect((server.requests.count { $0.path.hasSuffix("/labels") } > readings) == mayHaveArrived)

            server.answers { _ in .project }
            tickets.sendChange(in: "one")
            await sent(tickets)
            #expect(writes(server) == ["PUT", "PUT"])
            #expect(try row(tickets, 1842).group == .done)
        }
    }

    @Test func whatGitLabDidNotTakeIsSaid() async throws {
        try await withProject { server, tickets in
            tickets.edit(1842, in: "one") { $0.assignees = [] }
            // GitLab answers 200 and ignores what the user may not change.
            server.answers { request in
                request.method == "PUT"
                    ? .status(
                        200,
                        body: """
                            {"id":51842,"iid":1842,"title":"t","state":"opened","labels":[],"created_at":\
                            "2026-11-01T08:15:00Z","updated_at":"2026-12-01T14:22:31Z","web_url":\
                            "https://gitlab.example/atelier/web/-/issues/1842","assignees":\
                            [{"id":11,"username":"alex","name":"Alex Laurent"}]}
                            """)
                    : .project
            }
            tickets.sendChange(in: "one")
            await sent(tickets)
            guard case .sent(let receipt) = try entry(tickets).change?.step else {
                Issue.record("\(String(describing: try entry(tickets).change))")
                return
            }
            #expect(receipt.missing.count == 1 && receipt.undo.isEmpty)
            let count = server.requests.count
            tickets.undoChange(in: "one")
            await sent(tickets)
            #expect(server.requests.count == count, "nothing to put back")
        }
    }

    @Test func aReadingThatStartedBeforeAWriteDoesNotUndoIt() async throws {
        try await withProject { server, tickets in
            tickets.move(1842, to: .done, in: "one")
            // The reading has the tickets, but waits for the labels.
            server.answers { $0.path.hasSuffix("/labels") ? .held : .project }
            let asked = { server.requests.count { $0.path.hasSuffix("/issues") && $0.query["state"] == "opened" } }
            let before = asked()
            tickets.read("one")
            try await eventually("the older tickets are read") { asked() > before }

            tickets.sendChange(in: "one")
            await sent(tickets)
            #expect(try entry(tickets).reading == .running && row(tickets, 1842).group == .done)
            server.release()
            try await read(tickets)
            // Long enough for the answers of the first reading to arrive.
            try await Task.sleep(for: .milliseconds(100))
            #expect(try row(tickets, 1842).group == .done)
            #expect(asked() == before + 2, "it was started again")
        }
    }

    // MARK: The settings

    @Test func theSwitchTurnedOffStopsWhatHasNotLeft() async throws {
        try await withProject(writes: false) { server, tickets in
            try await opened(tickets, 1842)
            tickets.move(1842, to: .done, in: "one")
            tickets.type("Gardé", on: 1842, in: "one")
            // Both wait for what they read first.
            server.answers { request in
                request.method == "GET" && request.query["state"] == nil
                    && (request.path == ticket || request.path == ticket + "/notes") ? .held : .project
            }
            let mark = server.requests.count
            tickets.sendChange(in: "one")
            tickets.sendComment(of: 1842, in: "one")
            try await eventually("both are asked") { server.requests.count == mark + 2 }

            try await tickets.save(settings(server, allowed: false), token: nil, for: "one")
            #expect(tickets.writings.isEmpty)
            server.release()
            try await read(tickets)
            try await Task.sleep(for: .milliseconds(100))
            #expect(server.writes.isEmpty)
            #expect(try entry(tickets).change == nil)
            #expect(try entry(tickets).commentDrafts[1842]?.text == "Gardé")
        }
    }

    @Test func theSwitchTurnedOffWhileAWriteWaitsForItsAnswer() async throws {
        try await withProject { server, tickets in
            try await opened(tickets, 1842)
            tickets.type("Parti", on: 1842, in: "one")
            server.answers { $0.method == "POST" ? .held : .project }
            tickets.sendComment(of: 1842, in: "one")
            try await eventually("it left") { !server.writes.isEmpty }
            try await tickets.save(settings(server, allowed: false), token: nil, for: "one")
            let draft = try #require(try entry(tickets).commentDrafts[1842])
            #expect(draft.text == "Parti" && draft.step == .failed(.unreachable))
            server.release()
            #expect(writes(server) == ["POST"], "never sent again by itself")
        }
    }

    @Test func aProjectThatGoesStopsWhatIsSent() async throws {
        try await withProject(writes: false) { server, tickets in
            tickets.move(1842, to: .done, in: "one")
            server.answers { $0.path == ticket ? .held : .project }
            tickets.sendChange(in: "one")
            try await eventually("asked") { server.requests.contains { $0.path == ticket } }
            try await tickets.remove("one")
            server.release()
            try await Task.sleep(for: .milliseconds(100))
            #expect(tickets.entries.isEmpty && tickets.writings.isEmpty && server.writes.isEmpty)
        }
    }

    @Test func anotherProjectKeepsNothingThatWasTyped() async throws {
        try await withProject(writes: false) { server, tickets in
            tickets.move(1842, to: .done, in: "one")
            tickets.type("Gardé", on: 1842, in: "one")
            // The same project, saved again: the change and the text stay.
            try await tickets.save(settings(server, allowed: true), token: nil, for: "one")
            #expect(try entry(tickets).change != nil && entry(tickets).commentDrafts[1842]?.text == "Gardé")
            try await read(tickets)
            let other = ProjectSettings(
                project: try GitLabProject(host: server.host, path: "atelier/mobile"), allowsWriting: true)
            try await tickets.save(other, token: nil, for: "one")
            #expect(try entry(tickets).change == nil && entry(tickets).commentDrafts.isEmpty)
        }
    }

    // MARK: What the window says

    @Test func theBarSaysTheChangeInWords() async throws {
        try await withProject(writes: false) { _, tickets in
            let words = ChangeWords(rules: FakeGitLab.rules)
            let shown = { () throws -> [String] in
                let draft = try #require(try entry(tickets).change?.draft)
                return words.lines(draft.differences, from: draft.base, to: draft.wanted)
            }
            tickets.move(1842, to: .inReview, in: "one")
            try #expect(shown() == ["Statut : En cours → En revue"], "not its labels a second time")
            tickets.edit(1842, in: "one") { $0.assignees = [] }
            tickets.edit(1842, in: "one") { $0.labels = $0.labels.filter { $0 != "API" } + ["urgent"] }
            #expect(
                try shown() == [
                    "Statut : En cours → En revue", "+ urgent", "− API", "Assigné à : Alex Laurent → Personne",
                ])
            tickets.cancelChange(in: "one")

            tickets.move(1842, to: .done, in: "one")
            try #expect(shown() == ["Statut : En cours → Terminé"])
            tickets.cancelChange(in: "one")

            tickets.toggleBox(line: 7, of: 1842, in: "one")
            try #expect(shown() == ["☑ Afficher le montant encore disponible"])
            tickets.edit(1842, in: "one") { $0.description = "Autre chose." }
            try #expect(shown() == ["Description modifiée"])
        }
    }

    @Test func aLostAnswerNeverSaysThatNothingChanged() {
        let lost: [GitLabProblem] = [.noNetwork, .unreachable, .notUnderstood, .serverFailed(status: 503)]
        for problem in lost {
            #expect(problem.writeMessage.contains("l’a peut-être reçu"))
            #expect(!problem.writeMessage.contains("Rien n’a été changé"))
            let notDeleted = CommentTexts.notDeleted(because: problem.writeMessage)
            #expect(notDeleted.hasPrefix("Suppression non confirmée."), "\(notDeleted)")
        }
        let refused: [GitLabProblem] = [
            .noToken, .tokenRefused, .notAllowed, .projectNotFound, .moved, .notTrusted, .tooManyRequests(until: nil),
            .serverFailed(status: 422), .keychain(-128),
        ]
        for problem in refused {
            #expect(problem.writeMessage.hasSuffix("Rien n’a été changé."), "\(problem.writeMessage)")
        }
        #expect(GitLabProblem.notAllowed.writeMessage.contains("« api »"))
    }

    @Test func aLostAnswerNeverSaysInEnglishThatNothingChanged() {
        AppLanguage.$current.withValue(.english) {
            for problem in [GitLabProblem.noNetwork, .unreachable, .notUnderstood, .serverFailed(status: 503)] {
                let said = [
                    problem.writeMessage, problem.creationMessage, CommentTexts.notSent(because: problem.writeMessage),
                    CommentTexts.notDeleted(because: problem.writeMessage),
                ]
                for words in said {
                    #expect(words.contains("may have received it"))
                    #expect(!words.contains("Nothing was changed") && !words.contains("Not deleted"), "\(words)")
                }
            }
            #expect(GitLabProblem.notAllowed.writeMessage.hasSuffix("Nothing was changed."))
        }
    }

    /// The change of a ticket, a comment and a new ticket.
    private func everythingSent(in language: AppLanguage) async throws -> [String] {
        try await AppLanguage.$current.withValue(language) {
            var all: [String] = []
            try await withProject { server, tickets in
                try await opened(tickets, 1842)
                tickets.move(1842, to: .inReview, in: "one")
                tickets.edit(1842, in: "one") { $0.assignees = [] }
                tickets.toggleBox(line: 7, of: 1842, in: "one")
                tickets.sendChange(in: "one")
                await sent(tickets)
                tickets.type("Vu avec le support.", on: 1842, in: "one")
                tickets.sendComment(of: 1842, in: "one")
                await sent(tickets)
                var draft = NewTicketDraft(status: .inReview, goal: "epic 61")
                (draft.title, draft.labels) = ("Exporter les reçus", ["urgent"])
                _ = try await tickets.create(try #require(try draft.ticket(in: entry(tickets))), in: "one")
                all = server.writes.map { "\($0.method) \($0.path) \(String(decoding: $0.body, as: UTF8.self))" }
            }
            return all
        }
    }

    @Test func whatIsSentIsTheSameInBothLanguages() async throws {
        let french = try await everythingSent(in: .french)
        #expect(french.count == 3)
        #expect(try await everythingSent(in: .english) == french)
    }

    // MARK: The board

    @Test func aCardLeftOnAColumnPreparesAStatus() async throws {
        try await withProject(writes: false) { server, tickets in
            let editing = try #require(TicketEditing(tickets, space: "one"))
            let ticket = try row(tickets, 1842).issue.webUrl
            let foreign = try #require(URL(string: "https://gitlab.example/atelier/mobile/-/issues/1842"))
            #expect(!editing.drop([foreign], on: .inReview))
            #expect(!editing.drop([ticket], on: .contradictory))
            #expect(!editing.drop([], on: .done))
            #expect(try entry(tickets).change == nil)

            #expect(editing.drop([ticket], on: .inReview))
            #expect(try entry(tickets).change?.draft.wanted.labels.contains("statut::en revue") == true)
            #expect(editing.status(of: try row(tickets, 1842).issue) == .inReview)
            // Left on its own column again.
            #expect(editing.drop([ticket], on: .inProgress))
            #expect(try entry(tickets).change == nil && server.writes.isEmpty)
        }
    }

    @Test func thereIsNothingToChangeWithTheSwitchOff() async throws {
        try await withProject(writes: false, allowed: false) { _, tickets in
            #expect(TicketEditing(tickets, space: "one") == nil)
            #expect(TicketEditing(tickets, space: "two") == nil)
        }
    }

    @Test func whatIsTypedForANewTicketBecomesTheOneThatIsSent() async throws {
        try await withProject(writes: false) { _, tickets in
            var draft = NewTicketDraft(status: .inReview, goal: "epic 61")
            #expect(try draft.ticket(in: entry(tickets)) == nil, "no title")
            draft.title = "  Exporter les reçus \n"
            (draft.description, draft.assignee, draft.labels) = ("Au format CSV.", 12, ["urgent", "API"])
            let ticket = try #require(try draft.ticket(in: entry(tickets)))
            #expect(ticket.title == "Exporter les reçus" && ticket.description == "Au format CSV.")
            #expect(ticket.labels == ["statut::en revue", "API", "urgent"])
            #expect(ticket.assignee?.name == "Jules Dorval")
            #expect(ticket.goal?.title == "Paiements")
        }
    }

    @Test func aNewTicketCanOnlyHaveAStatusThatALabelMeans() async throws {
        try await withProject(writes: false) { server, tickets in
            var editing = try #require(TicketEditing(tickets, space: "one"))
            #expect(editing.newStatuses == [.backlog, .inProgress, .inReview])
            #expect(editing.newStatus(in: .done) == nil && editing.newStatus(in: .contradictory) == nil)
            #expect(editing.newStatus(in: .inReview) == .inReview)

            try await tickets.save(
                ProjectSettings(project: try server.project, allowsWriting: true), token: nil, for: "one")
            try await read(tickets)
            editing = try #require(TicketEditing(tickets, space: "one"))
            #expect(editing.newStatuses == [.backlog])
            #expect(editing.newStatus(in: .inProgress) == nil && editing.newStatus(in: .backlog) == .backlog)
        }
    }

    // MARK: Comments

    @Test func aCommentIsSentAndCanBeTakenBack() async throws {
        try await withProject { server, tickets in
            try await opened(tickets, 1842)
            let notes = ticket + "/notes"
            var mark = server.requests.count
            tickets.type("   ", on: 1842, in: "one")
            tickets.sendComment(of: 1842, in: "one")
            await sent(tickets)
            #expect(server.requests.count == mark, "nothing to say")

            tickets.type("Vu avec le support.", on: 1842, in: "one")
            tickets.sendComment(of: 1842, in: "one")
            tickets.sendComment(of: 1842, in: "one")
            await sent(tickets)
            try await eventually("read again") { server.requests.count == mark + 3 }
            #expect(
                requests(server, since: mark) == [
                    "GET \(notes)", #"POST \#(notes) {"body":"Vu avec le support."}"#, "GET \(notes)",
                ])
            var draft = try #require(try entry(tickets).commentDrafts[1842])
            guard case .sent(let posted) = draft.step else {
                Issue.record("\(draft)")
                return
            }
            #expect(draft.text.isEmpty && comments(tickets, 1842).last == "Vu avec le support.")

            mark = server.requests.count
            tickets.undoComment(of: 1842, in: "one")
            await sent(tickets)
            #expect(requests(server, since: mark).first == "DELETE \(notes)/\(posted.comment.id)")
            draft = try #require(try entry(tickets).commentDrafts[1842])
            #expect(draft == CommentDraft(text: "Vu avec le support."))
            try await eventually("gone") { !comments(tickets, 1842).contains("Vu avec le support.") }
        }
    }

    @Test func aCommentThatIsAlreadyGoneCountsAsTakenBack() async throws {
        try await withProject { server, tickets in
            try await opened(tickets, 1842)
            tickets.type("Oui.", on: 1842, in: "one")
            tickets.sendComment(of: 1842, in: "one")
            await sent(tickets)
            server.answers { $0.method == "DELETE" ? .status(404) : .project }
            tickets.undoComment(of: 1842, in: "one")
            await sent(tickets)
            #expect(try entry(tickets).commentDrafts[1842] == CommentDraft(text: "Oui."))
        }
    }

    @Test func aCommentThatCannotBeTakenBackCanBeTriedAgain() async throws {
        try await withProject { server, tickets in
            try await opened(tickets, 1842)
            tickets.type("Oui.", on: 1842, in: "one")
            tickets.sendComment(of: 1842, in: "one")
            await sent(tickets)
            server.answers { $0.method == "DELETE" ? .status(403) : .project }
            tickets.undoComment(of: 1842, in: "one")
            await sent(tickets)
            guard case .sent(let posted) = try entry(tickets).commentDrafts[1842]?.step else {
                Issue.record("\(String(describing: try entry(tickets).commentDrafts[1842]))")
                return
            }
            #expect(posted.removal == .failed(.notAllowed))
            server.answers { _ in .project }
            tickets.undoComment(of: 1842, in: "one")
            await sent(tickets)
            #expect(writes(server) == ["POST", "DELETE", "DELETE"])
            #expect(try entry(tickets).commentDrafts[1842]?.text == "Oui.")
        }
    }

    @Test func commentsOfOthersAreShownBeforeOneIsSent() async throws {
        try await withProject { server, tickets in
            try await opened(tickets, 1842)
            tickets.type("Je prends.", on: 1842, in: "one")
            try server.comment("Je m’en occupe déjà.", on: 1842)
            tickets.sendComment(of: 1842, in: "one")
            await sent(tickets)
            #expect(server.writes.isEmpty && comments(tickets, 1842).last == "Je m’en occupe déjà.")
            let draft = try #require(try entry(tickets).commentDrafts[1842])
            guard case .changed(let theirs) = draft.step else {
                Issue.record("\(draft)")
                return
            }
            #expect(theirs.map(\.body) == ["Je m’en occupe déjà."] && draft.text == "Je prends.")
            tickets.sendComment(of: 1842, in: "one")
            await sent(tickets)
            #expect(writes(server) == ["POST"])
        }
    }

    @Test(arguments: [
        (403, GitLabProblem.notAllowed), (422, .serverFailed(status: 422)), (0, .noNetwork),
    ])
    func theTextStaysAfterAFailure(status: Int, problem: GitLabProblem) async throws {
        try await withProject { server, tickets in
            try await opened(tickets, 1842)
            tickets.type("À garder.", on: 1842, in: "one")
            server.answers { request in
                guard request.method == "POST" else { return .project }
                return status == 0 ? .failure(.notConnectedToInternet) : .status(status)
            }
            tickets.sendComment(of: 1842, in: "one")
            await sent(tickets)
            let draft = try #require(try entry(tickets).commentDrafts[1842])
            #expect(draft.text == "À garder." && draft.step == .failed(problem))
        }
    }

    // MARK: A new ticket

    @Test func aNewTicketIsSentThenItsPageOpens() async throws {
        try await withProject { server, tickets in
            let goal = try #require(try entry(tickets).list?.goal("epic 61")?.goal)
            tickets.open(goal: "epic 61", in: "one")
            let mark = server.requests.count
            let iid = try await tickets.create(
                NewTicket(title: "Exporter les reçus", labels: ["statut::en cours"], goal: goal), in: "one")
            #expect(
                requests(server, since: mark).first
                    == #"POST /api/v4/projects/atelier%2Fweb/issues "#
                    + #"{"epic_id":61,"labels":"statut::en cours","title":"Exporter les reçus"}"#)
            #expect(try row(tickets, iid).group == .inProgress)
            #expect(
                try entry(tickets).path == [.ticket(iid)] && entry(tickets).goal == "epic 61", "back goes to the epic")
        }
    }

    @Test func aNewTicketThatFailsChangesNothing() async throws {
        try await withProject { server, tickets in
            let count = try entry(tickets).list?.rows.count
            server.answers { $0.method == "POST" ? .status(403) : .project }
            await #expect(throws: GitLabProblem.notAllowed) {
                try await tickets.create(NewTicket(title: "Refusé"), in: "one")
            }
            #expect(try entry(tickets).list?.rows.count == count && entry(tickets).path.isEmpty)
            // Its answer lost: the list is read again, so that the user can look before trying once more.
            server.answers { $0.method == "POST" ? .failure(.networkConnectionLost) : .project }
            let asked = server.requests.count { $0.path.hasSuffix("/labels") }
            await #expect(throws: GitLabProblem.noNetwork) {
                try await tickets.create(NewTicket(title: "Perdu"), in: "one")
            }
            try await eventually("read again") { server.requests.count { $0.path.hasSuffix("/labels") } > asked }
            #expect(writes(server) == ["POST", "POST"])
        }
    }
}
