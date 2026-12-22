import AppKit
import GitLab
import SwiftUI

/// Everything needed to start working on a ticket, read-only: nothing here changes GitLab.
struct TicketPage: View {
    let row: TicketList.Row
    let ticket: SpaceTickets.OpenTicket
    /// The web address of the project.
    let project: URL
    /// The agents of the space that are on this ticket.
    let agents: [SessionItem]
    /// False while something else in the window has the keyboard, such as the space selector.
    let takesKeys: Bool
    let openPage: (URL) -> Void
    let show: (String) -> Void
    let retry: () -> Void
    let back: () -> Void
    @State private var scroll = PageScroll()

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
        @Bindable var scroll = scroll
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                Text(verbatim: issue.title)
                    .font(Typeface.text(Theme.TextSize.page, .semibold))
                    .tracking(Theme.Page.titleTracking)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if isNarrow { properties.padding(.top, Theme.Page.sectionTop) }
                if let description = issue.description, !description.isEmpty {
                    MarkdownView(text: description, page: project).padding(.top, Theme.Page.textTop)
                }
                development
                Theme.border.frame(height: Theme.Bar.line).padding(.top, Theme.Page.lineTop)
                activity
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Page.margin)
            .padding(.top, Theme.Page.top)
            .padding(.bottom, Theme.Page.bottom)
        }
        .scrollPosition($scroll.position)
        .onScrollGeometryChange(for: PageScroll.Place.self) {
            PageScroll.Place(
                offset: $0.contentOffset.y + $0.contentInsets.top,
                height: $0.containerSize.height - $0.contentInsets.top - $0.contentInsets.bottom,
                content: $0.contentSize.height)
        } action: { _, place in
            scroll.place = place
        }
        .background {
            if takesKeys {
                PageKeys { key in
                    if key == .back { back() } else { scroll.press(key) }
                }
            }
        }
    }

    private var properties: TicketProperties { TicketProperties(row: row, agents: agents, show: show) }

    /// The epic and the milestone, when there is one.
    @ViewBuilder private var header: some View {
        let names = [issue.epic?.title, issue.milestone?.title].compactMap(\.self)
        if !names.isEmpty {
            HStack(spacing: Theme.Page.headerGap) {
                HStack(spacing: Theme.Page.headerIconGap) {
                    Image(systemName: "target").accessibilityHidden(true)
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
            heading("Développement").padding(.top, Theme.Page.sectionTop)
            VStack(spacing: Theme.Page.sectionGap) {
                ForEach(row.mergeRequests) { request in
                    MergeRequestCard(request: request) {
                        if request.webUrl.isWebPage { openPage(request.webUrl) }
                    }
                }
            }
            .padding(.top, Theme.Page.sectionGap)
        }
    }

    /// The comments that people wrote, with what could not be read.
    @ViewBuilder private var activity: some View {
        heading("Activité").padding(.top, Theme.Page.activityTop)
        let written = ticket.comments?.items.filter { !$0.system } ?? []
        ForEach(written) { comment in
            CommentView(comment: comment, project: project)
                .padding(.top, comment.id == written.first?.id ? Theme.Page.firstCommentTop : Theme.Page.commentTop)
        }
        if let comments = ticket.comments {
            if comments.unreadable > 0 {
                note(
                    comments.unreadable == 1
                        ? "1 commentaire n’a pas pu être lu."
                        : "\(comments.unreadable) commentaires n’ont pas pu être lus."
                )
                .padding(.top, Theme.Page.commentTop)
            } else if written.isEmpty, ticket.problem == nil {
                note("Aucun commentaire.").padding(.top, Theme.Page.commentTop)
            }
        }
        if let problem = ticket.problem {
            VStack(alignment: .leading, spacing: Theme.Card.spacing) {
                Text(verbatim: "GitLab · \(problem.title)")
                    .font(Typeface.text(Theme.TextSize.body, .semibold))
                    .foregroundStyle(Theme.waiting)
                note(problem.advice)
                Button(action: retry) { Label("Réessayer", systemImage: "arrow.clockwise") }
                    .buttonStyle(CardButtonStyle())
            }
            .padding(.top, Theme.Page.commentTop)
        } else if ticket.comments == nil {
            note("Lecture des commentaires…").padding(.top, Theme.Page.commentTop)
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(Typeface.text(Theme.TextSize.card, .semibold)).accessibilityAddTraits(.isHeader)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(Typeface.text(Theme.TextSize.body))
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
    }
}

private struct CommentView: View {
    let comment: Comment
    let project: URL

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Page.sectionGap) {
            HStack(spacing: Theme.Page.commentGap) {
                Avatar(people: [comment.author])
                Text(verbatim: comment.author.name).font(Typeface.text(Theme.Page.text, .semibold)).lineLimit(1)
                Text(comment.createdAt.dayAndTime)
                    .font(Typeface.text(Theme.TextSize.label))
                    .foregroundStyle(Theme.muted)
                    .help(comment.createdAt.longDayAndTime)
                    .lineLimit(1)
                    .layoutPriority(1)
            }
            MarkdownView(text: comment.body, page: project).padding(.leading, Theme.Page.commentInset)
        }
    }
}

