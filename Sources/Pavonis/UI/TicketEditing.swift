import GitLab
import SwiftUI

/// What the window can change of the tickets of one space. There is none while the switch of its project is off: a
/// view without one shows no control.
@MainActor
struct TicketEditing {
    let tickets: SpaceTickets
    let space: String

    init?(_ tickets: SpaceTickets, space: String) {
        guard tickets.entries[space]?.settings.allowsWriting == true else { return nil }
        (self.tickets, self.space) = (tickets, space)
    }

    private var entry: SpaceTickets.Entry? { tickets.entries[space] }
    private var rules: LabelRules { entry?.settings.labels ?? LabelRules() }

    /// The ticket with what the user chose for it, which the menus tick.
    func wanted(_ issue: Issue) -> Issue { entry?.wanted(issue) ?? issue }

    func description(of issue: Issue) -> String? {
        entry?.description(of: issue) ?? issue.description
    }

    func status(of issue: Issue) -> TicketStatus? { rules.status(of: wanted(issue)) }

    /// False for a status that no label of the project means.
    func canMove(_ issue: Issue, to status: TicketStatus) -> Bool {
        rules.moving(wanted(issue), to: status, among: entry?.tickets?.labels ?? []) != nil
    }

    func move(_ issue: Issue, to status: TicketStatus) { tickets.move(issue.iid, to: status, in: space) }

    /// A card left on a column, given by the address of its ticket. False for anything else, and for the column of
    /// labels that contradict each other, which no status means.
    func drop(_ urls: [URL], on group: TicketGroup) -> Bool {
        guard let status = group.status, let url = urls.first,
            case .page(.ticket(let iid)) = tickets.destination(of: url, in: space),
            let issue = entry?.list?.row(iid)?.issue,
            canMove(issue, to: status)
        else { return false }
        move(issue, to: status)
        return true
    }

    /// False for a status that no label of the project means, but the backlog, which needs none.
    private func canCreate(in status: TicketStatus) -> Bool {
        status == .backlog || rules.statusLabel(status, among: entry?.tickets?.labels ?? []) != nil
    }

    /// Those that a new ticket can have.
    var newStatuses: [TicketStatus] { TicketStatus.allCases.filter { $0 != .done && canCreate(in: $0) } }

    /// The status of a ticket made from the header of this group. Nil where none can be made.
    func newStatus(in group: TicketGroup) -> TicketStatus? {
        group.status.flatMap { newStatuses.contains($0) ? $0 : nil }
    }

    /// Those of the project.
    var members: [Person] { entry?.tickets?.members ?? [] }

    func assign(_ person: Person?, to issue: Issue) {
        tickets.edit(issue.iid, in: space) { $0.assignees = person.map { [$0] } ?? [] }
    }

    /// The labels of the project, without those of a status: the menu of the status chooses it.
    var labels: [String] {
        (entry?.tickets?.labels.map(\.name) ?? [])
            .filter { if case .status = rules.meanings[$0] { false } else { true } }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func toggle(_ label: String, of issue: Issue) {
        tickets.edit(issue.iid, in: space) { wanted in
            if wanted.labels.contains(label) {
                wanted.labels.removeAll { $0 == label }
            } else {
                wanted.labels.append(label)
            }
        }
    }

    func comment(on iid: Int) -> CommentDraft { entry?.commentDrafts[iid] ?? CommentDraft() }
}

extension TicketGroup {
    /// Nil for labels that contradict each other.
    var status: TicketStatus? {
        switch self {
        case .backlog: .backlog
        case .inProgress: .inProgress
        case .inReview: .inReview
        case .done: .done
        case .contradictory: nil
        }
    }
}

/// The statuses, as the items of a menu.
struct StatusChoices: View {
    let issue: Issue
    let editing: TicketEditing

    var body: some View {
        ForEach(TicketStatus.allCases, id: \.self) { status in
            Toggle(
                LabelMeaning.status(status).title,
                isOn: Binding(
                    get: { editing.status(of: issue) == status }, set: { _ in editing.move(issue, to: status) })
            )
            .disabled(!editing.canMove(issue, to: status))
        }
    }
}

/// Ticks a box of the description of the open ticket.
struct BoxTick: Equatable {
    let tickets: SpaceTickets
    let space: String
    let iid: Int

    static func == (one: Self, other: Self) -> Bool {
        one.tickets === other.tickets && one.space == other.space && one.iid == other.iid
    }

    @MainActor
    func toggle(line: Int) { tickets.toggleBox(line: line, of: iid, in: space) }
}
