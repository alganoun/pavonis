import AppKit
import GitLab
import SwiftUI

/// Everything needed to start working on a ticket. What it changes is only prepared: the bar under it sends it.
struct TicketPage: View {
    let row: TicketList.Row
    /// Nil while the switch of the project is off: nothing can be changed.
    var editing: TicketEditing?
    /// The keys are in the comment field.
    var commentFocus: FocusState<Bool>.Binding
    let discussion: SpaceTickets.Discussion?
    /// The web address of the project.
    let project: URL
    /// The agents of the space that are on this ticket.
    let agents: [SessionItem]
    /// The one that « Ticket + terminal » shows.
    let beside: SessionItem?
    /// False while something else in the window has the keyboard, such as the space selector.
    let takesKeys: Bool
    let openRequest: (Int) -> Void
    let show: (String) -> Void
    /// Shows an agent with the ticket beside its terminal.
    let showBeside: (String) -> Void
    let retry: () -> Void
    let back: () -> Void

    private var issue: Issue { row.issue }

    var body: some View {
        // No size of its own: else the page would ask the window to be as tall as its text.
        GeometryReader { area in
            let isNarrow = area.size.width < Theme.Page.narrow
            HStack(alignment: .top, spacing: 0) {
                column(isNarrow: isNarrow)
                if !isNarrow {
                    Theme.border.frame(width: Theme.Bar.line)
                    ScrollView {
                        properties
                            .padding(.horizontal, Theme.Page.panelInset)
                            .padding(.top, Theme.Page.panelTop)
                            .padding(.bottom, Theme.Page.bottom)
                    }
                    .frame(width: Theme.Page.panel - Theme.Bar.line)
                }
            }
        }
        // Under the line. A scroll view that touches the title bar would draw its text behind the title.
        .padding(.top, Theme.Bar.line)
        .background(Theme.surface)
    }

    private func column(isNarrow: Bool) -> some View {
        PageColumn(top: Theme.Page.top, takesKeys: takesKeys, back: back) {
            header
            Text(verbatim: issue.title)
                .font(Typeface.text(Theme.TextSize.page, .semibold))
                .tracking(Theme.Page.titleTracking)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if isNarrow { properties.padding(.top, Theme.Page.sectionTop) }
            if let description, !description.isEmpty {
                MarkdownView(text: description, page: project)
                    .environment(
                        \.boxTick, editing.map { BoxTick(tickets: $0.tickets, space: $0.space, iid: issue.iid) }
                    )
                    .padding(.top, Theme.Page.textTop)
            }
            development
            Theme.border.frame(height: Theme.Bar.line).padding(.top, Theme.Page.lineTop)
            heading(TicketPageTexts.activity).padding(.top, Theme.Page.activityTop)
            TicketComments(discussion: discussion, project: project, retry: retry)
            if let editing {
                CommentField(editing: editing, iid: issue.iid, isRead: discussion?.comments != nil, focus: commentFocus)
                    .padding(.top, Theme.Page.commentTop)
            }
        }
    }

    /// With the boxes that were ticked and are not sent yet.
    private var description: String? {
        guard let editing else { return issue.description }
        return editing.description(of: issue)
    }

    private var properties: TicketProperties {
        TicketProperties(
            row: row, editing: editing, agents: agents, beside: beside, show: show, showBeside: showBeside)
    }

    /// The epic and the milestone, when there is one.
    @ViewBuilder private var header: some View {
        let names = [issue.epic?.title, issue.milestone?.title].compactMap(\.self)
        if !names.isEmpty {
            HStack(spacing: Theme.Page.headerGap) {
                HStack(spacing: Theme.Page.headerIconGap) {
                    Image(systemName: Goal.symbol).accessibilityHidden(true)
                    Text(verbatim: names[0])
                }
                if names.count > 1 {
                    Text(verbatim: "/").accessibilityHidden(true)
                    Text(verbatim: names[1])
                }
            }
            .font(Typeface.text(Theme.Page.text))
            .foregroundStyle(Theme.muted)
            .lineLimit(1)
            .padding(.bottom, Theme.Page.titleTop)
        }
    }

