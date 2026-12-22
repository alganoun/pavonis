import Foundation

/// A large piece of work that tickets belong to: an epic, or a milestone.
public struct Goal: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable {
        case epic, milestone

        /// From the id of a goal.
        public init?(ofGoal id: String) { self.init(rawValue: String(id.prefix { $0 != " " })) }
    }

    public let kind: Kind
    /// The one of GitLab, which an epic and a milestone can share.
    public let number: Int
    public let title: String
    public let description: String?
    /// `YYYY-MM-DD`.
    public let dueDate: String?
    /// Who created it. GitLab does not say it of a milestone.
    public let author: Person?

    public var id: String { Self.id(kind, number) }

    static func id(_ kind: Kind, _ number: Int) -> String { "\(kind.rawValue) \(number)" }

    init(_ epic: Epic) {
        (kind, number, title, description) = (.epic, epic.id, epic.title, epic.description)
        (dueDate, author) = (epic.dueDate, epic.author)
    }

    init(_ milestone: Milestone) {
        (kind, number, title, description) = (.milestone, milestone.id, milestone.title, milestone.description)
        (dueDate, author) = (milestone.dueDate, nil)
    }
}

extension Issue {
    /// The ids of its epic and of its milestone, with their titles.
    var goals: [(id: String, title: String)] {
        [
            epic.map { (Goal.id(.epic, $0.id), $0.title) },
            milestone.map { (Goal.id(.milestone, $0.id), $0.title) },
        ].compactMap(\.self)
    }
}

extension Tickets {
    /// The open epics that have a ticket here or, without any, the open milestones: epics need a paid plan. All are of
    /// the same kind, the first one due first.
    var goals: [Goal] {
        let held = Set(issues.compactMap(\.epic?.id))
        var goals = (epics ?? []).filter { $0.state != "closed" && held.contains($0.id) }.map(Goal.init)
        if goals.isEmpty {
            let open = issues.compactMap(\.milestone).filter { $0.state != "closed" }
            goals = Dictionary(open.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }).values.map(Goal.init)
        }
        return goals.sorted { one, other in
            // A date sorts as its text, and any digit comes before "none".
            let (day, otherDay) = (one.dueDate ?? "none", other.dueDate ?? "none")
            guard day == otherDay else { return day < otherDay }
            let order = one.title.localizedStandardCompare(other.title)
            return order == .orderedSame ? one.number < other.number : order == .orderedAscending
        }
    }
}

/// How far a goal is, by the status of its tickets.
public struct GoalProgress: Identifiable, Equatable, Sendable {
    public let goal: Goal
    /// As in the list, without the empty ones.
    public let groups: [TicketList.Group]

    public var id: String { goal.id }
    public var total: Int { groups.reduce(0) { $0 + $1.rows.count } }
    public var done: Int { groups.first { $0.id == .done }?.rows.count ?? 0 }

    /// Started as soon as one ticket is, and done when all are.
    public var status: TicketStatus {
        switch groups.map(\.id) {
        case [.backlog]: .backlog
        case [.done]: .done
        default: .inProgress
        }
    }
}