/// A merge request that closes the ticket. Until Pavonis has a page for it (#77), a click opens it on GitLab.
private struct MergeRequestCard: View {
    let request: MergeRequest
    let open: () -> Void
    @State private var isHovered = false

    private var state: String {
        if request.state == "merged" { "Fusionnée" } else { request.draft == true ? "Brouillon" : "Ouverte" }
    }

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
                Text(state)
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
        .help("Ouvrir !\(request.iid) dans GitLab")
        .accessibilityLabel(
            "Merge request \(request.iid), \(request.title), \(state), de \(request.sourceBranch) "
                + "vers \(request.targetBranch)")
    }
}

/// What the ticket is, beside its text. No control: nothing here changes GitLab.
private struct TicketProperties: View {
    let row: TicketList.Row
    let agents: [SessionItem]
    let show: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            title("Propriétés").padding(.bottom, Theme.Page.panelTitleBottom)
            property("Statut") {
                TicketStatusIcon(group: row.group)
                Text(row.group.title)
            }
            if let priority = row.priority {
                property("Priorité") {
                    PriorityIcon(priority: priority)
                    Text(LabelMeaning.priority(priority).title)
                }
            }
            if let type = row.type {
                property("Type") {
                    Image(systemName: type == .bug ? "ladybug" : "checklist")
                        .foregroundStyle(type == .bug ? Theme.waiting : Theme.muted)
                    Text(LabelMeaning.type(type).title)
                }
            }
            property("Assigné à") {
                VStack(alignment: .leading, spacing: Theme.Page.valueGap) {
                    if row.issue.assignees.isEmpty { Text("Personne") }
                    ForEach(row.issue.assignees) { person in
                        HStack(spacing: Theme.Page.valueGap) {
                            Avatar(people: [person])
                            Text(verbatim: person.name)
                        }
                    }
                }
            }
            if !row.projects.isEmpty {
                property("Projet") {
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
            if !row.labels.isEmpty {
                property("Labels") {
                    Wrapping(spacing: Theme.Tickets.chipIconGap) {
                        ForEach(row.labels) { label in
                            Text(verbatim: label.name)
                                .font(Typeface.text(Theme.TextSize.label))
                                .lineLimit(1)
                                .padding(.horizontal, Theme.Page.stateInset)
                                .frame(height: Theme.Page.stateHeight)
                                .background(Theme.raised, in: .rect(cornerRadius: Theme.Tickets.chipRadius))
                                .overlay {
                                    RoundedRectangle(cornerRadius: Theme.Tickets.chipRadius)
                                        .strokeBorder(Theme.border)
                                }
                                .help(label.description ?? label.name)
                        }
                    }
                }
            }
            if let day = row.issue.dueDate {
                property("Échéance") { Text(verbatim: Self.written(day)) }
            }
            if !agents.isEmpty { linked }
            if let branch = row.mergeRequest?.sourceBranch { self.branch(branch) }
        }
        .font(Typeface.text(Theme.TextSize.body))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var linked: some View {
        Theme.border.frame(height: Theme.Bar.line).padding(.vertical, Theme.Page.panelGap)
        title("Agents liés").padding(.bottom, Theme.Page.panelTitleBottom)
        VStack(spacing: Theme.Page.valueGap) {
            ForEach(agents) { agent in
                AgentCard(item: agent) { show(agent.address) }
            }
        }
    }

    @ViewBuilder private func branch(_ name: String) -> some View {
        // Under the agents, it is theirs.
        if agents.isEmpty {
            Theme.border.frame(height: Theme.Bar.line).padding(.vertical, Theme.Page.panelGap)
            title("Branche").padding(.bottom, Theme.Page.panelTitleBottom)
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

    private func title(_ text: String) -> some View {
        Text(text)
            .font(Typeface.text(Theme.TextSize.label, .semibold))
            .foregroundStyle(Theme.muted)
            .accessibilityAddTraits(.isHeader)
    }

    private func property(_ name: String, @ViewBuilder value: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Text(name)
                .font(Typeface.text(Theme.TextSize.label))
                .foregroundStyle(Theme.muted)
                .frame(width: Theme.Page.panelLabel, height: Theme.Page.stateHeight, alignment: .leading)
            HStack(spacing: Theme.Page.valueGap) { value() }
                .frame(minHeight: Theme.Page.stateHeight)
        }
        .frame(minHeight: Theme.Page.panelRow)
        .accessibilityElement(children: .combine)
    }

    /// "18 déc.", with the year when it is another one. GitLab gives a day without a time zone.
    private static func written(_ day: String) -> String {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
            let date = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        else { return day }
        let french = Date.FormatStyle(locale: Locale(identifier: "fr_FR")).day().month(.abbreviated)
        let isThisYear = Calendar.current.isDate(date, equalTo: .now, toGranularity: .year)
        return date.formatted(isThisYear ? french : french.year())
    }
}

/// An agent that is on the ticket. A click shows it.
private struct AgentCard: View {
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
private struct Wrapping: Layout {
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
    /// The ticket that the back button goes to. Nil for the tickets.
    let behind: Int?
    let width: CGFloat
    let back: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Page.backRadius)
        let target = behind.map { "#\($0)" } ?? "Tickets"
        HStack(spacing: Theme.Bar.titleGap) {
            Button(action: back) {
                HStack(spacing: Theme.Page.backGap) {
                    Image(systemName: "arrow.left")
                    Text(verbatim: target).monospacedDigit()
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
            .help("Retour (Échap)")
            .accessibilityLabel("Retour : \(target)")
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

/// What can be copied of a ticket.
enum TicketCopy: CaseIterable {
    case link, number

    var title: String {
        switch self {
        case .link: "Copier le lien"
        case .number: "Copier le numéro"
        }
    }

    func text(of issue: Issue) -> String {
        switch self {
        case .link: issue.webUrl.absoluteString
        case .number: "#\(issue.iid)"
        }
    }
}

/// What can be done with a ticket without changing it.
struct TicketActions: View {
    let issue: Issue
    let openPage: (URL) -> Void
    let copy: (String) -> Void

    var body: some View {
        HStack(spacing: Theme.Page.valueGap) {
            if let page = issue.page {
                Button {
                    openPage(page)
                } label: {
                    symbol("arrow.up.right.square")
                }
                .buttonStyle(.plain)
                .help("Ouvrir dans GitLab")
                .accessibilityLabel("Ouvrir dans GitLab")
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
            .help("Copier")
            .accessibilityLabel("Copier")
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

    func take(_ choice: TicketCopy) { copy(choice.text(of: issue)) }
}

// MARK: Keys and scrolling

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
    }

    var position = ScrollPosition()
    @ObservationIgnored var place = Place()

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
/// keeps its keys to itself, so Esc and the scrolling are watched for in the whole window.
struct PageKeys: NSViewRepresentable {
    let press: (PageKey) -> Void

    final class Catcher: NSView {
        var press: (PageKey) -> Void = { _ in }
        private var monitor: Any?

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
                guard let self, let window else { return }
                window.makeFirstResponder(self)
            }
        }

        override func keyDown(with event: NSEvent) {
            if !take(event) { super.keyDown(with: event) }
        }

        private func take(_ event: NSEvent) -> Bool {
            guard let key = PageKey(event) else { return false }
            press(key)
            return true
        }
    }

    func makeNSView(context: Context) -> Catcher {
        let view = Catcher()
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: Catcher, context: Context) { view.press = press }
}