    @ViewBuilder private var development: some View {
        if !row.mergeRequests.isEmpty {
            heading(TicketPageTexts.development).padding(.top, Theme.Page.sectionTop)
            VStack(spacing: Theme.Page.sectionGap) {
                ForEach(row.mergeRequests) { request in
                    MergeRequestCard(request: request) { openRequest(request.iid) }
                }
            }
            .padding(.top, Theme.Page.sectionGap)
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(Typeface.text(Theme.TextSize.card, .semibold)).accessibilityAddTraits(.isHeader)
    }
}

/// The comments that people wrote, with what could not be read.
struct TicketComments: View {
    let discussion: SpaceTickets.Discussion?
    let project: URL
    var isCompact = false
    let retry: () -> Void

    var body: some View {
        let written = discussion?.comments?.items.filter { !$0.system } ?? []
        ForEach(written) { comment in
            CommentView(comment: comment, project: project, isCompact: isCompact)
                .padding(.top, comment.id == written.first?.id ? Theme.Page.firstCommentTop : Theme.Page.commentTop)
        }
        if let comments = discussion?.comments {
            if comments.unreadable > 0 {
                note(CommentTexts.unreadable(comments.unreadable)).padding(.top, Theme.Page.commentTop)
            } else if written.isEmpty, discussion?.problem == nil {
                note(CommentTexts.noComment).padding(.top, Theme.Page.commentTop)
            }
        }
        if let problem = discussion?.problem {
            ReadProblem(problem: problem, retry: retry).padding(.top, Theme.Page.commentTop)
        } else if discussion?.comments == nil {
            note(CommentTexts.reading).padding(.top, Theme.Page.commentTop)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(Typeface.text(Theme.TextSize.body))
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
    }
}

/// Why a part of a page could not be read.
struct ReadProblem: View {
    let problem: GitLabProblem
    /// What it means for what is shown anyway.
    var effect: String?
    let retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Card.spacing) {
            Text(verbatim: GitLabTexts.problem(problem.title))
                .font(Typeface.text(Theme.TextSize.body, .semibold))
                .foregroundStyle(Theme.waiting)
            Text([effect, problem.advice].compactMap(\.self).joined(separator: " "))
                .font(Typeface.text(Theme.TextSize.body))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Button(action: retry) { Label(CommonTexts.tryAgain, systemImage: "arrow.clockwise") }
                .buttonStyle(CardButtonStyle())
        }
    }
}

private struct CommentView: View {
    let comment: Comment
    let project: URL
    /// Without the avatar, and its text under the name.
    let isCompact: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Page.sectionGap) {
            HStack(spacing: isCompact ? Theme.Space.x1 : Theme.Page.commentGap) {
                if isCompact {
                    Text(verbatim: "\(comment.author.name) ·")
                        .font(Typeface.text(Theme.TextSize.label)).foregroundStyle(Theme.muted).lineLimit(1)
                } else {
                    Avatar(people: [comment.author])
                    Text(verbatim: comment.author.name).font(Typeface.text(Theme.Page.text, .semibold)).lineLimit(1)
                }
                Text(comment.createdAt.dayAndTime)
                    .font(Typeface.text(Theme.TextSize.label))
                    .foregroundStyle(Theme.muted)
                    .help(comment.createdAt.longDayAndTime)
                    .lineLimit(1)
                    .layoutPriority(1)
            }
            MarkdownView(text: comment.body, page: project).padding(.leading, isCompact ? 0 : Theme.Page.commentInset)
        }
    }
}

/// A merge request that closes the ticket. A click opens its page.
private struct MergeRequestCard: View {
    let request: MergeRequest
    let open: () -> Void
    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card)
        Button(action: open) {
            HStack(spacing: Theme.Page.cardIconGap) {
                MergeRequestShape()
                    .stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(Theme.done)
                    .frame(width: Theme.Page.cardIcon, height: Theme.Page.cardIcon)
                VStack(alignment: .leading, spacing: Theme.Page.cardLines) {
                    Text(verbatim: "!\(request.iid) · \(request.title)")
                        .font(Typeface.text(Theme.Page.text, .semibold))
                    Text(verbatim: "\(request.sourceBranch) → \(request.targetBranch)")
                        .font(Typeface.text(Theme.TextSize.label))
                        .foregroundStyle(Theme.muted)
                }
                .lineLimit(1)
                .truncationMode(.middle)
                Spacer(minLength: 0)
                Text(request.stateTitle)
                    .font(Typeface.text(Theme.TextSize.label))
                    .padding(.horizontal, Theme.Page.stateInset)
                    .frame(height: Theme.Page.stateHeight)
                    .overlay {
                        RoundedRectangle(cornerRadius: Theme.Tickets.chipRadius).strokeBorder(Theme.border)
                    }
                    .fixedSize()
            }
            .padding(.leading, Theme.Page.cardInset)
            .padding(.trailing, Theme.Page.cardInset)
            .padding(.vertical, Theme.Page.cardPadding)
            .background(isHovered ? Theme.hover : Theme.raised, in: shape)
            .overlay { shape.strokeBorder(Theme.border) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(Text(verbatim: TicketPageTexts.openRequest(request.iid)))
        .accessibilityLabel(
            TicketPageTexts.spokenRequest(
                request.iid, request.title, state: request.stateTitle, from: request.sourceBranch,
                to: request.targetBranch))
    }
}

