import AppKit
import GitLab
import SwiftUI

/// The headers and the tickets, one flat list.
enum TicketItem: Identifiable {
    enum ID: Hashable { case group(TicketGroup), ticket(Int) }

    case header(TicketList.Group, isFirst: Bool)
    case ticket(TicketList.Row)

    var id: ID {
        switch self {
        case .header(let group, _): .group(group.id)
        case .ticket(let row): .ticket(row.id)
        }
    }

    var isHeader: Bool { if case .header = self { true } else { false } }

    static func all(of groups: [TicketList.Group], folded: Set<TicketGroup>) -> [TicketItem] {
        groups.enumerated().flatMap { index, group in
            [.header(group, isFirst: index == 0)] + (folded.contains(group.id) ? [] : group.rows.map(TicketItem.ticket))
        }
    }
}

struct TicketRows: View {
    let items: [TicketItem]
    /// With it, the menu of a ticket moves it to another status.
    var editing: TicketEditing?
    /// Writes a new ticket in the status of a group.
    var add: (TicketStatus) -> Void = { _ in }
    let folded: Set<TicketGroup>
    /// False while something else in the window has the keyboard, such as the space selector.
    let takesKeys: Bool
    /// Shows the page of a ticket.
    let open: (Int) -> Void
    let openPage: (URL) -> Void
    let fold: (TicketGroup) -> Void
    @State private var selection: TicketItem.ID?
    @State private var isCompact = false

    var body: some View {
        List(selection: $selection) {
            ForEach(items) { item in
                // One view for each item, whatever it is: else the list builds every row to count them, at each step.
                VStack(spacing: 0) { row(item) }
                    .selectionDisabled(item.isHeader)
                    // A cell is not as far from the edges as a row must be: the content goes out of it by the
                    // difference.
                    .listRowInsets(
                        EdgeInsets(
                            top: 0, leading: Theme.Tickets.margin - Theme.Tickets.cellLeading, bottom: 0,
                            trailing: Theme.Tickets.margin - Theme.Tickets.cellTrailing)
                    )
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 0)
        .scrollContentBackground(.hidden)
        // A double click, and Return.
        .contextMenu(forSelectionType: TicketItem.ID.self) { ids in
            if let issue = issue(of: ids) {
                if let editing { Menu(GitLabTexts.status) { StatusChoices(issue: issue, editing: editing) } }
                if let page = issue.page { Button(GitLabTexts.openInGitLab) { openPage(page) } }
            }
        } primaryAction: { ids in
            if let issue = issue(of: ids) { open(issue.iid) }
        }
        .onGeometryChange(for: Bool.self) {
            $0.size.width < Theme.Tickets.compactWidth
        } action: {
            isCompact = $0
        }
        .background { if takesKeys { ListFocus() } }
    }

    @ViewBuilder private func row(_ item: TicketItem) -> some View {
        switch item {
        case .header(let group, let isFirst):
            // The space around a header is padding: the list gives the top inset of a row to its bottom too.
            TicketHeader(group: group, isFolded: folded.contains(group.id)) { fold(group.id) }
                .overlay(alignment: .trailing) {
                    if let status = editing?.newStatus(in: group.id) {
                        AddTicketButton(group: group.id) { add(status) }
                            .padding(.trailing, Theme.NewTicket.headerCentre - Theme.Space.x6 / 2)
                    }
                }
                .padding(.top, isFirst ? 0 : Theme.Tickets.headerTop)
                .padding(.bottom, Theme.Tickets.headerBottom)
        case .ticket(let ticket):
            TicketRow(row: ticket, isSelected: selection == item.id, isCompact: isCompact)
                .accessibilityAction { open(ticket.issue.iid) }
        }
    }

    /// The ticket among `ids`.
    private func issue(of ids: Set<TicketItem.ID>) -> Issue? {
        for case .ticket(let row) in items where ids.contains(.ticket(row.id)) { return row.issue }
        return nil
    }
}

extension URL {
    var isWebPage: Bool { ["http", "https"].contains(scheme?.lowercased()) }
}

extension Issue {
    /// Its page on GitLab, when the address is one of the web. The server writes it.
    var page: URL? { webUrl.isWebPage ? webUrl : nil }
}

/// The `+` of a column or of a group.
struct AddTicketButton: View {
    let group: TicketGroup
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: Theme.iconSize, weight: .medium))
                .foregroundStyle(Theme.muted)
                .frame(width: Theme.Space.x6, height: Theme.Space.x6)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(TicketsTexts.newTicket(in: group.title))
        .accessibilityLabel(TicketsTexts.spokenNewTicket(in: group.title))
    }
}

/// A group of tickets. A click anywhere on it folds it, but on its `+`.
private struct TicketHeader: View {
    let group: TicketList.Group
    let isFolded: Bool
    let fold: () -> Void

