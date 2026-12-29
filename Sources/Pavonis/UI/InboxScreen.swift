import AppKit
import GitLab
import HerdrCore
import SwiftUI

/// What other people expect from the user: the list, and beside it what the chosen entry says, with the agents of its
/// ticket.
struct InboxScreen: View {
    let model: AppModel
    let space: Space
    let entry: SpaceTickets.Entry
    let entries: [InboxEntry]
    /// False while something else in the window has the keyboard, such as an open page.
    let takesKeys: Bool
    let openPage: (URL) -> Void

    var body: some View {
        if entries.isEmpty {
            FileMessage(text: InboxTexts.nothingWaits)
        } else {
            GeometryReader { area in
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        if let problem = entry.tickets?.inboxProblem {
                            ReadProblem(problem: problem, effect: InboxTexts.mayBeIncomplete) {
                                model.tickets.read(space.id)
                            }
                            .padding([.horizontal, .top], Theme.Inbox.margin + Theme.Inbox.rowInset)
                        }
                        list
                    }
                    .frame(width: min(Theme.Inbox.list, area.size.width / 2))
                    Theme.border.frame(width: Theme.Bar.line)
                    if let shown = entry.shownInboxEntry { detail(of: shown) }
                }
            }
            // Under the line. A scroll view that touches the title bar would draw its text behind the title.
            .padding(.top, Theme.Bar.line)
        }
    }

    private var list: some View {
        let shown = entry.shownInboxEntry?.id
        let choose = { (id: String) in model.tickets.chooseInboxEntry(id, in: space.id) }
        // The list also gives back the selection that it was handed, which is no choice of the user.
        let selection = Binding(get: { shown }, set: { if let id = $0, id != shown { choose(id) } })
        return List(selection: selection) {
            ForEach(entries) { item in
                InboxRow(item: item, isRead: entry.isRead(item), isSelected: item.id == shown)
                    // The one shown by default is selected already: the list says nothing of a click on it.
                    .background { if takesKeys { RowClicks { choose(item.id) } } }
                    .accessibilityAction { open(item.id) }
                    .listRowInsets(
                        EdgeInsets(
                            top: Theme.Inbox.rowGap / 2, leading: Theme.Inbox.margin - Theme.Tickets.cellLeading,
                            bottom: Theme.Inbox.rowGap / 2, trailing: Theme.Inbox.margin - Theme.Tickets.cellTrailing)
                    )
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        // The first row is as far from the line as from the sides.
        .padding(.top, Theme.Inbox.margin - Theme.Inbox.rowGap)
        .environment(\.defaultMinListRowHeight, 0)
        .scrollContentBackground(.hidden)
        // A double click, and Return.
        .contextMenu(forSelectionType: String.self) { ids in
            if let item = entries.first(where: { ids.contains($0.id) }) { menu(of: item) }
        } primaryAction: { ids in
            if let id = ids.first { open(id) }
        }
        .background { if takesKeys { ListFocus() } }
    }

    @ViewBuilder private func menu(of item: InboxEntry) -> some View {
        let isRead = entry.isRead(item)
        Button(isRead ? InboxTexts.markAsUnread : InboxTexts.markAsRead) {
            model.tickets.markInbox([item.id], read: !isRead, in: space.id)
        }
        Button(InboxTexts.markAllAsRead) { model.tickets.markAllInboxRead(in: space.id) }
            .disabled(entry.unread == 0)
        if let page = item.page, page.isWebPage { Button(GitLabTexts.openInGitLab) { openPage(page) } }
    }

    private func open(_ id: String) {
        if let page = model.tickets.openInboxEntry(id, in: space.id) { openPage(page) }
    }

    private func detail(of item: InboxEntry) -> some View {
        let ticket: TicketList.Row? = if case .ticket(let iid) = item.place { entry.list?.row(iid) } else { nil }
        return InboxDetail(
            item: item, ticket: ticket?.issue, agents: ticket.map { model.agents(on: $0.issue.iid) } ?? [],
            project: entry.list?.projectPage ?? item.page ?? URL(filePath: "/"),
            open: { open(item.id) }, answer: { model.answer($0) }, show: { model.show(session: $0) }
        )
        .modifier(PageLinks(tickets: model.tickets, space: space.id, openPage: openPage))
        // Each entry is read from its top.
        .id(item.id)
    }
}

private struct InboxRow: View {
    let item: InboxEntry
    let isRead: Bool
    let isSelected: Bool
    @State private var isHovered = false

    var body: some View {
        let place = [item.reference, item.title].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · ")
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Inbox.avatarGap) {
                Avatar(people: [item.person].compactMap(\.self))
                Text(verbatim: item.sender).lineLimit(1)
                Spacer(minLength: 0)
                // The ages move by themselves, only while the list is there.
                TimelineView(.periodic(from: .now, by: 30)) { time in
                    Text(verbatim: Elapsed(since: item.date, at: time.date).short)
                        .font(Typeface.text(Theme.TextSize.label))
                        .foregroundStyle(Theme.muted)
                        .fixedSize()
                }
                if !isRead { Circle().fill(Theme.done).frame(width: Theme.Inbox.dot, height: Theme.Inbox.dot) }
            }
            .frame(height: Theme.Inbox.authorLine)
            Text(verbatim: item.headline)
                .font(Typeface.text(Theme.TextSize.body, .medium))
                .lineLimit(1)
                .frame(height: Theme.Inbox.titleLine)
                .padding(.top, Theme.Inbox.titleTop)
            Text(verbatim: place)
                .font(Typeface.text(Theme.TextSize.secondary))
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .frame(height: Theme.Inbox.referenceLine)
                .padding(.top, Theme.Inbox.referenceTop)
        }
        .padding(Theme.Inbox.rowInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SystemHighlightRemover())
        .background { RowBackground(isSelected: isSelected, isHovered: isHovered) }
        .onHover { isHovered = $0 }
        .contentShape(.rect)
        .help("\(item.headline)\n\(place)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(place))
    }

    private func spoken(_ place: String) -> String {
        let words = [item.senderName, item.headline, place, Elapsed(since: item.date, at: .now).ago]
        return ((isRead ? [] : [InboxTexts.unread]) + words).joined(separator: ", ")
    }
}