/// What the ticket is, beside its text, as GitLab has it. The menus prepare a change.
private struct TicketProperties: View {
    let row: TicketList.Row
    let editing: TicketEditing?
    let agents: [SessionItem]
    /// The one that « Ticket + terminal » shows.
    let beside: SessionItem?
    let show: (String) -> Void
    let showBeside: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            title(TicketPageTexts.properties).padding(.bottom, Theme.Page.panelTitleBottom)
            property(GitLabTexts.status, isControl: editing != nil) {
                TicketStatusIcon(group: row.group)
                if let editing {
                    PillMenu(title: row.group.title, name: GitLabTexts.status, isAlwaysWhole: true) {
                        StatusChoices(issue: row.issue, editing: editing)
                    }
                } else {
                    Text(row.group.title)
                }
            }
            if let priority = row.priority {
                property(GitLabTexts.priority) {
                    PriorityIcon(priority: priority)
                    Text(LabelMeaning.priority(priority).title)
                }
            }
            if let type = row.type {
                property(GitLabTexts.type) {
                    Image(systemName: type == .bug ? "ladybug" : "checklist")
                        .foregroundStyle(type == .bug ? Theme.waiting : Theme.muted)
                    Text(LabelMeaning.type(type).title)
                }
            }
            property(GitLabTexts.assignee, isControl: editing != nil) {
                if let editing {
                    assigneeMenu(editing)
                } else {
                    VStack(alignment: .leading, spacing: Theme.Page.valueGap) {
                        if row.issue.assignees.isEmpty { Text(GitLabTexts.nobody) }
                        ForEach(row.issue.assignees) { person($0) }
                    }
                }
            }
            if !row.projects.isEmpty {
                property(GitLabTexts.project) {
                    VStack(alignment: .leading, spacing: Theme.Page.valueGap) {
                        ForEach(row.projects) { project in
                            HStack(spacing: Theme.Page.valueGap) {
                                Image(systemName: "cube").foregroundStyle(Theme.label(project.color))
                                Text(verbatim: LabelRules.shortName(project.name))
                            }
                        }
                    }
                }
            }
            if !row.labels.isEmpty || editing != nil {
                property(GitLabTexts.labels, isControl: editing != nil) {
                    Wrapping(spacing: Theme.Tickets.chipIconGap) {
                        ForEach(row.labels) { label in
                            Tag(text: label.name)
                                .help(label.description ?? label.name)
                        }
                        if let editing { labelMenu(editing) }
                    }
                }
            }
            if let day = row.issue.dueDate {
                property(TicketPageTexts.dueDate) { Text(verbatim: day.writtenDay(.abbreviated)) }
            }
            if !agents.isEmpty { linked }
            if let branch = row.mergeRequest?.sourceBranch { self.branch(branch) }
        }
        .font(Typeface.text(Theme.TextSize.body))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func person(_ person: Person) -> some View {
        HStack(spacing: Theme.Page.valueGap) {
            Avatar(people: [person])
            Text(verbatim: person.name)
        }
    }

    /// It gives the ticket to one person, or to nobody.
    private func assigneeMenu(_ editing: TicketEditing) -> some View {
        let chosen = editing.wanted(row.issue).assignees.map(\.id)
        let assignees = row.issue.assignees
        return VStack(alignment: .leading, spacing: Theme.Page.valueGap) {
            HStack(spacing: Theme.Page.valueGap) {
                Avatar(people: assignees)
                PillMenu(title: assignees.first?.name ?? GitLabTexts.nobody, name: GitLabTexts.assignee) {
                    Toggle(
                        GitLabTexts.nobody,
                        isOn: Binding(get: { chosen.isEmpty }, set: { _ in editing.assign(nil, to: row.issue) }))
                    ForEach(editing.members) { member in
                        Toggle(
                            member.name,
                            isOn: Binding(
                                get: { chosen == [member.id] }, set: { _ in editing.assign(member, to: row.issue) }))
                    }
                }
            }
            ForEach(assignees.dropFirst()) { person($0) }
        }
    }

    private func labelMenu(_ editing: TicketEditing) -> some View {
        let chosen = editing.wanted(row.issue).labels
        let shape = RoundedRectangle(cornerRadius: Theme.Tickets.chipRadius)
        return Menu {
            ForEach(editing.labels, id: \.self) { label in
                Toggle(
                    label,
                    isOn: Binding(get: { chosen.contains(label) }, set: { _ in editing.toggle(label, of: row.issue) }))
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: Theme.TextSize.label, weight: .medium))
                .foregroundStyle(Theme.muted)
                .frame(width: Theme.Page.stateHeight, height: Theme.Page.stateHeight)
                .overlay { shape.strokeBorder(Theme.border) }
                .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(editing.labels.isEmpty)
        .help(TicketPageTexts.changeLabels)
        .accessibilityLabel(TicketPageTexts.changeLabels)
    }

    @ViewBuilder private var linked: some View {
        Theme.border.frame(height: Theme.Bar.line).padding(.vertical, Theme.Page.panelGap)
        title(GitLabTexts.linkedAgents).padding(.bottom, Theme.Page.panelTitleBottom)
        VStack(spacing: Theme.Page.valueGap) {
            ForEach(agents) { agent in
                AgentCard(item: agent) { show(agent.address) }
            }
        }
        if let beside {
            Button {
                showBeside(beside.address)
            } label: {
                Label(TicketPageTexts.ticketAndTerminal, systemImage: Theme.Panel.symbol).frame(maxWidth: .infinity)
            }
            .buttonStyle(CardButtonStyle())
            .help(TicketPageTexts.showBeside(beside.title))
            .padding(.top, Theme.Page.besideTop)
        }
    }

    @ViewBuilder private func branch(_ name: String) -> some View {
        // Under the agents, it is theirs.
        if agents.isEmpty {
            Theme.border.frame(height: Theme.Bar.line).padding(.vertical, Theme.Page.panelGap)
            title(TicketPageTexts.branch).padding(.bottom, Theme.Page.panelTitleBottom)
        } else {
            Spacer().frame(height: Theme.Page.panelGap)
        }
        HStack(alignment: .firstTextBaseline, spacing: Theme.Bar.branchGap) {
            BranchShape()
                .stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                .frame(width: Theme.Bar.branchIcon, height: Theme.Bar.branchIcon)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
                .accessibilityHidden(true)
            Text(verbatim: name)
                .font(Typeface.code(Theme.TextSize.label))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .foregroundStyle(Theme.muted)
    }

    private func title(_ text: String) -> some View { PanelTitle(text: text) }

    private func property(
        _ name: String, isControl: Bool = false, @ViewBuilder value: () -> some View
    ) -> some View {
        PanelProperty(name: name, isControl: isControl, value: value)
    }
}