    var body: some View {
        let chevron = Theme.Tickets.symbolWidth
        let chevronX = Theme.Tickets.chevronCentre - Theme.Tickets.margin - chevron / 2
        let icon = Theme.Tickets.statusWidth
        Button(action: fold) {
            HStack(spacing: 0) {
                Image(systemName: "chevron.down")
                    .font(.system(size: Theme.TextSize.secondary, weight: .semibold))
                    .foregroundStyle(Theme.muted)
                    .rotationEffect(isFolded ? .degrees(-90) : .zero)
                    .frame(width: chevron)
                    .padding(.leading, chevronX)
                TicketStatusIcon(group: group.id)
                    .padding(
                        .leading,
                        Theme.Tickets.headerIconCentre - Theme.Tickets.chevronCentre - chevron / 2 - icon / 2)
                Text(group.id.title)
                    .font(Typeface.text(Theme.TextSize.body, .medium))
                    .padding(.leading, Theme.Tickets.headerTextX - Theme.Tickets.headerIconCentre - icon / 2)
                Text(verbatim: "\(group.rows.count)")
                    .monospacedDigit()
                    .foregroundStyle(Theme.muted)
                    .padding(.leading, Theme.Tickets.countGap)
                Spacer(minLength: 0)
            }
            .lineLimit(1)
            .frame(height: Theme.Tickets.header)
            .background(
                LinearGradient(
                    colors: [group.id.color.opacity(Theme.Tickets.headerTint), Theme.rail], startPoint: .leading,
                    endPoint: .trailing),
                in: .rect(cornerRadius: Theme.Tickets.headerRadius)
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background(SystemHighlightRemover())
        .accessibilityLabel("\(group.id.title), \(group.rows.count)")
        .accessibilityValue(isFolded ? TicketsTexts.folded : TicketsTexts.unfolded)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct TicketRow: View {
    let row: TicketList.Row
    let isSelected: Bool
    let isCompact: Bool
    @State private var isHovered = false

    private var issue: Issue { row.issue }

    var body: some View {
        HStack(spacing: 0) {
            start
            Text(issue.title)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(issue.title)
                .padding(.leading, Theme.Tickets.titleX - Theme.Tickets.statusCentre - Theme.Tickets.statusWidth / 2)
            Spacer(minLength: Theme.Tickets.chipGap)
            chips
            end
        }
        .font(Typeface.text(Theme.TextSize.body))
        .frame(height: Theme.Tickets.row)
        .background(SystemHighlightRemover())
        .background { RowBackground(isSelected: isSelected, isHovered: isHovered) }
        .onHover { isHovered = $0 }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.spoken)
    }

    /// The priority, the number and the status.
    @ViewBuilder private var start: some View {
        let width = Theme.Tickets.symbolWidth
        Group {
            if let priority = row.priority {
                PriorityIcon(priority: priority)
            } else {
                Color.clear.frame(height: 0)
            }
        }
        .frame(width: width)
        .padding(.leading, Theme.Tickets.priorityCentre - Theme.Tickets.margin - width / 2)
        Text(verbatim: "#\(issue.iid)")
            .monospacedDigit()
            .foregroundStyle(Theme.muted)
            .lineLimit(1)
            .frame(
                width: Theme.Tickets.statusCentre - Theme.Tickets.statusWidth / 2 - Theme.Tickets.numberX,
                alignment: .leading
            )
            .padding(.leading, Theme.Tickets.numberX - Theme.Tickets.priorityCentre - width / 2)
        TicketStatusIcon(group: row.group).help(row.group.title)
    }

    /// The merge request, the type and the project.
    @ViewBuilder private var chips: some View {
        if let request = row.mergeRequest {
            Chip.request(request, isCompact: isCompact).padding(.trailing, Theme.Tickets.chipGap)
        }
        Group {
            if let type = row.type {
                Chip.type(type, isCompact: isCompact, width: Theme.Tickets.typeWidth)
            } else {
                Chip.room(isCompact: isCompact, width: Theme.Tickets.typeWidth)
            }
        }
        .padding(.trailing, Theme.Tickets.chipGap)
        Group {
            if row.projects.isEmpty {
                Chip.room(isCompact: isCompact, width: Theme.Tickets.projectWidth)
            } else {
                Chip.projects(row.projects, isCompact: isCompact, width: Theme.Tickets.projectWidth)
            }
        }
        .padding(.trailing, Theme.Tickets.projectRight - Theme.Tickets.avatarRight - Theme.Tickets.avatar)
    }

    /// Who has it, and when it was last updated.
    @ViewBuilder private var end: some View {
        Avatar(people: issue.assignees)
            .padding(.trailing, Theme.Tickets.avatarRight - Theme.Tickets.dateRight - Theme.Tickets.dateWidth)
        Text(issue.updatedAt.ticketDay())
            .font(Typeface.text(Theme.TextSize.label))
            .foregroundStyle(Theme.muted)
            .lineLimit(1)
            .fixedSize()
            .frame(width: Theme.Tickets.dateWidth, alignment: .trailing)
            .help(GitLabTexts.updated(issue.updatedAt.longDayAndTime))
            .padding(.trailing, Theme.Tickets.dateRight - Theme.Tickets.margin)
    }
}

extension TicketList.Row {
    /// What VoiceOver says of a ticket, in the list and on the board.
    var spoken: String {
        let said = priority.map { TicketsTexts.spokenPriority(LabelMeaning.priority($0).title.lowercased()) }
        let kind = type.map { LabelMeaning.type($0).title }
        let names = projects.map { LabelRules.shortName($0.name) }
        let request = mergeRequest.map { TicketsTexts.spokenRequest($0.iid) }
        let parts: [String?] =
            ["#\(issue.iid)", issue.title, group.title, said, kind] + names + [request]
            + issue.assignees.map(\.name) + [issue.updatedAt.ticketDay()]
        return parts.compactMap(\.self).joined(separator: ", ")
    }
}

struct PriorityIcon: View {
    let priority: TicketPriority

    var body: some View {
        Image(systemName: symbol)
            .foregroundStyle(priority == .urgent ? Theme.waiting : Theme.muted)
            .help(TicketsTexts.priority(LabelMeaning.priority(priority).title))
    }

    private var symbol: String {
        switch priority {
        case .urgent: "bolt"
        case .high: "chevron.up.2"
        case .medium: "equal"
        case .low: "chevron.down"
        }
    }
}

/// An icon and a word in a border. In a narrow list, the icon alone.
struct Chip: View {
    /// Nil for a merge request: the symbol of macOS cannot be read at this size.
    let icon: String?
    let color: Color
    let text: String
    let isCompact: Bool
    /// Nil to take the room of its text.
    var width: CGFloat?
    /// Gets shorter than its text where there is no room for it.
    var canTruncate = false

    private static let compactWidth = Theme.Tickets.chipIcon + 2 * Theme.Tickets.chipInset

    /// Keeps the columns when a ticket has nothing to put there.
    static func room(isCompact: Bool, width: CGFloat) -> some View {
        Color.clear.frame(width: isCompact ? compactWidth : width, height: Theme.Tickets.chipHeight)
    }

    static func request(_ request: MergeRequest, isCompact: Bool = false) -> some View {
        Chip(icon: nil, color: Theme.working, text: "!\(request.iid)", isCompact: isCompact)
            .help("!\(request.iid) · \(request.title)")
    }

    static func type(_ type: TicketType, isCompact: Bool = false, width: CGFloat? = nil) -> some View {
        Chip(
            icon: type == .bug ? "ladybug" : "checklist", color: type == .bug ? Theme.waiting : Theme.muted,
            text: LabelMeaning.type(type).title, isCompact: isCompact, width: width)
    }

    /// The first project, with all of them in its tooltip. Nothing without one.
    @ViewBuilder static func projects(
        _ projects: [GitLab.Label], isCompact: Bool = false, width: CGFloat? = nil, canTruncate: Bool = false
    ) -> some View {
        if let first = projects.first {
            Chip(
                icon: "cube", color: Theme.label(first.color), text: LabelRules.shortName(first.name),
                isCompact: isCompact, width: width, canTruncate: canTruncate
            )
            .help(projects.map { LabelRules.shortName($0.name) }.joined(separator: ", "))
        }
    }

    var body: some View {
        HStack(spacing: Theme.Tickets.chipIconGap) {
            Group {
                if let icon {
                    Image(systemName: icon)
                } else {
                    MergeRequestShape()
                        .stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                        .frame(height: Theme.Tickets.chipIcon)
                }
            }
            .foregroundStyle(color)
            .frame(width: Theme.Tickets.chipIcon)
            if !isCompact { Text(verbatim: text).foregroundStyle(Theme.muted).lineLimit(1) }
        }
        .font(Typeface.text(Theme.TextSize.label))
        .padding(.horizontal, Theme.Tickets.chipInset)
        .frame(width: isCompact ? Self.compactWidth : width, height: Theme.Tickets.chipHeight, alignment: .leading)
        .overlay { RoundedRectangle(cornerRadius: Theme.Tickets.chipRadius).strokeBorder(Theme.border) }
        .fixedSize(horizontal: !canTruncate, vertical: true)
    }
}

/// On the same 16 x 16 grid as `StatusShape`.
struct MergeRequestShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for (x, y) in [(3.5, 3.0), (3.5, 13.0), (12.5, 13.0)] {
            path.addEllipse(in: CGRect(x: x - 1.8, y: y - 1.8, width: 3.6, height: 3.6))
        }
        path.addLines([CGPoint(x: 3.5, y: 4.8), CGPoint(x: 3.5, y: 11.2)])
        path.move(to: CGPoint(x: 12.5, y: 11.2))
        path.addLine(to: CGPoint(x: 12.5, y: 5))
        path.addQuadCurve(to: CGPoint(x: 10.5, y: 3), control: CGPoint(x: 12.5, y: 3))
        path.addLine(to: CGPoint(x: 8, y: 3))
        path.addLines([CGPoint(x: 10, y: 1), CGPoint(x: 8, y: 3), CGPoint(x: 10, y: 5)])
        return path.applying(CGAffineTransform(scaleX: rect.width / 16, y: rect.height / 16))
    }
}

/// The initials of the first person, or an empty ring for nobody. Its tooltip names them all.
struct Avatar: View {
    let people: [Person]

