import Foundation

/// Which tickets of a space the user wants, by how far the work is.
public enum TicketStage: String, Codable, CaseIterable, Sendable {
    case active, backlog, all

    /// Contradictory labels still say that work has started.
    func includes(_ group: TicketGroup) -> Bool {
        switch self {
        case .active: [.inReview, .inProgress, .contradictory].contains(group)
        case .backlog: group == .backlog
        case .all: true
        }
    }
}

/// The groups of the list, in their order.
public enum TicketGroup: String, Codable, CaseIterable, Sendable {
    case inReview, inProgress, contradictory, backlog, done

    /// Nil stands for labels that contradict each other.
    init(_ status: TicketStatus?) {
        self =
            switch status {
            case .backlog: .backlog
            case .inProgress: .inProgress
            case .inReview: .inReview
            case .done: .done
            case nil: .contradictory
            }
    }
}

/// How the tickets of a space are laid out.
public enum TicketLayout: String, Codable, Sendable { case list, board }

/// What the user chose to see in one space.
public struct TicketView: Codable, Equatable, Sendable {
    public var isMine = false
    public var stage = TicketStage.all
    /// Usernames.
    public var people: Set<String> = []
    /// Names of labels, here and in `projects`.
    public var labels: Set<String> = []
    public var projects: Set<String> = []
    /// Ids of goals.
    public var goals: Set<String> = []
    /// In the list and on the board.
    public var folded: Set<TicketGroup> = []
    public var layout = TicketLayout.list
    /// The columns taken off the board.
    public var hidden: Set<TicketGroup> = []

    public init() {}

    /// The file of the views is read as a whole: a key that an earlier version did not write must not lose the others.
    public init(from decoder: any Decoder) throws {
        let kept = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, into value: inout Value) throws {
            value = try kept.decodeIfPresent(Value.self, forKey: key) ?? value
        }
        try read(.isMine, into: &isMine)
        try read(.stage, into: &stage)
        try read(.people, into: &people)
        try read(.labels, into: &labels)
        try read(.projects, into: &projects)
        try read(.goals, into: &goals)
        try read(.folded, into: &folded)
        try read(.layout, into: &layout)
        try read(.hidden, into: &hidden)
    }

    public var hasFilters: Bool { !(people.isEmpty && labels.isEmpty && projects.isEmpty && goals.isEmpty) }

    public mutating func clearFilters() { (people, labels, projects, goals) = ([], [], [], []) }
}

/// The tickets of one reading, ready to be shown: each one is resolved and sorted once, then only filtered.
public struct TicketList: Equatable, Sendable {
    public struct Row: Identifiable, Equatable, Sendable {
        public let issue: Issue
        public let group: TicketGroup
        public let priority: TicketPriority?
        public let type: TicketType?
        /// The labels that name a part of the product.
        public let projects: [Label]
        /// Those whose meaning is not told by the rest of the row: the ones without a meaning, and those of a status, a
        /// priority or a type that contradict each other.
        public let labels: [Label]
        /// Those that say they close the ticket, the newest first.
        public let mergeRequests: [MergeRequest]

        /// The newest open one, which the list and the board show.
        public var mergeRequest: MergeRequest? { mergeRequests.first { $0.state == "opened" } }

        public var id: Int { issue.id }
    }

    public struct Group: Identifiable, Equatable, Sendable {
        public let id: TicketGroup
        public let rows: [Row]
    }

    public enum Filter: CaseIterable, Sendable {
        case person, label, project, goal

        /// Where a view keeps what was chosen.
        public var chosen: WritableKeyPath<TicketView, Set<String>> {
            switch self {
            case .person: \.people
            case .label: \.labels
            case .project: \.projects
            case .goal: \.goals
            }
        }
    }

    public struct Choice: Identifiable, Equatable, Sendable {
        /// The username, the whole name of the label, or the id of the goal.
        public let id: String
        public let name: String
    }

    public let rows: [Row]
    /// All epics, or all milestones.
    public let goals: [GoalProgress]
    /// The open ones then the merged ones, the last updated first. Nil when the project does not show them.
    public let requests: [MergeRequest]?
    /// The newest first. Nil when GitLab does not show the to-dos.
    public private(set) var inbox: [InboxEntry]?
    private let me: Person?
    /// Also those of the goals that are closed.
    private let goalTitles: [String: String]
    private let offered: [Filter: [Choice]]