/// Says when its row is clicked, and leaves the click to the list.
private struct RowClicks: NSViewRepresentable {
    let clicked: () -> Void

    final class Watcher: NSView {
        var clicked: () -> Void = {}
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                MainActor.assumeIsolated {
                    // With Control, it is a right click.
                    guard let self, event.window === self.window, !event.modifierFlags.contains(.control),
                        self.visibleRect.contains(self.convert(event.locationInWindow, from: nil))
                    else { return }
                    self.clicked()
                }
                return event
            }
        }
    }

    func makeNSView(context: Context) -> Watcher {
        let view = Watcher()
        view.clicked = clicked
        return view
    }

    func updateNSView(_ view: Watcher, context: Context) { view.clicked = clicked }
}

/// What an entry says, then the agents on its ticket and the way to what it is about.
private struct InboxDetail: View {
    let item: InboxEntry
    /// Nil when the entry does not lead to a ticket.
    let ticket: Issue?
    let agents: [SessionItem]
    /// The web address of the project.
    let project: URL
    let open: () -> Void
    let answer: (String) -> Void
    let show: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                Text(verbatim: item.title.isEmpty ? item.headline : item.title)
                    .font(Typeface.text(Theme.Inbox.title, .semibold))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Theme.border.frame(height: Theme.Bar.line).padding(.top, Theme.Inbox.lineTop)
                author.padding(.top, Theme.Inbox.authorTop)
                text.padding(.top, Theme.Inbox.textTop)
                if !agents.isEmpty {
                    VStack(spacing: Theme.Inbox.cardGap) {
                        ForEach(agents) { agent in
                            InboxAgentCard(item: agent, answer: answer, show: show)
                        }
                    }
                    .padding(.top, Theme.Inbox.cardTop)
                }
                way.padding(.top, Theme.Inbox.buttonTop)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Page.margin)
            .padding(.top, Theme.Inbox.top)
            .padding(.bottom, Theme.Page.bottom)
        }
    }

    /// « #1842 / Paiements ».
    @ViewBuilder private var header: some View {
        if let reference = item.reference {
            let goal = ticket.flatMap { $0.epic?.title ?? $0.milestone?.title }
            HStack(spacing: Theme.Inbox.headerGap) {
                HStack(spacing: Theme.Page.headerIconGap) {
                    Group {
                        if reference.hasPrefix("!") {
                            MergeRequestShape()
                                .stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                                .frame(width: Theme.Page.cardIcon, height: Theme.Page.cardIcon)
                        } else {
                            Image(systemName: "square.on.square")
                        }
                    }
                    .accessibilityHidden(true)
                    Text(verbatim: reference).monospacedDigit().fixedSize()
                }
                if let goal {
                    Text(verbatim: "/").accessibilityHidden(true)
                    Text(verbatim: goal)
                }
            }
            .font(Typeface.text(Theme.Page.text))
            .foregroundStyle(Theme.muted)
            .lineLimit(1)
            .padding(.bottom, Theme.Inbox.subjectTop)
        }
    }

    private var author: some View {
        HStack(spacing: Theme.Page.commentGap) {
            Avatar(people: [item.person].compactMap(\.self))
            Text(verbatim: item.sender).font(Typeface.text(Theme.Page.text, .medium)).lineLimit(1)
                .help(item.senderName)
            Text(item.date.dayAndTime)
                .font(Typeface.text(Theme.TextSize.label))
                .foregroundStyle(Theme.muted)
                .help(item.date.longDayAndTime)
                .lineLimit(1)
                .layoutPriority(1)
        }
    }

    @ViewBuilder private var text: some View {
        if let body = item.body {
            MarkdownView(text: body, page: project)
        } else {
            Text(item.sentence)
                .font(Typeface.text(Theme.Page.text))
                .foregroundStyle(Theme.muted)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var way: some View {
        switch item.place {
        case .ticket: button(InboxTexts.viewTicket, "square.on.square")
        case .request: button(InboxTexts.viewRequest, "arrow.triangle.merge")
        case .elsewhere:
            if item.page?.isWebPage == true { button(GitLabTexts.openInGitLab, "arrow.up.right.square") }
        }
    }

    private func button(_ title: String, _ symbol: String) -> some View {
        Button(action: open) { Label(title, systemImage: symbol) }.buttonStyle(CardButtonStyle())
    }
}

/// An agent on the ticket, with its question when it waits.
private struct InboxAgentCard: View {
    let item: SessionItem
    let answer: (String) -> Void
    let show: (String) -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card)
        let isWaiting = item.status == .waiting
        VStack(alignment: .leading, spacing: Theme.Inbox.cardSpacing) {
            // In a narrow page, the status goes under the program, so that nothing is cut.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Space.x3) {
                    program
                    Spacer(minLength: 0)
                    pill
                }
                VStack(alignment: .leading, spacing: Theme.Space.x2) {
                    program
                    pill
                }
            }
            if isWaiting {
                Text(verbatim: item.question ?? ActivityTexts.questionIsInTerminal)
                    .foregroundStyle(item.question == nil ? Theme.muted : Theme.text)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                if isWaiting { answer(item.address) } else { show(item.address) }
            } label: {
                Label(
                    isWaiting ? InboxTexts.answerAgent : InboxTexts.viewAgent,
                    systemImage: isWaiting ? "text.bubble" : "apple.terminal")
            }
            .buttonStyle(CardButtonStyle(isMain: isWaiting))
        }
        .padding(Theme.Inbox.cardInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.raised, in: shape)
        .overlay { shape.strokeBorder(Theme.border) }
    }

    private var program: some View {
        HStack(spacing: Theme.Inbox.programGap) {
            AgentLogo(program: item.agent, isSelected: false)
            Text(verbatim: item.program ?? item.title).lineLimit(1)
        }
        .help(item.title)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var pill: some View {
        if let status = item.status { StatusPill(status: status) }
    }
}

/// What the inbox is called, in place of the title of the tickets.
struct InboxTitle: View {
    let width: CGFloat

    var body: some View {
        HStack(spacing: Theme.Bar.titleGap) {
            Image(systemName: Theme.Inbox.symbol).foregroundStyle(Theme.muted).accessibilityHidden(true)
            Text(InboxTexts.inbox)
        }
        .font(Typeface.text(Theme.TextSize.body, .medium))
        .foregroundStyle(Theme.text)
        .lineLimit(1)
        .frame(maxWidth: width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, Theme.Bar.titleInset)
    }
}
