import CloudAgents
import Foundation
import GitLab

/// How far something that the user sends is.
enum Sending<Newer: Equatable & Sendable, Receipt: Equatable & Sendable>: Equatable, Sendable {
    case ready, running
    /// GitLab has something that the user has not seen: nothing was sent, and the user is asked again.
    case changed(Newer)
    case failed(GitLabProblem)
    case sent(Receipt)
}

/// A change of a ticket that the user prepared. Nothing of it is in GitLab before `sendChange`.
struct PendingChange: Equatable, Sendable {
    struct Meanwhile: Equatable, Sendable {
        /// The ticket as the user had seen it. What GitLab has now is the base of the draft.
        var seen: Issue
        /// The ticked boxes are not sent: the description changed, and they would replace it.
        var dropsText: Bool
    }

    struct Receipt: Equatable, Sendable {
        /// What « Rétablir » sends.
        var undo: TicketDraft
        /// What GitLab did not take.
        var missing: [TicketDifference]
    }

    var draft: TicketDraft
    var step: Sending<Meanwhile, Receipt> = .ready
}

/// A comment that was just sent, which can be taken back.
struct PostedComment: Equatable, Sendable {
    enum Removal: Equatable, Sendable {
        case no, running
        case failed(GitLabProblem)
    }

    let comment: Comment
    var removal = Removal.no
}

/// What the user typed under a ticket. The newer comments are those that came before theirs could be sent.
struct CommentDraft: Equatable, Sendable {
    var text = ""
    var step: Sending<[Comment], PostedComment> = .ready

    /// While the text, or the comment just sent, must not be touched.
    var isBusy: Bool {
        if case .sent(let posted) = step { return posted.removal == .running }
        return step == .running
    }
}

extension GitLabProblem {
    /// Whether GitLab may have taken what was sent: its answer was lost. Else it refused it, or nothing left.
    var mayHaveBeenReceived: Bool {
        switch self {
        case .noNetwork, .unreachable, .notUnderstood: true
        case .serverFailed(let status): status >= 500
        case .noToken, .tokenRefused, .notAllowed, .projectNotFound, .moved, .notTrusted, .tooManyRequests, .keychain:
            false
        }
    }
}

extension TicketDraft {
    var changesText: Bool { differences.contains { if case .description = $0 { true } else { false } } }
}

extension SpaceTickets.Entry {
    /// The change of this ticket that is not sent.
    func draft(of iid: Int) -> TicketDraft? {
        guard let change, change.draft.base.iid == iid else { return nil }
        if case .sent = change.step { return nil }
        return change.draft
    }

    /// The ticket with what the user chose for it.
    func wanted(_ issue: Issue) -> Issue { draft(of: issue.iid)?.wanted ?? issue }

    /// The text whose boxes show: once one is ticked, it is the one with the ticks.
    func description(of issue: Issue) -> String? {
        guard let draft = draft(of: issue.iid), draft.changesText else { return issue.description }
        return draft.wanted.description
    }
}

/// What changes GitLab. A method that prepares sends nothing. Those that send are only called by a button, and each
/// one does nothing while the switch of the project is off.
extension SpaceTickets {
    struct Writing: Hashable {
        enum What: Hashable {
            case change
            case comment(Int)
            case merge
        }

        let space: String
        let what: What
    }

    // MARK: A change of a ticket

    /// Prepares a change of a ticket. There is one at most for each space: one of another ticket takes its place.
    func edit(_ iid: Int, in space: String, _ edit: (inout Issue) -> Void) {
        prepare(iid, in: space) { edit(&$0.wanted) }
    }

    /// Prepares the move of a ticket. False when no label of the project means this status.
    @discardableResult
    func move(_ iid: Int, to status: TicketStatus, in space: String) -> Bool {
        guard let entry = entries[space], let issue = entry.list?.row(iid)?.issue,
            let moved = entry.settings.labels.moving(
                entry.wanted(issue), to: status, among: entry.tickets?.labels ?? [])
        else { return false }
        edit(iid, in: space) { ($0.state, $0.labels) = (moved.state, moved.labels) }
        return true
    }

