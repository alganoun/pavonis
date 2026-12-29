import GitLab
import SwiftUI

/// How far an epic or a milestone is, and its tickets.
struct GoalPage: View {
    let progress: GoalProgress
    /// The web address of the project.
    let project: URL
    /// False while something else has the keyboard: the space selector, or the page of a ticket over this one.
    let takesKeys: Bool
    let open: (Int) -> Void
    let openPage: (URL) -> Void
    /// Shows these tickets in the list.
    let list: () -> Void
    let back: () -> Void

    private var goal: Goal { progress.goal }

    var body: some View {
        PageColumn(top: Theme.Goal.top, takesKeys: takesKeys, back: back) {
            Text(verbatim: goal.title)
                .font(Typeface.text(Theme.TextSize.page, .semibold))
                .tracking(Theme.Page.titleTracking)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            facts.padding(.top, Theme.Goal.factsTop)
            if let description = goal.description, !description.isEmpty {
                MarkdownView(text: description, page: project)
                    .foregroundStyle(Theme.rowText)
                    .frame(maxWidth: Theme.Goal.textWidth, alignment: .leading)
                    .padding(.top, Theme.Goal.textTop)
            }
            ProgressCard(progress: progress, project: project).padding(.top, Theme.Goal.cardTop)
            HStack {
                Text(GoalTexts.tickets)
                    .font(Typeface.text(Theme.TextSize.card, .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: list) { Label(GoalTexts.viewList, systemImage: TicketLayout.list.symbol) }
                    .buttonStyle(CardButtonStyle())
            }
            .padding(.top, Theme.Goal.ticketsTop)
            .padding(.bottom, Theme.Goal.ticketsBottom)
            LazyVStack(spacing: 0) {
                ForEach(progress.groups.flatMap(\.rows)) { row in
                    GoalTicket(row: row) { open(row.issue.iid) }
                        .contextMenu {
                            if let page = row.issue.page { Button(GitLabTexts.openInGitLab) { openPage(page) } }
                        }
                }
            }
        }
        // Under the line. A scroll view that touches the title bar would draw its text behind the title.
        .padding(.top, Theme.Bar.line)
        .background(Theme.surface)
    }

    /// When it is due, who created it, and its status.
    private var facts: some View {
        Wrapping(spacing: Theme.Goal.factGap) {
            if let day = goal.dueDate {
                HStack(spacing: Theme.Goal.flagGap) {
                    Image(systemName: "flag")
                    Text(verbatim: GoalTexts.due(day.writtenDay(.wide)))
                }
                .frame(height: Theme.Page.stateHeight)
            }
            if let author = goal.author {
                HStack(spacing: Theme.Page.commentGap) {
                    Avatar(people: [author])
                    Text(verbatim: author.name)
                }
                .frame(height: Theme.Page.stateHeight)
                .help(GoalTexts.created(by: author.name))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(GoalTexts.created(by: author.name))
            }
            Tag(text: LabelMeaning.status(progress.status).title).foregroundStyle(Theme.rowText)
        }
        .font(Typeface.text(Theme.TextSize.body))
        .foregroundStyle(Theme.muted)
    }
}

private struct ProgressCard: View {
    let progress: GoalProgress
    let project: URL

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(GoalTexts.progress).font(Typeface.text(Theme.TextSize.body, .semibold))
                Spacer()
                Text(verbatim: progress.doneText)
                    .font(Typeface.text(Theme.TextSize.label))
                    .monospacedDigit()
                    .foregroundStyle(Theme.muted)
            }
            .frame(height: Theme.Goal.cardTitle)
            Canvas { context, size in
                var x: CGFloat = 0
                for part in ProgressBar.parts(of: progress.groups, in: size.width) {
                    let box = CGRect(x: x, y: 0, width: part.width, height: size.height)
                    context.fill(
                        Path(roundedRect: box, cornerRadius: size.height / 2), with: .color(part.group.color))
                    x += part.width + Theme.Goal.barGap
                }
            }
            .frame(height: Theme.Goal.bar)
            .padding(.top, Theme.Goal.barTop)
            .accessibilityHidden(true)
            Wrapping(spacing: Theme.Goal.factGap) {
                ForEach(TicketList.columns(of: progress.groups, for: .all).filter { !$0.rows.isEmpty }) { group in
                    HStack(spacing: Theme.Goal.legendGap) {
                        TicketStatusIcon(group: group.id)
                        Text(verbatim: "\(group.id.title) \(group.rows.count)").monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .font(Typeface.text(Theme.TextSize.body))
            .foregroundStyle(Theme.muted)
            .padding(.top, Theme.Goal.legendTop)
        }
        .padding(.horizontal, Theme.Goal.cardInset)
        .padding(.vertical, Theme.Goal.cardPadding)
        .background(Theme.raised, in: shape)
        .overlay { shape.strokeBorder(Theme.border) }
        .help(GoalTexts.onlyTickets(of: String(project.path.dropFirst())))
    }
}

enum ProgressBar {
    /// One part for each ticket. When they would be too narrow to tell apart, one for each status, as wide as its share,
    /// but never too narrow to see.
    static func parts(of groups: [TicketList.Group], in width: CGFloat) -> [(group: TicketGroup, width: CGFloat)] {
        parts(of: groups.map { ($0.id, $0.rows.count) }, in: width).map { ($0.part, $0.width) }
    }