/// The title of a part of the panel beside a page.
struct PanelTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Typeface.text(Theme.TextSize.label, .semibold))
            .foregroundStyle(Theme.muted)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A line of that panel. Read as one by VoiceOver, unless it holds a control.
struct PanelProperty<Value: View>: View {
    let name: String
    var isControl = false
    @ViewBuilder let value: Value

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Text(name)
                .font(Typeface.text(Theme.TextSize.label))
                .foregroundStyle(Theme.muted)
                .frame(width: Theme.Page.panelLabel, height: Theme.Page.stateHeight, alignment: .leading)
            HStack(spacing: Theme.Page.valueGap) { value }
                .frame(minHeight: Theme.Page.stateHeight)
        }
        .frame(minHeight: Theme.Page.panelRow)
        .accessibilityElement(children: isControl ? .contain : .combine)
    }
}

/// The value of a property with its menu.
private struct PillMenu<Items: View>: View {
    let title: String
    let name: String
    /// Grows with its title. Otherwise a long title is cut.
    var isAlwaysWhole = false
    @ViewBuilder let items: Items

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.button)
        Menu {
            items
        } label: {
            HStack(spacing: Theme.Space.x1) {
                Text(verbatim: title).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .font(.system(size: Theme.TextSize.secondary, weight: .semibold))
            }
            .padding(.leading, Theme.Page.menuInset)
            .padding(.trailing, Theme.Page.menuTrailing)
            .frame(minWidth: Theme.Page.menuWidth, maxWidth: isAlwaysWhole ? nil : Theme.Page.menuWidth)
            .frame(height: Theme.Page.menuHeight)
            .background(Theme.hover, in: shape)
            .overlay { shape.strokeBorder(Theme.edge) }
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(title)
        .accessibilityLabel(name)
        .accessibilityValue(title)
    }
}

