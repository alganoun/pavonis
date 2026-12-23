import Foundation
import GitLab

/// A merge that the user prepares, of one merge request. Nothing of it is in GitLab before `merge`.
struct PendingMerge: Equatable, Sendable {
    enum Step: Equatable, Sendable {
        case editing
        /// The user is asked once more. Only from here is anything sent.
        case confirming
        case sending
        /// The merge request is no longer what the user had seen, which this is: they must ask again.
        case changed(since: MergeSight)
        case failed(GitLabProblem)
    }

    enum State: Equatable, Sendable {
        case reading
        case unread(GitLabProblem)
        case drafted(MergeDraft, Step)
    }

    let iid: Int
    var state = State.reading

    var draft: MergeDraft? { if case .drafted(let draft, _) = state { draft } else { nil } }
    var step: Step? { if case .drafted(_, let step) = state { step } else { nil } }
}

/// What merges. A method that prepares sends nothing, and each one does nothing while the switch of the project is off.
extension SpaceTickets {
    /// Reads what there is to know before merging an open merge request of the list. There is one at most for each space.
    func prepareMerge(_ iid: Int, in space: String) {
        guard let entry = entries[space], entry.settings.allowsWriting, entry.merge?.step != .sending,
            entry.list?.request(iid)?.state == "opened"
        else { return }
        entries[space]?.merge = PendingMerge(iid: iid)
        let project = entry.settings.project
        mergeReadings[space]?.cancel()
        mergeReadings[space] = Task {
            let result: Result<MergeDraft, GitLabProblem>
            do {
                let reader = try await reader(of: project)
                async let sight = reader.sight(of: iid)
                async let rules = reader.mergeRules()
                result = .success(try await MergeDraft(sight, rules: rules))
            } catch {
                result = .failure(error as? GitLabProblem ?? .unreachable)
            }
            // Cancelled, or about another project: the answer says nothing of what is prepared now.
            guard !Task.isCancelled, entries[space]?.settings.project == project, entries[space]?.merge?.iid == iid
            else { return }
            switch result {
            case .success(let draft): entries[space]?.merge?.state = .drafted(draft, .editing)
            case .failure(let problem): entries[space]?.merge?.state = .unread(problem)
            }
        }
        // The page says what it is now, too.
        readRequest(iid, in: space)
    }

    /// Changes the messages and the choices, not once the user is asked to confirm them.
    func editMerge(in space: String, _ edit: (inout MergeDraft) -> Void) {
        guard let (draft, step) = preparedMerge(in: space), step != .confirming else { return }
        var edited = draft
        edit(&edited)
        entries[space]?.merge?.state = .drafted(edited, step)
    }

    /// Asks the user to confirm. Sends nothing.
    func askMerge(in space: String) {
        guard let (draft, step) = preparedMerge(in: space), step != .confirming, draft.base.isMergeable else { return }
        entries[space]?.merge?.state = .drafted(draft, .confirming)
    }

    func backToMerge(in space: String) {
        guard let (draft, step) = preparedMerge(in: space), step == .confirming else { return }
        entries[space]?.merge?.state = .drafted(draft, .editing)
    }

    /// Merges what the user just confirmed.
    func merge(in space: String) {
        guard let iid = entries[space]?.merge?.iid, let (draft, step) = preparedMerge(in: space), step == .confirming
        else { return }
        entries[space]?.merge?.state = .drafted(draft, .sending)
        send(Writing(space: space, what: .merge)) { writer in
            try await writer.merge(draft)
        } then: { [self] outcome in
            switch outcome {
            case .changed(let current):
                entries[space]?.merge?.state = .drafted(draft.rebased(on: current), .changed(since: draft.base))
                readRequest(iid, in: space)
            case .sent(let merged):
                entries[space]?.merge = nil
                entries[space]?.take(merged)
                // A reading of the page that runs may have asked before the write.
                readRequest(iid, in: space)
                // GitLab may have closed tickets.
                readAgain(space)
            }
        } failed: { [self] problem in
            entries[space]?.merge?.state = .drafted(draft, .failed(problem))
            // Its answer was lost: the merge request says whether it is merged.
            if problem.mayHaveBeenReceived { readRequest(iid, in: space) }
        }
    }

    /// Takes the prepared merge away. One that is being sent stays until its answer.
    func cancelMerge(in space: String) {
        guard entries[space]?.merge?.step != .sending else { return }
        mergeReadings.removeValue(forKey: space)?.cancel()
        entries[space]?.merge = nil
    }

    /// What a reading of the page brings is what the user can see: the prepared merge follows it, so that nobody confirms
    /// something else than what there is.
    func followMerge(_ sight: MergeSight, in space: String) {
        guard let merge = entries[space]?.merge, merge.iid == sight.request.iid,
            case .drafted(let draft, let step) = merge.state, step != .sending
        else { return }
        let differences = MergeDifference.between(draft.base, sight)
        guard !differences.isEmpty else {
            entries[space]?.merge?.state = .drafted(draft.seeing(sight), step)
            return
        }
        let isSmall = differences.allSatisfy { [.readiness, .pipeline, .canMerge].contains($0) }
        let next: PendingMerge.Step =
            switch step {
            case .editing where isSmall: .editing
            // What the user had seen is still what they are told the changes from.
            case .changed: step
            default: .changed(since: draft.base)
            }
        entries[space]?.merge?.state = .drafted(draft.rebased(on: sight), next)
    }

    /// The prepared merge that can still be touched: not one that is being sent, and none while the switch is off.
    private func preparedMerge(in space: String) -> (MergeDraft, PendingMerge.Step)? {
        guard let entry = entries[space], entry.settings.allowsWriting,
            case .drafted(let draft, let step) = entry.merge?.state, step != .sending
        else { return nil }
        return (draft, step)
    }
}