    /// Prepares the tick, or the removal of the tick, of a box of the description that shows.
    func toggleBox(line: Int, of iid: Int, in space: String) {
        guard let entry = entries[space], let issue = entry.list?.row(iid)?.issue,
            let shown = entry.description(of: issue), let toggled = Markdown.toggling(boxAt: line, in: shown)
        else { return }
        prepare(iid, in: space) { draft in
            // The box is ticked on the text in sight, which a reading may have brought since the change was prepared.
            if !draft.changesText { draft.base.description = shown }
            draft.wanted.description = toggled
        }
    }

    private func prepare(_ iid: Int, in space: String, _ edit: (inout TicketDraft) -> Void) {
        guard let entry = entries[space], entry.settings.allowsWriting, entry.change?.step != .running else { return }
        let known = entry.draft(of: iid)
        guard var draft = known ?? entry.list?.row(iid).map({ TicketDraft(base: $0.issue, wanted: $0.issue) })
        else { return }
        edit(&draft)
        var change = PendingChange(draft: draft)
        // The warning stays in sight while the user goes on.
        if known != nil, case .changed(let meanwhile) = entry.change?.step { change.step = .changed(meanwhile) }
        if !draft.isEmpty {
            entries[space]?.change = change
        } else if known != nil {
            entries[space]?.change = nil
        }
    }

    /// Sends the prepared change, or sends it again after a failure or a warning.
    func sendChange(in space: String) {
        guard let entry = entries[space], entry.settings.allowsWriting, var change = entry.change,
            !change.draft.isEmpty
        else { return }
        switch change.step {
        case .running, .sent: return
        case .ready, .changed, .failed: break
        }
        change.step = .running
        entries[space]?.change = change
        let draft = change.draft
        send(Writing(space: space, what: .change)) { writer in
            try await writer.send(draft)
        } then: { [self] outcome in
            switch outcome {
            case .changed(let current):
                let rebased = draft.rebased(on: current)
                let dropsText =
                    draft.changesText && !rebased.changesText && current.description != draft.wanted.description
                entries[space]?.change = PendingChange(
                    draft: rebased, step: .changed(.init(seen: draft.base, dropsText: dropsText)))
                await take(current, in: space)
            case .sent(let answer):
                entries[space]?.change = PendingChange(
                    draft: draft,
                    step: .sent(.init(undo: draft.undo(after: answer), missing: draft.missing(in: answer))))
                await take(answer, in: space)
            }
        } failed: { [self] problem in
            entries[space]?.change?.step = .failed(problem)
        }
    }

    /// Takes the prepared change away, or what says that one was sent.
    func cancelChange(in space: String) {
        if entries[space]?.change?.step != .running { entries[space]?.change = nil }
    }

    /// Sends back what was there before the change that was just sent.
    func undoChange(in space: String) {
        guard let entry = entries[space], entry.settings.allowsWriting, case .sent(let receipt) = entry.change?.step,
            !receipt.undo.isEmpty
        else { return }
        entries[space]?.change = PendingChange(draft: receipt.undo)
        sendChange(in: space)
    }

    // MARK: Comments

    /// Keeps what is typed under a ticket.
    func type(_ text: String, on iid: Int, in space: String) {
        guard let entry = entries[space], entry.settings.allowsWriting else { return }
        var draft = entry.commentDrafts[iid] ?? CommentDraft()
        guard !draft.isBusy, draft.text != text else { return }
        draft.text = text
        // Another comment is being written: the last one is no longer offered back.
        if case .sent = draft.step { draft.step = .ready }
        entries[space]?.commentDrafts[iid] = draft
    }