    /// The same for any parts, each with how many there are of it.
    static func parts<Part>(of counts: [(Part, Int)], in width: CGFloat) -> [(part: Part, width: CGFloat)] {
        let (gap, least) = (Theme.Goal.barGap, Theme.Goal.bar)
        let total = CGFloat(counts.reduce(0) { $0 + $1.1 })
        let each = (width + gap) / total - gap
        if each >= least { return counts.flatMap { part, count in (0..<count).map { _ in (part, each) } } }
        let shared = max(width - gap * CGFloat(counts.count - 1) - least * CGFloat(counts.count), 0)
        return counts.map { ($0.0, least + shared * CGFloat($0.1) / total) }
    }
}

/// A ticket of the goal. A click opens its page.
private struct GoalTicket: View {
    let row: TicketList.Row
    let open: () -> Void
    @State private var isHovered = false

    var body: some View {
        let symbol = Theme.Tickets.symbolWidth
        let status = Theme.Tickets.statusWidth
        Button(action: open) {
            HStack(spacing: 0) {
                Group { if let priority = row.priority { PriorityIcon(priority: priority) } else { Color.clear } }
                    .frame(width: symbol, height: symbol)
                    .padding(.leading, Theme.Goal.priorityCentre - symbol / 2)
                Text(verbatim: "#\(row.issue.iid)")
                    .font(Typeface.code(Theme.Goal.number))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                    .frame(
                        width: Theme.Goal.statusCentre - status / 2 - Theme.Goal.numberX, alignment: .leading
                    )
                    .padding(.leading, Theme.Goal.numberX - Theme.Goal.priorityCentre - symbol / 2)
                TicketStatusIcon(group: row.group).help(row.group.title)
                Text(verbatim: row.issue.title)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(row.issue.title)
                    .padding(.leading, Theme.Goal.titleX - Theme.Goal.statusCentre - status / 2)
                Spacer(minLength: Theme.Goal.endGap)
                end
            }
            .font(Typeface.text(Theme.TextSize.body))
            .frame(height: Theme.Goal.row)
            .background(isHovered ? Theme.hover : .clear)
            .overlay(alignment: .bottom) { Theme.Goal.rowLine.frame(height: Theme.Bar.line) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(row.spoken)
    }

    /// The type, the merge request, who has it, and when it was last updated.
    private var end: some View {
        HStack(spacing: Theme.Goal.endGap) {
            if let type = row.type { Tag(text: LabelMeaning.type(type).title).foregroundStyle(Theme.rowText) }
            if let request = row.mergeRequest {
                MergeRequestShape()
                    .stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                    .frame(width: Theme.Tickets.chipIcon, height: Theme.Tickets.chipIcon)
                    .help("!\(request.iid) · \(request.title)")
            }
            Avatar(people: row.issue.assignees)
            Text(row.issue.updatedAt.ticketDay())
                .font(Typeface.text(Theme.TextSize.label))
                .foregroundStyle(Theme.muted)
                .help(GitLabTexts.updated(row.issue.updatedAt.longDayAndTime))
        }
        .lineLimit(1)
        .fixedSize()
        .padding(.trailing, Theme.Goal.dateRight)
    }
}

/// A word in a box.
struct Tag: View {
    let text: String
    var font = Typeface.text(Theme.TextSize.label)
    var height = Theme.Page.stateHeight

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Tickets.chipRadius)
        Text(verbatim: text)
            .font(font)
            .lineLimit(1)
            .padding(.horizontal, Theme.Page.stateInset)
            .frame(height: height)
            .background(Theme.raised, in: shape)
            .overlay { shape.strokeBorder(Theme.border) }
    }
}

/// Which goal is open, in place of the title of the tickets.
struct GoalTitle: View {
    let goal: Goal
    let width: CGFloat

    var body: some View {
        HStack(spacing: Theme.Bar.titleGap) {
            Image(systemName: Goal.symbol).foregroundStyle(Theme.muted).accessibilityHidden(true)
            Text(goal.kind.titles).foregroundStyle(Theme.muted).fixedSize()
            Text(verbatim: "/").foregroundStyle(Theme.muted).accessibilityHidden(true)
            Text(verbatim: goal.title)
        }
        .font(Typeface.text(Theme.TextSize.body, .medium))
        .foregroundStyle(Theme.text)
        .lineLimit(1)
        .frame(maxWidth: width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, Theme.Bar.titleInset)
    }
}

extension Goal { static let symbol = "target" }