/// An agent that is on the ticket. A click shows it.
struct AgentCard: View {
    let item: SessionItem
    let open: () -> Void
    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card)
        Button(action: open) {
            HStack(spacing: Theme.Page.agentGap) {
                AgentLogo(program: item.agent, isSelected: false)
                Text(verbatim: item.program ?? item.title).lineLimit(1)
                Spacer(minLength: 0)
                if let status = item.status { StatusIcon(status: status) }
            }
            .padding(.horizontal, Theme.Page.agentInset)
            .frame(height: Theme.Page.agentHeight)
            .background(isHovered ? Theme.hover : Theme.raised, in: shape)
            .overlay { shape.strokeBorder(Theme.border) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(item.title)
        .accessibilityLabel(item.spoken)
    }
}

/// Views side by side, on as many lines as they need.
struct Wrapping: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(of: subviews, in: proposal.width ?? .infinity)
        return frames.reduce(.zero) { CGSize(width: max($0.width, $1.maxX), height: max($0.height, $1.maxY)) }
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames(of: subviews, in: bounds.width)) {
            let place = CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY)
            view.place(at: place, proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(of subviews: Subviews, in width: CGFloat) -> [CGRect] {
        var next = CGPoint.zero
        var lineHeight: CGFloat = 0
        return subviews.map { view in
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if next.x > 0, next.x + size.width > width {
                next = CGPoint(x: 0, y: next.y + lineHeight + spacing)
                lineHeight = 0
            }
            let frame = CGRect(origin: next, size: size)
            next.x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
            return frame
        }
    }
}

// MARK: Title bar

/// Where the open ticket is, in place of the title of the tickets.
struct TicketPageTitle: View {
    let row: TicketList.Row
    /// What the back button goes to.
    let behind: String
    let width: CGFloat
    let back: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Page.backRadius)
        HStack(spacing: Theme.Bar.titleGap) {
            Button(action: back) {
                HStack(spacing: Theme.Page.backGap) {
                    Image(systemName: "arrow.left")
                    Text(verbatim: behind).monospacedDigit()
                }
                .foregroundStyle(Theme.muted)
                .padding(.horizontal, Theme.Page.backInset)
                .frame(height: Theme.Page.backHeight)
                .background(Theme.raised, in: shape)
                .overlay { shape.strokeBorder(Theme.border) }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .fixedSize()
            .help(TicketPageTexts.backWithShortcut)
            .accessibilityLabel(GitLabTexts.back(to: behind))
            separator
            if let project = row.projects.first {
                Text(verbatim: LabelRules.shortName(project.name)).foregroundStyle(Theme.muted)
                separator
            }
            Text(verbatim: "#\(row.issue.iid)").monospacedDigit().fixedSize()
        }
        .font(Typeface.text(Theme.TextSize.body, .medium))
        .foregroundStyle(Theme.text)
        .lineLimit(1)
        .frame(maxWidth: width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, Theme.Bar.titleInset)
        // Else macOS gives the label of the button to the texts beside it.
        .accessibilityElement(children: .contain)
    }

    private var separator: some View {
        Text(verbatim: "/").foregroundStyle(Theme.muted).accessibilityHidden(true)
    }
}

/// What can be copied of a ticket or of a merge request.
enum TicketCopy: CaseIterable {
    case link, number

    var title: String {
        switch self {
        case .link: TicketPageTexts.copyLink
        case .number: TicketPageTexts.copyNumber
        }
    }

}

/// What can be done with a ticket or a merge request without changing it.
struct TicketActions: View {
    /// Its address, and its number as GitLab writes it.
    let address: URL
    let number: String
    let openPage: (URL) -> Void
    let copy: (String) -> Void