    /// Sends what is typed, once the comments are read: the others are then told from those that the user has seen.
    func sendComment(of iid: Int, in space: String) {
        guard let entry = entries[space], entry.settings.allowsWriting, let draft = entry.commentDrafts[iid],
            !draft.isBusy, !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            let knowing = entry.discussions[iid]?.comments, let issue = entry.list?.row(iid)?.issue
        else { return }
        entries[space]?.commentDrafts[iid]?.step = .running
        let text = draft.text
        send(Writing(space: space, what: .comment(iid))) { writer in
            try await writer.comment(text, on: issue, knowing: knowing)
        } then: { [self] outcome in
            switch outcome {
            case .changed(let theirs):
                entries[space]?.discussions[iid]?.comments?.items += theirs
                entries[space]?.commentDrafts[iid]?.step = .changed(theirs)
            case .sent(let comment):
                entries[space]?.discussions[iid]?.comments?.items.append(comment)
                entries[space]?.commentDrafts[iid] = CommentDraft(step: .sent(PostedComment(comment: comment)))
            }
            // A reading that runs may have asked before the write.
            readComments(of: iid, in: space)
        } failed: { [self] problem in
            entries[space]?.commentDrafts[iid]?.step = .failed(problem)
        }
    }

    /// Deletes the comment that was just sent, and puts its text back in the field.
    func undoComment(of iid: Int, in space: String) {
        guard let entry = entries[space], entry.settings.allowsWriting,
            case .sent(var posted) =
                entry.commentDrafts[iid]?.step, posted.removal != .running, let issue = entry.list?.row(iid)?.issue
        else { return }
        posted.removal = .running
        entries[space]?.commentDrafts[iid]?.step = .sent(posted)
        let comment = posted.comment
        send(Writing(space: space, what: .comment(iid))) { writer in
            // Not there: it is gone already, as when the answer to a first try was lost.
            do { try await writer.delete(comment, of: issue) } catch GitLabProblem.projectNotFound {}
        } then: { [self] _ in
            entries[space]?.discussions[iid]?.comments?.items.removeAll { $0.id == comment.id }
            entries[space]?.commentDrafts[iid] = CommentDraft(text: comment.body)
            readComments(of: iid, in: space)
        } failed: { [self] problem in
            posted.removal = .failed(problem)
            entries[space]?.commentDrafts[iid]?.step = .sent(posted)
        }
    }

    // MARK: A new ticket

    /// Creates a ticket, then opens its page. Gives its number.
    @discardableResult
    func create(_ ticket: NewTicket, in space: String) async throws -> Int {
        guard let entry = entries[space], entry.settings.allowsWriting, creations[space] == nil else {
            throw CancellationError()
        }
        let project = entry.settings.project
        let creation = Task {
            let issue = try await writer(for: space, in: project).create(ticket)
            try Task.checkCancellation()
            await take(issue, in: space)
            open(issue.iid, in: space)
            return issue.iid
        }
        creations[space] = creation
        defer { if creations[space] == creation { creations[space] = nil } }
        do { return try await creation.value } catch let problem as GitLabProblem {
            // Its answer was lost: the list says whether it is there.
            if problem.mayHaveBeenReceived, !creation.isCancelled { readAgain(space) }
            throw problem
        }
    }

    // MARK: Sending

    /// Stops what is being sent for a space, and gives it to be waited for. An answer that had not come is lost.
    func stopWritings(_ space: String) -> [Task<Void, Never>] {
        var stopped: [Task<Void, Never>] = []
        for (writing, sending) in writings where writing.space == space {
            sending.cancel()
            stopped.append(sending)
            writings[writing] = nil
        }
        if let creation = creations.removeValue(forKey: space) {
            creation.cancel()
            stopped.append(Task { _ = await creation.result })
        }
        if entries[space]?.change?.step == .running { entries[space]?.change?.step = .failed(.unreachable) }
        mergeReadings.removeValue(forKey: space)?.cancel()
        if let draft = entries[space]?.merge?.draft, entries[space]?.merge?.step == .sending {
            entries[space]?.merge?.state = .drafted(draft, .failed(.unreachable))
        }
        for (iid, draft) in entries[space]?.commentDrafts ?? [:] where draft.isBusy {
            if case .sent(var posted) = draft.step {
                posted.removal = .failed(.unreachable)
                entries[space]?.commentDrafts[iid]?.step = .sent(posted)
            } else {
                entries[space]?.commentDrafts[iid]?.step = .failed(.unreachable)
            }
        }
        return stopped
    }

