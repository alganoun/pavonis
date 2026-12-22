import Foundation

/// One way in which a ticket differs from another version of it.
public enum TicketDifference: Equatable, Sendable {
    case title(from: String, to: String)
    case state(isClosed: Bool)
    case labels(added: [String], removed: [String])
    case assignees(from: [Person], to: [Person])
    /// Whole lines. Both are empty when only the ends of the lines differ.
    case description(removed: [String], added: [String])
    case milestone(from: String?, to: String?)
    case epic(from: String?, to: String?)
    case dueDate(from: String?, to: String?)

    /// The order of labels and of people does not count, nor when the ticket was updated and how many notes it has: they
    /// change without the ticket changing.
    public static func between(_ one: Issue, _ other: Issue) -> [TicketDifference] {
        var found: [TicketDifference] = []
        if one.title != other.title { found.append(.title(from: one.title, to: other.title)) }
        if one.isClosed != other.isClosed { found.append(.state(isClosed: other.isClosed)) }
        let added = other.labels.filter { !one.labels.contains($0) }
        let removed = one.labels.filter { !other.labels.contains($0) }
        if !added.isEmpty || !removed.isEmpty { found.append(.labels(added: added, removed: removed)) }
        if Set(one.assignees.map(\.id)) != Set(other.assignees.map(\.id)) {
            found.append(.assignees(from: one.assignees, to: other.assignees))
        }
        if (one.description ?? "") != (other.description ?? "") {
            var (removed, added): ([String], [String]) = ([], [])
            for change in lines(other.description).difference(from: lines(one.description)) {
                switch change {
                case .remove(_, let line, _): removed.append(line)
                case .insert(_, let line, _): added.append(line)
                }
            }
            found.append(.description(removed: removed, added: added))
        }
        if one.milestone?.id != other.milestone?.id {
            found.append(.milestone(from: one.milestone?.title, to: other.milestone?.title))
        }
        if one.epic?.id != other.epic?.id { found.append(.epic(from: one.epic?.title, to: other.epic?.title)) }
        if one.dueDate != other.dueDate { found.append(.dueDate(from: one.dueDate, to: other.dueDate)) }
        return found
    }

    /// Nil and empty are the same.
    fileprivate static func lines(_ text: String?) -> [String] {
        guard let text, !text.isEmpty else { return [] }
        return text.split(omittingEmptySubsequences: false) { $0 == "\n" || $0 == "\r\n" || $0 == "\r" }.map(
            String.init)
    }
}

/// A change of a ticket that is not sent yet. It can change the state, the labels, the people and the description:
/// nothing else is ever sent.
public struct TicketDraft: Equatable, Sendable {
    /// What the user saw.
    public var base: Issue
    /// The same with the changes of the user.
    public var wanted: Issue

    public init(base: Issue, wanted: Issue) { (self.base, self.wanted) = (base, wanted) }

    /// What would be sent.
    public var differences: [TicketDifference] {
        TicketDifference.between(base, wanted).filter { difference in
            switch difference {
            case .state, .labels, .assignees, .description: true
            case .title, .milestone, .epic, .dueDate: false
            }
        }
    }

    public var isEmpty: Bool { differences.isEmpty }

    /// The same change made to a newer version. A description that changed on GitLab keeps the newer text: it is sent
    /// whole, so that the one of the user would erase what someone else wrote.
    public func rebased(on current: Issue) -> TicketDraft {
        var rebased = current
        for difference in differences {
            switch difference {
            case .state: rebased.state = wanted.state
            case .labels(let added, let removed):
                rebased.labels.removeAll(where: removed.contains)
                rebased.labels += added.filter { !current.labels.contains($0) }
            case .assignees: rebased.assignees = wanted.assignees
            case .description:
                if (current.description ?? "") == (base.description ?? "") { rebased.description = wanted.description }
            case .title, .milestone, .epic, .dueDate: break
            }
        }
        return TicketDraft(base: current, wanted: rebased)
    }

    /// The change that puts back what this one changed, in the ticket that GitLab gave back.
    public func undo(after answer: Issue) -> TicketDraft {
        var undone = answer
        for difference in differences {
            switch difference {
            case .state: undone.state = base.state
            case .labels(let added, _):
                undone.labels.removeAll(where: added.contains)
                // Also those that GitLab took off by itself, such as another one of the same scope.
                undone.labels += base.labels.filter { !undone.labels.contains($0) }
            case .assignees: undone.assignees = base.assignees
            case .description: undone.description = base.description
            case .title, .milestone, .epic, .dueDate: break
            }
        }
        return TicketDraft(base: answer, wanted: undone)
    }

    /// What was sent and is not in the answer: GitLab answers 200 and ignores what the user may not change.
    public func missing(in answer: Issue) -> [TicketDifference] {
        differences.compactMap { difference in
            switch difference {
            case .state(let isClosed): return answer.isClosed == isClosed ? nil : difference
            case .labels(let added, let removed):
                let absent = added.filter { !answer.labels.contains($0) }
                let kept = removed.filter(answer.labels.contains)
                return absent.isEmpty && kept.isEmpty ? nil : .labels(added: absent, removed: kept)
            case .assignees(_, let people):
                return Set(answer.assignees.map(\.id)) == Set(people.map(\.id)) ? nil : difference
            case .description:
                let lines = TicketDifference.lines
                return lines(answer.description) == lines(wanted.description) ? nil : difference
            case .title, .milestone, .epic, .dueDate: return nil
            }
        }
    }

    /// The body of the request that changes a ticket, with only what differs.
    struct Update: Encodable {
        var addLabels: String?
        var removeLabels: String?
        var assigneeIds: [Int]?
        var stateEvent: String?
        var description: String?
    }

    var update: Update {
        var update = Update()
        for difference in differences {
            switch difference {
            case .state(let isClosed): update.stateEvent = isClosed ? "close" : "reopen"
            case .labels(let added, let removed):
                if !added.isEmpty { update.addLabels = added.joined(separator: ",") }
                if !removed.isEmpty { update.removeLabels = removed.joined(separator: ",") }
            // Zero is how GitLab is told that nobody has the ticket.
            case .assignees(_, let people): update.assigneeIds = people.isEmpty ? [0] : people.map(\.id)
            case .description: update.description = wanted.description ?? ""
            case .title, .milestone, .epic, .dueDate: break
            }
        }
        return update
    }
}