    var body: some View {
        HStack(spacing: Theme.Page.valueGap) {
            if address.isWebPage {
                Button {
                    openPage(address)
                } label: {
                    symbol("arrow.up.right.square")
                }
                .buttonStyle(.plain)
                .help(GitLabTexts.openInGitLab)
                .accessibilityLabel(GitLabTexts.openInGitLab)
            }
            Menu {
                ForEach(TicketCopy.allCases, id: \.self) { choice in
                    Button(choice.title) { take(choice) }
                }
            } label: {
                symbol("square.on.square")
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .help(TicketPageTexts.copy)
            .accessibilityLabel(TicketPageTexts.copy)
        }
        .font(Typeface.text(Theme.TextSize.body, .medium))
        .foregroundStyle(Theme.text)
        .fixedSize()
    }

    /// Without words: macOS hides an item that is too wide for one moment, while the window gets smaller.
    private func symbol(_ name: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Page.backRadius)
        return Image(systemName: name)
            .frame(width: Theme.Page.actionWidth, height: Theme.Page.backHeight)
            .background(Theme.raised, in: shape)
            .overlay { shape.strokeBorder(Theme.border) }
            .contentShape(.rect)
    }

    func take(_ choice: TicketCopy) {
        switch choice {
        case .link: copy(address.absoluteString)
        case .number: copy(number)
        }
    }
}

// MARK: Keys and scrolling

/// The text of a page, which the keys scroll. Esc goes back.
struct PageColumn<Content: View>: View {
    let top: CGFloat
    var margin = Theme.Page.margin
    let takesKeys: Bool
    /// The list of the sidebar keeps the keys and its arrows when it has them: see `PageKeys`.
    var leavesList = false
    /// What the content takes at least, with its margins, so that a spacer can push its end down.
    var minHeight: CGFloat?
    /// For a text that grows at its end: the page opens there and stays there, until the user scrolls up.
    var followsEnd = false
    let back: () -> Void
    @ViewBuilder let content: Content
    @State private var scroll = PageScroll()

    var body: some View {
        @Bindable var scroll = scroll
        ScrollView {
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, margin)
                .padding(.top, top)
                .padding(.bottom, Theme.Page.bottom)
                .frame(minHeight: minHeight, alignment: .top)
                .environment(scroll)
        }
        .scrollPosition($scroll.position)
        .onScrollGeometryChange(for: PageScroll.Place.self) {
            PageScroll.Place(
                offset: $0.contentOffset.y + $0.contentInsets.top,
                height: $0.containerSize.height - $0.contentInsets.top - $0.contentInsets.bottom,
                content: $0.contentSize.height)
        } action: { _, place in
            // Not to the edge: in a real window, the page then stayed at the end that it had before.
            if let offset = scroll.move(to: place, followsEnd: followsEnd) { scroll.goAfterLayout(to: offset) }
        }
        .background {
            if takesKeys {
                PageKeys(leavesList: leavesList) { key in
                    if key == .back { back() } else { scroll.press(key) }
                }
            }
        }
    }
}

/// What a key does on the page.
enum PageKey: Equatable {
    case back, lineUp, lineDown, pageUp, pageDown, top, bottom

    init?(_ event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if event.charactersIgnoringModifiers == " ", modifiers.isSubset(of: .shift) {
            self = modifiers.isEmpty ? .pageDown : .pageUp
            return
        }
        // With these, the key belongs to a menu, or extends a selection.
        guard modifiers.isEmpty else { return nil }
        switch event.specialKey {
        case .upArrow: self = .lineUp
        case .downArrow: self = .lineDown
        case .pageUp: self = .pageUp
        case .pageDown: self = .pageDown
        case .home: self = .top
        case .end: self = .bottom
        default:
            guard event.charactersIgnoringModifiers == "\u{1b}" else { return nil }
            self = .back
        }
    }
}

/// The place of the page, which the keys move.
@MainActor
@Observable
final class PageScroll {
    struct Place: Equatable {
        var offset: CGFloat = 0
        /// What is in sight, and all there is.
        var height: CGFloat = 0
        var content: CGFloat = 0

        /// The offset at the end.
        var end: CGFloat { max(content - height, 0) }
    }