    /// The settings of a space where the switch of this project is on.
    func settings(allowingToWrite project: GitLabProject) -> ProjectSettings? {
        entries.values.lazy.map(\.settings).first { $0.project == project && $0.allowsWriting }
    }

    /// For a cloud agent, which belongs to a project and not to a space. Nil while the switch is off, also when it was
    /// turned off while the Keychain waited.
    func writer(to project: GitLabProject) async throws -> GitLabWriter? {
        let tokens = tokens
        guard let token = try await Self.away({ try tokens.token(for: project.host) }) else {
            throw GitLabProblem.noToken
        }
        return settings(allowingToWrite: project).flatMap { GitLabWriter($0, token: token, session: session) }
    }

    /// Remembers that the user confirmed that cloud agents start in the project of a space.
    func confirmCloudAgents(of service: CloudService, in space: String) {
        guard entries[space]?.settings.starts(service) == false else { return }
        entries[space]?.settings[keyPath: ProjectSettings.confirmation(of: service)] = true
        // A failure only costs the question once more.
        try? files?.save(entries[space]?.settings, of: space)
    }

    /// Made at the moment of sending, from the switch as it is then. It is never kept.
    private func writer(for space: String, in project: GitLabProject) async throws -> GitLabWriter {
        let tokens = tokens
        guard let token = try await Self.away({ try tokens.token(for: project.host) }) else {
            throw GitLabProblem.noToken
        }
        // The settings may have changed while the Keychain waited.
        guard let settings = entries[space]?.settings, settings.project == project,
            let writer = GitLabWriter(settings, token: token, session: session)
        else { throw CancellationError() }
        return writer
    }

    /// Sends one thing. `then` and `failed` are not called once it is stopped: what was stopped says nothing of the
    /// space as it is now.
    func send<Answer: Sendable>(
        _ writing: Writing, _ work: @escaping @Sendable (GitLabWriter) async throws -> Answer,
        then: @escaping @MainActor (Answer) async -> Void, failed: @escaping @MainActor (GitLabProblem) -> Void
    ) {
        guard let project = entries[writing.space]?.settings.project else { return }
        writings[writing] = Task {
            do {
                let answer = try await work(writer(for: writing.space, in: project))
                try Task.checkCancellation()
                await then(answer)
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                let problem = error as? GitLabProblem ?? .unreachable
                failed(problem)
                // The list says what GitLab has.
                if problem.mayHaveBeenReceived { readAgain(writing.space) }
            }
        }
    }

    /// Puts in the list what GitLab answered, and keeps it on this Mac.
    private func take(_ issue: Issue, in space: String) async {
        guard var tickets = entries[space]?.tickets else { return }
        if let index = tickets.issues.firstIndex(where: { $0.iid == issue.iid }) {
            tickets.issues[index] = issue
        } else {
            tickets.issues.append(issue)
        }
        entries[space]?.tickets = tickets
        // A reading that runs may have asked before the write: its answer would put the older ticket back.
        if entries[space]?.reading == .running { readAgain(space) }
        let (files, kept) = (files, tickets)
        await Self.away { try? files?.save(kept, of: space) }
    }

    /// Reads the project from now on, whatever was asked before.
    func readAgain(_ space: String) {
        if entries[space]?.reading == .running {
            stop(space)
            entries[space]?.reading = .notYet
        }
        read(space)
    }
}

extension ProjectSettings {
    fileprivate static func confirmation(of service: CloudService) -> WritableKeyPath<ProjectSettings, Bool> {
        switch service {
        case .gitLab: \.startsCloudAgents
        case .cursor: \.startsCursorAgents
        }
    }

    /// Whether the user has confirmed that agents of this service start in the project.
    func starts(_ service: CloudService) -> Bool { self[keyPath: Self.confirmation(of: service)] }
}