    public init(_ tickets: Tickets, rules: LabelRules) {
        let labels = Dictionary(tickets.labels.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let requests = Self.closingRequests(of: tickets)
        let rows = tickets.issues.map { issue in
            let group = TicketGroup(rules.status(of: issue))
            let (priority, type) = (rules.priority(of: issue), rules.type(of: issue))
            let isUntold = { (name: String) in
                switch rules.meanings[name] {
                case nil: true
                case .status: group == .contradictory
                case .priority: priority == nil
                case .type: type == nil
                case .project: false
                }
            }
            return Row(
                issue: issue, group: group, priority: priority, type: type,
                projects: issue.labels.filter { rules.meanings[$0] == .project }.compactMap { labels[$0] },
                labels: issue.labels.filter(isUntold).compactMap { labels[$0] },
                mergeRequests: requests[issue.iid] ?? [])
        }.sorted(by: Self.isBefore)
        self.rows = rows
        self.requests = tickets.mergeRequests?.sorted {
            ($0.state == "opened" ? 1 : 0, $0.updatedAt, $0.iid) > ($1.state == "opened" ? 1 : 0, $1.updatedAt, $1.iid)
        }
        me = tickets.me
        goalTitles = Dictionary(
            tickets.issues.flatMap(\.goals).map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        var held: [String: [Row]] = [:]
        for row in rows { for goal in row.issue.goals { held[goal.id, default: []].append(row) } }
        goals = tickets.goals.map { GoalProgress(goal: $0, groups: Self.groups(of: held[$0.id] ?? [])) }

        let assignees = Dictionary(
            tickets.issues.flatMap(\.assignees).map { ($0.username, $0.name) }, uniquingKeysWith: { first, _ in first })
        let isProject = { (name: String) in rules.meanings[name] == .project }
        offered = [
            .person: Self.sorted(assignees.map { Choice(id: $0.key, name: $0.value) }),
            .label: Self.sorted(labels.keys.filter { !isProject($0) }.map { Choice(id: $0, name: $0) }),
            .project: Self.sorted(
                labels.keys.filter(isProject).map { Choice(id: $0, name: LabelRules.shortName($0)) }),
            .goal: Self.sorted(goals.map { Choice(id: $0.id, name: $0.goal.title) }),
        ]
        inbox = tickets.inbox.map { entries(of: $0, in: tickets) }
    }

    /// What a filter can offer, with what is chosen but no longer in the project, so that it can be unchosen.
    public func choices(_ filter: Filter, for view: TicketView) -> [Choice] {
        let known = offered[filter] ?? []
        let gone = view[keyPath: filter.chosen].subtracting(known.map(\.id))
        guard !gone.isEmpty else { return known }
        let name = { (id: String) in
            switch filter {
            case .person, .label: id
            case .project: LabelRules.shortName(id)
            case .goal: goalTitles[id] ?? id.capitalized
            }
        }
        return Self.sorted(known + gone.map { Choice(id: $0, name: name($0)) })
    }

    public func row(_ iid: Int) -> Row? { rows.first { $0.issue.iid == iid } }

    /// The web address of the project, which only its tickets and its merge requests tell.
    public var projectPage: URL? { rows.first?.issue.projectPage ?? requests?.first?.projectPage }

    public func request(_ iid: Int) -> MergeRequest? { requests?.first { $0.iid == iid } }

    /// The tickets that a merge request says it closes, else the one that its branch names.
    public func tickets(of request: MergeRequest) -> [Row] {
        let closed = rows.filter { $0.mergeRequests.contains { $0.iid == request.iid } }
        guard closed.isEmpty else { return closed }
        return TicketChoice.number(inBranch: request.sourceBranch).flatMap(row).map { [$0] } ?? []
    }

    /// The newest open merge request of a branch of the project. A fork can have a branch of the same name.
    public func request(ofBranch branch: String) -> MergeRequest? {
        requests?.filter {
            $0.state == "opened" && $0.sourceBranch == branch && $0.sourceProjectId == $0.targetProjectId
        }.max { $0.iid < $1.iid }
    }

    /// For a number, with or without `#`, the tickets whose number starts with it, the exact one first. Else those whose
    /// title holds the text, whatever its case and accents. All of them when nothing is typed.
    public func search(_ text: String) -> [Row] {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let number = String(text.drop { $0 == "#" })
        guard !number.isEmpty else { return rows }
        guard number.allSatisfy({ "0"..."9" ~= $0 }) else {
            return rows.filter { $0.issue.title.localizedStandardContains(text) }
        }
        let found = rows.filter { String($0.issue.iid).hasPrefix(number) }
        return found.filter { String($0.issue.iid) == number } + found.filter { String($0.issue.iid) != number }
    }

    public func goal(_ id: String) -> GoalProgress? { goals.first { $0.id == id } }

    /// Without the empty ones. A folded group keeps its rows.
    public func groups(for view: TicketView) -> [Group] { Self.groups(of: rows.filter { matches($0, view) }) }

    private static func groups(of rows: [Row]) -> [Group] {
        let shown = Dictionary(grouping: rows, by: \.group)
        return TicketGroup.allCases.compactMap { group in shown[group].map { Group(id: group, rows: $0) } }
    }

    /// The columns of the board, from the groups of the list: each status of the stage, also without a ticket. The one of
    /// contradictory labels is there only for the tickets that have them.
    public static func columns(of groups: [Group], for stage: TicketStage) -> [Group] {
        let order: [TicketGroup] = [.backlog, .inProgress, .inReview, .contradictory, .done]
        return order.filter(stage.includes).compactMap { id in
            groups.first { $0.id == id } ?? (id == .contradictory ? nil : Group(id: id, rows: []))
        }
    }

    /// Within one kind of filter any choice will do; between kinds, all must.
    private func matches(_ row: Row, _ view: TicketView) -> Bool {
        let issue = row.issue
        return view.stage.includes(row.group)
            && (!view.isMine || issue.assignees.contains { $0.id == me?.id })
            && (view.people.isEmpty || issue.assignees.contains { view.people.contains($0.username) })
            && (view.labels.isEmpty || !view.labels.isDisjoint(with: issue.labels))
            && (view.projects.isEmpty || !view.projects.isDisjoint(with: issue.labels))
            && (view.goals.isEmpty || issue.goals.contains { view.goals.contains($0.id) })
    }

    /// The most urgent first, then the one updated last.
    private static func isBefore(_ one: Row, _ other: Row) -> Bool {
        func rank(_ row: Row) -> Int {
            row.priority.flatMap(TicketPriority.allCases.firstIndex) ?? TicketPriority.allCases.count
        }
        return (rank(one), other.issue.updatedAt, other.issue.iid) < (rank(other), one.issue.updatedAt, one.issue.iid)
    }

    private static func sorted(_ choices: [Choice]) -> [Choice] {
        choices.sorted { one, other in
            let order = one.name.localizedStandardCompare(other.name)
            return order == .orderedSame ? one.id < other.id : order == .orderedAscending
        }
    }

    // MARK: Merge requests

    /// By the number of the ticket, the merge requests that say they close it, the newest first. One that was closed
    /// without being merged closes nothing.
    private static func closingRequests(of tickets: Tickets) -> [Int: [MergeRequest]] {
        let pages = pages(of: tickets)
        var found: [Int: [MergeRequest]] = [:]
        let requests = (tickets.mergeRequests ?? []).filter { $0.state != "closed" }.sorted { $0.iid > $1.iid }
        for request in requests {
            // A description can close a ticket twice.
            for iid in Set(closedTickets(request.description ?? "", project: tickets.project.path, pages: pages)) {
                found[iid, default: []].append(request)
            }
        }
        return found
    }

    /// The number of each ticket, by its web address.
    static func pages(of tickets: Tickets) -> [String: Int] {
        Dictionary(tickets.issues.map { ($0.webUrl.absoluteString, $0.iid) }, uniquingKeysWith: { first, _ in first })
    }

    /// The tickets that a description closes, as GitLab reads it: a closing word, then references.
    static func closedTickets(_ text: String, project: String, pages: [String: Int]) -> [Int] {
        let closing =
            /\b(?:clos(?:e[sd]?|ing)|fix(?:e[sd]|ing)?|resolv(?:e[sd]?|ing)|implement(?:s|ed|ing)?):? +/.ignoresCase()
        let reference = /(?:issues? +)?(?:(https?:\/\/[^\s,]+\/issues\/[0-9]+)|([\w.\-\/]*)#([0-9]+))/
        let separator = /(?: *,)? +and +| *, */
        var found: [Int] = []
        for word in text.matches(of: closing) {
            var rest = text[word.range.upperBound...]
            while let match = rest.prefixMatch(of: reference) {
                let (_, address, path, number) = match.output
                if let address {
                    if let iid = pages[String(address)] { found.append(iid) }
                } else if let number, let iid = Int(number), let path,
                    path.isEmpty || path.caseInsensitiveCompare(project) == .orderedSame
                {
                    found.append(iid)
                }
                rest = rest[match.range.upperBound...]
                guard let between = rest.prefixMatch(of: separator) else { break }
                rest = rest[between.range.upperBound...]
            }
        }
        return found
    }
}