    var position = ScrollPosition()
    @ObservationIgnored var place = Place()
    /// The reader is at the end. A new page is.
    @ObservationIgnored private(set) var isAtEnd = true
    @ObservationIgnored private var isAddingAbove = false
    /// Where to go once the layout is over.
    @ObservationIgnored private var next: CGFloat?

    /// Something is about to be added above: what is in sight stays there.
    func addAbove() { isAddingAbove = true }

    /// The page was scrolled, or what it holds changed. Gives the offset to go to, if any.
    func move(to new: Place, followsEnd: Bool) -> CGFloat? {
        let old = place
        place = new
        // What grows under the reader leaves the offset as it is: only a move up leaves the end.
        if new.offset >= new.end - 1 { isAtEnd = true } else if new.offset < old.offset - 0.5 { isAtEnd = false }
        guard new.content != old.content || new.height != old.height else { return nil }
        if isAddingAbove, new.content > old.content {
            (isAddingAbove, isAtEnd) = (false, false)
            return old.offset + new.content - old.content
        }
        return followsEnd && isAtEnd ? new.end : nil
    }

    /// Goes once, to the last offset asked for. A window that jumps to another size can give the page two heights in one
    /// layout. Two requests in that layout freeze the app: SwiftUI goes from one to the other and back, forever.
    func goAfterLayout(to offset: CGFloat) {
        let isAsked = next != nil
        next = offset
        guard !isAsked else { return }
        Task {
            if let next { position.scrollTo(y: next) }
            next = nil
        }
    }

    func press(_ key: PageKey) {
        if let offset = offset(after: key) { position.scrollTo(y: offset) }
    }

    /// Nil for a key that does not scroll.
    func offset(after key: PageKey) -> CGFloat? {
        let step = Theme.Page.arrowStep
        // A line stays in sight from one screen to the next.
        let screen = max(place.height - step, step)
        let end = max(place.content - place.height, 0)
        let offset: CGFloat? =
            switch key {
            case .back: nil
            case .lineUp: place.offset - step
            case .lineDown: place.offset + step
            case .pageUp: place.offset - screen
            case .pageDown: place.offset + screen
            case .top: 0
            case .bottom: end
            }
        return offset.map { min(max($0, 0), end) }
    }
}

/// Gives the keys of the window to the page, as `BoardKeys` does for the board. A selected text takes the focus and
/// keeps its keys to itself, so Esc and the scrolling are watched for in the whole window. A text that is being
/// written keeps them all, and Esc leaves it for the page.
struct PageKeys: NSViewRepresentable {
    /// For a page beside the list of the sidebar, when its rows open pages: the list keeps the keys if it has them, and
    /// ↑ and ↓ go from row to row. The other keys are still for the page.
    var leavesList = false
    /// For a page of fields and boxes: Space, the arrows and the others are for them.
    var takesOnlyBack = false
    let press: (PageKey) -> Void

    final class Catcher: NSView {
        var press: (PageKey) -> Void = { _ in }
        var leavesList = false
        var takesOnlyBack = false
        private var monitor: Any?
        private var isListTaken: Bool { leavesList && window?.firstResponder is NSTableView }

        override var acceptsFirstResponder: Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                let isTaken = MainActor.assumeIsolated {
                    guard let self, event.window === self.window else { return false }
                    return self.take(event)
                }
                return isTaken ? nil : event
            }
            // SwiftUI is still putting the window together.
            DispatchQueue.main.async { [weak self] in
                guard let self, let window, !isListTaken else { return }
                window.giveKeyboard(to: self)
            }
        }

        override func keyDown(with event: NSEvent) {
            if !take(event) { super.keyDown(with: event) }
        }

        private func take(_ event: NSEvent) -> Bool {
            if let field = window?.firstResponder as? NSTextView, field.isEditable {
                // While an input method composes, Esc is for it.
                guard PageKey(event) == .back, !field.hasMarkedText() else { return false }
                window?.makeFirstResponder(self)
                return true
            }
            guard let key = PageKey(event), key == .back || !takesOnlyBack,
                !(isListTaken && (key == .lineUp || key == .lineDown))
            else { return false }
            press(key)
            return true
        }
    }

    func makeNSView(context: Context) -> Catcher {
        let view = Catcher()
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: Catcher, context: Context) {
        (view.press, view.leavesList, view.takesOnlyBack) = (press, leavesList, takesOnlyBack)
    }
}