    var body: some View {
        Group {
            if let person = people.first {
                Circle()
                    .fill(Theme.Tickets.people[person.id % Theme.Tickets.people.count])
                    .overlay {
                        Text(verbatim: person.initials)
                            .font(Typeface.text(Theme.Tickets.avatarText, .semibold))
                            .foregroundStyle(Theme.markInk)
                    }
            } else {
                Circle().strokeBorder(Theme.idle)
            }
        }
        .frame(width: Theme.Tickets.avatar, height: Theme.Tickets.avatar)
        .help(people.isEmpty ? TicketsTexts.unassigned : people.map(\.name).joined(separator: ", "))
    }
}

extension Person {
    /// The first letters of the first and of the last word of the name.
    var initials: String {
        let words = name.split(whereSeparator: \.isWhitespace)
        let ends = words.count > 1 ? [words.first, words.last] : [words.first]
        return ends.compactMap { $0?.first }.map { $0.uppercased() }.joined()
    }
}

extension TicketGroup {
    var color: Color {
        switch self {
        case .inReview: Theme.waiting
        case .inProgress: Theme.working
        case .contradictory: Theme.error
        case .backlog: Theme.muted
        case .done: Theme.done
        }
    }
}

/// The hexagon of a status, each one with its own drawing, so that none needs its color.
struct TicketStatusIcon: View {
    let group: TicketGroup

    var body: some View {
        Canvas { context, size in
            let inset = Theme.Tickets.statusLine / 2
            let box = CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset)
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: box.minX + x * box.width, y: box.minY + y * box.height)
            }
            func line(_ points: (CGFloat, CGFloat)...) -> Path {
                Path { $0.addLines(points.map { point($0.0, $0.1) }) }
            }
            var hexagon = line((0.5, 0), (1, 0.25), (1, 0.75), (0.5, 1), (0, 0.75), (0, 0.25))
            hexagon.closeSubpath()
            let color = GraphicsContext.Shading.color(group.color)
            let ink = GraphicsContext.Shading.color(Theme.surface)
            let stroke = StrokeStyle(lineWidth: Theme.Tickets.statusLine, lineCap: .round, lineJoin: .round)

            if group == .inReview || group == .done { context.fill(hexagon, with: color) }
            context.stroke(hexagon, with: color, style: stroke)
            switch group {
            case .backlog: break
            case .inProgress:
                var half = context
                half.clip(to: Path(CGRect(x: 0, y: 0, width: size.width / 2, height: size.height)))
                half.fill(hexagon, with: color)
            case .inReview:  // an eye
                let eye = Path {
                    $0.move(to: point(0.18, 0.5))
                    $0.addQuadCurve(to: point(0.82, 0.5), control: point(0.5, 0.2))
                    $0.addQuadCurve(to: point(0.18, 0.5), control: point(0.5, 0.8))
                }
                context.stroke(eye, with: ink, style: stroke)
                let pupil = CGRect(origin: point(0.5, 0.5), size: .zero).insetBy(dx: -1.2, dy: -1.2)
                context.fill(Path(ellipseIn: pupil), with: ink)
            case .done:  // a check mark
                context.stroke(line((0.25, 0.52), (0.43, 0.67), (0.75, 0.34)), with: ink, style: stroke)
            case .contradictory:  // a "!"
                context.stroke(line((0.5, 0.27), (0.5, 0.54)), with: color, style: stroke)
                context.stroke(line((0.5, 0.73), (0.5, 0.731)), with: color, style: stroke)
            }
        }
        .frame(width: Theme.Tickets.statusWidth, height: Theme.Tickets.statusHeight)
        .accessibilityHidden(true)
    }
}
