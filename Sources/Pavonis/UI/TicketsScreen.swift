import GitLab
import HerdrCore
import SwiftUI

/// The switch of the sidebar between the sessions and the tickets.
struct PageSwitch: View {
    let model: AppModel

    var body: some View {
        SegmentedSwitch(
            choices: [
                .init(value: Page.agents, title: TicketsTexts.agents, icon: "apple.terminal"),
                .init(value: .tickets, title: TicketsTexts.tickets, icon: "ticket"),
            ],
            chosen: model.page.isUnderAgents ? .agents : model.page, height: Theme.Tickets.switchHeight,
            chosenHeight: Theme.Tickets.switchChosen
        ) { model.page = $0 }
    }
}

/// A few choices side by side, one of them chosen.
struct SegmentedSwitch<Value: Hashable>: View {
    struct Choice {
        let value: Value
        let title: String
        var icon: String?
    }

    let choices: [Choice]
    let chosen: Value
    let height: CGFloat
    let chosenHeight: CGFloat
    var textSize = Theme.TextSize.body
    let choose: (Value) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(choices, id: \.value) { segment($0) }
        }
        .padding(.horizontal, (height - chosenHeight) / 2)
        .frame(height: height)
        .background(Theme.Tickets.switchFill, in: .rect(cornerRadius: Theme.Tickets.switchRadius))
        .overlay { RoundedRectangle(cornerRadius: Theme.Tickets.switchRadius).strokeBorder(Theme.border) }
    }

    private func segment(_ choice: Choice) -> some View {
        let isChosen = choice.value == chosen
        let shape = RoundedRectangle(cornerRadius: Theme.Tickets.switchChosenRadius)
        return Button {
            choose(choice.value)
        } label: {
            HStack(spacing: Theme.Tickets.switchIconGap) {
                if let icon = choice.icon { Image(systemName: icon) }
                Text(choice.title)
            }
            .font(Typeface.text(textSize, .medium))
            .foregroundStyle(isChosen ? Theme.text : Theme.muted)
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .frame(height: chosenHeight)
            .background {
                if isChosen {
                    shape.fill(
                        LinearGradient(
                            colors: Theme.Tickets.switchChosenFill, startPoint: .top, endPoint: .bottom))
                    shape.strokeBorder(LinearGradient(colors: Theme.rowEdge, startPoint: .top, endPoint: .bottom))
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(choice.title)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// The goals and the views of the sidebar on the tickets page.
struct TicketViews: View {
    let model: AppModel

    var body: some View {
        let space = model.currentSpace
        let entry = space.flatMap { model.tickets.entries[$0.id] }
        let opened = entry?.openedGoal?.id
        let isMine = entry?.view.isMine == true
        let isBoard = entry?.view.layout == .board
        let isList = entry?.base == .tickets
        let goals = entry?.list?.goals ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Row.spacing) {
                ViewRow(
                    title: InboxTexts.inbox, icon: Theme.Inbox.symbol, isSelected: entry?.base == .inbox,
                    unread: entry?.unread ?? 0
                ) {
                    if let space { model.tickets.openInbox(in: space.id) }
                }
                ViewRow(title: TicketsTexts.myTickets, icon: "person", isSelected: isMine && isList) {
                    choose { $0.isMine = true }
                }
                if let first = goals.first {
                    title(first.goal.kind.titles)
                    ForEach(goals) { goal in
                        ViewRow(
                            title: goal.goal.title, icon: Goal.symbol, isSelected: goal.id == opened, count: goal.total
                        ) {
                            if let space { model.tickets.open(goal: goal.id, in: space.id) }
                        }
                    }
                }
                title(TicketsTexts.views)
                ViewRow(
                    title: TicketsTexts.allTickets, icon: "square.on.square",
                    isSelected: !isMine && !isBoard && isList
                ) {
                    choose { ($0.isMine, $0.stage, $0.layout) = (false, .all, .list) }
                }
                ViewRow(
                    title: TicketsTexts.board, icon: TicketLayout.board.symbol, isSelected: !isMine && isBoard && isList
                ) {
                    choose { ($0.isMine, $0.layout) = (false, .board) }
                }
                ViewRow(title: TicketsTexts.mergeRequests, icon: nil, isSelected: entry?.base == .requests) {
                    if let space { model.tickets.openRequests(in: space.id) }
                }
            }
            .padding(.horizontal, Theme.Row.margin)
            .padding(.vertical, Theme.Tickets.viewsTop)
        }
        .scrollBounceBehavior(.basedOnSize)
        // Without a project there is nothing to choose from.
        .disabled(entry == nil)
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(Typeface.text(Theme.TextSize.label))
            .foregroundStyle(Theme.muted)
            .padding(.leading, Theme.Tickets.viewsTitleX)
            .padding(.bottom, Theme.Tickets.viewsTitleBottom)
            .frame(height: Theme.Tickets.viewsTitle, alignment: .bottom)
            .accessibilityAddTraits(.isHeader)
    }

    private func choose(_ edit: (inout TicketView) -> Void) {
        if let space = model.currentSpace { model.tickets.choose(space.id, edit) }
    }
}

private struct ViewRow: View {
    let title: String
    /// Nil for the merge requests: the symbol of macOS cannot be read at this size.
    let icon: String?
    let isSelected: Bool
    var count: Int?
    /// Shown in a box, unless there is nothing to read.
    var unread = 0
    let choose: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 0) {
                Group {
                    if let icon {
                        Image(systemName: icon).font(.system(size: Theme.Tickets.viewIcon, weight: .medium))
                    } else {
                        ChangesIcon()
                    }
                }
                .frame(width: Theme.Row.terminalIcon)
                .padding(.leading, Theme.Row.iconCentre - Theme.Row.terminalIcon / 2)
                Text(title)
                    .font(Typeface.text(Theme.TextSize.body))
                    .lineLimit(1)
                    .padding(.leading, Theme.Row.terminalTextX - Theme.Row.iconCentre - Theme.Row.terminalIcon / 2)
                    .help(title)
                Spacer(minLength: Theme.Space.x2)
                if let count {
                    Text(verbatim: "\(count)")
                        .font(Typeface.text(Theme.TextSize.label))
                        .monospacedDigit()
                        .foregroundStyle(Theme.muted)
                        .fixedSize()
                        .padding(.trailing, Theme.Row.shortcutTrailing)
                        .accessibilityLabel(TicketsTexts.count(count))
                }
                if unread > 0 {
                    Tag(text: "\(unread)", height: Theme.Inbox.badge)
                        .monospacedDigit()
                        .fixedSize()
                        .padding(.trailing, Theme.Row.shortcutTrailing)
                        .accessibilityLabel(InboxTexts.unread(unread))
                }
            }
            .foregroundStyle(isSelected ? Theme.text : Theme.rowText)
            .frame(height: Theme.Row.terminalHeight)
            .background { RowBackground(isSelected: isSelected, isHovered: isHovered) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// In the title bar, in place of the title of a session.
struct TicketsTitle: View {
    let model: AppModel
    let width: CGFloat

    var body: some View {
        let section = model.current
        let entry = section?.space.flatMap { model.tickets.entries[$0.id] }
        HStack(spacing: Theme.Bar.titleGap) {
            Image(systemName: "square.3.layers.3d").foregroundStyle(Theme.muted).accessibilityHidden(true)
            if let section {
                Text(SpaceSearch.name(of: section))
                Image(systemName: "chevron.right")
                    .font(.system(size: Theme.TextSize.secondary, weight: .semibold))
                    .foregroundStyle(Theme.muted)
                    .accessibilityHidden(true)
            }
            Text(
                entry?.base == .requests
                    ? TicketsTexts.mergeRequests
                    : entry?.view.isMine == true ? TicketsTexts.myTickets : TicketsTexts.tickets
            )
            .layoutPriority(1)
        }
        .font(Typeface.text(Theme.TextSize.body, .medium))
        .foregroundStyle(Theme.text)
        .lineLimit(1)
        .frame(maxWidth: width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, Theme.Bar.titleInset)
    }
}

/// Why the list of a space has nothing to show.
enum NoTickets: Equatable {
    case noSpace, noProject, reading
    case failed(GitLabProblem)
    case noTicket, unknownAccount, filtered, noActive, emptyBacklog, noneMine, allHidden

    /// Nil when there are tickets to show. The first reason that holds wins.
    init?(hasSpace: Bool, entry: SpaceTickets.Entry?, shown: Int) {
        guard hasSpace else {
            self = .noSpace
            return
        }
        guard let entry else {
            self = .noProject
            return
        }
        guard let list = entry.list else {
            if case .failed(let problem) = entry.reading { self = .failed(problem) } else { self = .reading }
            return
        }
        if list.rows.isEmpty {
            self = .noTicket
        } else if entry.view.isMine, entry.tickets?.me == nil {
            self = .unknownAccount
        } else if shown > 0 {
            guard entry.view.layout == .board, !entry.view.hidden.isEmpty,
                TicketList.columns(of: list.groups(for: entry.view), for: entry.view.stage)
                    .allSatisfy({ entry.view.hidden.contains($0.id) })
            else { return nil }
            self = .allHidden
        } else if entry.view.hasFilters {
            self = .filtered
        } else {
            self =
                switch entry.view.stage {
                case .active: .noActive
                case .backlog: .emptyBacklog
                // Without a filter, everything shows, unless only one's own tickets are asked for.
                case .all: .noneMine
                }
        }
    }

    var title: String? {
        if case .failed(let problem) = self { GitLabTexts.problem(problem.title) } else { nil }
    }

    var text: String {
        switch self {
        case .noSpace: TicketsTexts.noSpace
        case .noProject: TicketsTexts.noProject
        case .reading: TicketsTexts.reading
        case .failed(let problem): problem.advice
        case .noTicket: TicketsTexts.noTicket(closedForDays: GitLabReader.closedFor)
        case .unknownAccount: TicketsTexts.unknownAccount
        case .filtered: TicketsTexts.noMatch
        case .noActive: TicketsTexts.noActive
        case .emptyBacklog: TicketsTexts.emptyBacklog
        case .noneMine: TicketsTexts.noneMine
        case .allHidden: TicketsTexts.allColumnsHidden
        }
    }
}

/// The tickets of the space on screen, over the terminal.
struct TicketsScreen: View {
    let model: AppModel
    let dialogs: Dialogs
    let selector: SpaceSelector
    let openPage: (URL) -> Void
    let copy: (String) -> Void
    @State private var scroll = BoardScroll()
    /// The keys are in the comment field of the open ticket.
    @FocusState private var isCommenting: Bool

    var body: some View {
        let space = model.currentSpace
        let entry = space.flatMap { model.tickets.entries[$0.id] }
        let groups = entry.flatMap { entry in entry.list?.groups(for: entry.view) } ?? []
        let total = groups.reduce(0) { $0 + $1.rows.count }
        let columns = entry.map { TicketList.columns(of: groups, for: $0.view.stage) } ?? []
        let reason = NoTickets(hasSpace: space != nil, entry: entry, shown: total)
        let (opened, goal) = (entry?.opened, entry?.openedGoal)
        // A page has the keys in place of what is under it.
        let isCovered = entry?.path.isEmpty == false || goal != nil
        let takesKeys = !selector.isOpen && !isCovered
        let editing = space.flatMap { TicketEditing(model.tickets, space: $0.id) }
        VStack(spacing: 0) {
            ZStack {
                // Stays under the open pages, so that going back finds its scroll and its selection.
                VStack(spacing: 0) {
                    if let space, let entry, entry.base == .inbox, entry.list != nil {
                        inbox(of: space, entry, takesKeys: takesKeys)
                    } else if let space, let entry, entry.base == .requests, let list = entry.list {
                        RequestsList(
                            requests: list.requests, takesKeys: takesKeys,
                            open: { model.tickets.open(.request($0), in: space.id) }, openPage: openPage
                        )
                        .padding(.top, Theme.Tickets.barBottom)
                        .id(space.id)
                    } else {
                        if let space, let entry, let list = entry.list {
                            TicketsBar(
                                view: view(of: space, entry.view), list: list, total: total, columns: columns,
                                scroll: scroll, canScroll: reason == nil)
                        }
                        if let reason {
                            // Over the page, as over the terminal: macOS measures the least height of the page at
                            // almost no width, where the text of the card is taller than the window.
                            Color.clear.overlay { card(reason, space) }
                        } else if let space, let entry {
                            tickets(
                                of: space, entry.view, editing, groups: groups, columns: columns, takesKeys: takesKeys
                            )
                            // Each space has a list or a board of its own, from its top.
                            .id(space.id)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .accessibilityHidden(isCovered)
                .allowsHitTesting(!isCovered)
                if let space, let goal, let issue = entry?.list?.rows.first?.issue {
                    let isUnder = entry?.path.isEmpty == false
                    page(of: goal, issue.projectPage ?? issue.webUrl, space, isCovered: isUnder)
                        .accessibilityHidden(isUnder)
                        .allowsHitTesting(!isUnder)
                }
                if let space, let entry, let opened { page(of: opened, entry, space, editing) }
                if let space, let entry, let request = entry.openedRequest { page(of: request, entry, space) }
            }
            if let space, editing != nil, let entry, let change = entry.change {
                ChangeBar(
                    change: change, rules: entry.settings.labels, takesReturn: !isCommenting && !selector.isOpen,
                    send: { model.tickets.sendChange(in: space.id) },
                    cancel: { model.tickets.cancelChange(in: space.id) },
                    undo: { model.tickets.undoChange(in: space.id) })
            }
        }
        .overlay(alignment: .top) { Theme.border.frame(height: Theme.Bar.line) }
        .background(Theme.surface)
    }

    @ViewBuilder private func inbox(of space: Space, _ entry: SpaceTickets.Entry, takesKeys: Bool) -> some View {
        if let entries = entry.list?.inbox, entries.isEmpty, let problem = entry.tickets?.inboxProblem {
            Color.clear.overlay { card(.failed(problem), space) }
        } else if let entries = entry.list?.inbox {
            InboxScreen(
                model: model, space: space, entry: entry, entries: entries, takesKeys: takesKeys, openPage: openPage
            )
            // Each space has a list of its own, from its top.
            .id(space.id)
        } else if case .failed(let problem) = entry.reading {
            Color.clear.overlay { card(.failed(problem), space) }
        } else if entry.hasEnded {
            FileMessage(text: InboxTexts.notShown)
        } else {
            // What this Mac kept may be from before Pavonis read them.
            Color.clear.overlay { card(.reading, space) }
        }
    }

    private func page(of goal: GoalProgress, _ project: URL, _ space: Space, isCovered: Bool) -> some View {
        GoalPage(
            progress: goal, project: project, takesKeys: !selector.isOpen && !isCovered,
            open: { model.tickets.open($0, in: space.id) }, openPage: openPage,
            list: {
                model.tickets.choose(space.id) {
                    $0.clearFilters()
                    ($0.isMine, $0.stage, $0.layout, $0.goals) = (false, .all, .list, [goal.id])
                }
            }, back: { model.tickets.goBack(space.id) }
        )
        .modifier(PageLinks(tickets: model.tickets, space: space.id, openPage: openPage))
        .id("\(space.id) \(goal.id)")
    }

    private func page(
        of row: TicketList.Row, _ entry: SpaceTickets.Entry, _ space: Space, _ editing: TicketEditing?
    ) -> some View {
        let iid = row.issue.iid
        let agents = model.agents(on: iid)
        // Every address of the tickets has a project before its number: its own one, whatever it looks like.
        let project = row.issue.projectPage ?? row.issue.webUrl
        return TicketPage(
            row: row, editing: editing, commentFocus: $isCommenting, discussion: entry.discussions[iid],
            project: project, agents: agents,
            beside: agents.first { $0.address == model.selection } ?? agents.first,
            takesKeys: !selector.isOpen, openRequest: { model.tickets.open(.request($0), in: space.id) },
            show: { model.show(session: $0) },
            showBeside: { address in
                dialogs.run {
                    // First, so that the terminal opens at its width.
                    try await model.setTicketPanel(true, for: address)
                    model.show(session: address)
                }
            }, retry: { model.tickets.readComments(of: iid, in: space.id) },
            back: { model.tickets.goBack(space.id) }
        )
        .modifier(PageLinks(tickets: model.tickets, space: space.id, openPage: openPage))
        // Each ticket has a page of its own, from its top.
        .id("\(space.id) \(iid)")
    }

    private func page(of request: MergeRequest, _ entry: SpaceTickets.Entry, _ space: Space) -> some View {
        let (iid, reading) = (request.iid, entry.requests[request.iid] ?? RequestReading())
        return RequestPage(
            request: request, reading: reading,
            tickets: (entry.list?.tickets(of: request) ?? []).map { ($0, model.agents(on: $0.issue.iid)) },
            project: request.projectPage ?? request.webUrl, takesKeys: !selector.isOpen, openPage: openPage, copy: copy,
            openTicket: { model.tickets.open($0, in: space.id) }, show: { model.show(session: $0) },
            retry: { model.tickets.readRequest(iid, in: space.id) }, back: { model.tickets.goBack(space.id) },
            prepareMerge: entry.settings.allowsWriting && request.state == "opened"
                ? {
                    model.tickets.prepareMerge(iid, in: space.id)
                    dialogs.sheet = .merge(in: space)
                } : nil
        )
        .modifier(PageLinks(tickets: model.tickets, space: space.id, openPage: openPage))
        .task(id: reading.isMoving) { await model.tickets.followRequest(iid, in: space.id) }
        // Each merge request has a page of its own, from its top.
        .id("\(space.id) !\(iid)")
    }

    @ViewBuilder private func tickets(
        of space: Space, _ view: TicketView, _ editing: TicketEditing?, groups: [TicketList.Group],
        columns: [TicketList.Group], takesKeys: Bool
    ) -> some View {
        let fold = { (group: TicketGroup) in
            model.tickets.change(space.id) { $0.folded.formSymmetricDifference([group]) }
        }
        let open = { (iid: Int) in model.tickets.open(iid, in: space.id) }
        let add = { (status: TicketStatus) in dialogs.sheet = .newTicket(in: space, status: status) }
        switch view.layout {
        case .list:
            TicketRows(
                items: TicketItem.all(of: groups, folded: view.folded), editing: editing, add: add,
                folded: view.folded,
                takesKeys: takesKeys, open: open, openPage: openPage, fold: fold)
        case .board:
            TicketBoard(
                columns: columns.filter { !view.hidden.contains($0.id) }, editing: editing, add: add,
                folded: view.folded,
                takesKeys: takesKeys, scroll: scroll, open: open, openPage: openPage, fold: fold
            ) { group in
                model.tickets.change(space.id) { _ = $0.hidden.insert(group) }
            }
        }
    }

    private func view(of space: Space, _ view: TicketView) -> Binding<TicketView> {
        Binding(get: { view }, set: { new in model.tickets.change(space.id) { $0 = new } })
    }

    private func card(_ reason: NoTickets, _ space: Space?) -> some View {
        WelcomeCard(title: reason.title, text: reason.text, titleColor: Theme.waiting) {
            if let space {
                switch reason {
                case .noProject:
                    Button(TicketsTexts.chooseProject) { dialogs.sheet = .project(of: space) }
                        .buttonStyle(CardButtonStyle(isMain: true))
                case .failed(let problem) where problem.isInSettings:
                    Button(GitLabProjectTexts.setUpProject) { dialogs.sheet = .project(of: space) }
                        .buttonStyle(CardButtonStyle(isMain: true))
                case .failed, .unknownAccount:
                    Button {
                        model.tickets.read(space.id)
                    } label: {
                        Label(CommonTexts.tryAgain, systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(CardButtonStyle())
                case .allHidden:
                    Button(TicketsTexts.showColumns) { model.tickets.change(space.id) { $0.hidden = [] } }
                        .buttonStyle(CardButtonStyle())
                case .filtered:
                    Button(TicketsTexts.clearFilters) { model.tickets.change(space.id) { $0.clearFilters() } }
                        .buttonStyle(CardButtonStyle())
                default: EmptyView()
                }
            }
        }
    }
}

/// Where the links and the images of the text of a page lead.
struct PageLinks: ViewModifier {
    let tickets: SpaceTickets
    let space: String
    let openPage: (URL) -> Void

    func body(content: Content) -> some View {
        content
            .environment(
                \.openURL,
                OpenURLAction { url in
                    if let page = tickets.follow(url, in: space) { openPage(page) }
                    return .handled
                }
            )
            .environment(\.uploads, UploadReader(tickets: tickets, space: space))
    }
}

/// Above the tickets: which ones, how many, the filters, and how they are laid out.
private struct TicketsBar: View {
    @Binding var view: TicketView
    let list: TicketList
    let total: Int
    /// Those that the board can show, hidden or not.
    let columns: [TicketList.Group]
    let scroll: BoardScroll
    /// False while a card says why there is no board.
    let canScroll: Bool

    var body: some View {
        HStack(spacing: 0) {
            SegmentedSwitch(
                choices: TicketStage.allCases.map { .init(value: $0, title: $0.title) }, chosen: view.stage,
                height: Theme.Tickets.stagesHeight, chosenHeight: Theme.Tickets.stageChosen,
                textSize: Theme.TextSize.label
            ) { view.stage = $0 }
            // Narrower in a small window, where the buttons of the board would not fit.
            .frame(maxWidth: Theme.Tickets.stagesWidth)
            .layoutPriority(1)
            Text(verbatim: "\(total)")
                .monospacedDigit()
                .foregroundStyle(Theme.muted)
                .padding(.leading, Theme.Tickets.totalGap)
                .fixedSize()
                .accessibilityLabel(TicketsTexts.count(total))
            Spacer(minLength: Theme.Space.x3)
            if view.hasFilters { chosen }
            HStack(spacing: Theme.Tickets.buttonGap) {
                if view.layout == .board { scrollButtons }
                filterMenu
                if view.layout == .board { columnMenu }
                layoutButton
            }
        }
        .padding(.horizontal, Theme.Tickets.margin)
        .padding(.top, Theme.Tickets.barTop)
        .padding(.bottom, Theme.Tickets.barBottom)
    }

    /// The filters stay after a restart, so what they are must be in sight.
    private var chosen: some View {
        let names = TicketList.Filter.allCases.flatMap { filter in
            list.choices(filter, for: view).filter { view[keyPath: filter.chosen].contains($0.id) }.map(\.name)
        }.joined(separator: ", ")
        return HStack(spacing: 0) {
            Text(names)
                .font(Typeface.text(Theme.TextSize.label))
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(names)
            Button {
                view.clearFilters()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: Theme.TextSize.secondary, weight: .semibold))
                    .foregroundStyle(Theme.muted)
                    .frame(width: Theme.Space.x6, height: Theme.Space.x6)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.trailing, Theme.Space.x1)
            .help(TicketsTexts.clearFilters)
            .accessibilityLabel(TicketsTexts.clearFilters)
        }
    }

    private var filterMenu: some View {
        Menu {
            ForEach(TicketList.Filter.allCases, id: \.self) { filter in
                let choices = list.choices(filter, for: view)
                if filter != .goal || !choices.isEmpty {
                    let kind = filter == .goal ? choices.first.flatMap { Goal.Kind(ofGoal: $0.id) } : nil
                    Menu(kind?.title ?? filter.title) {
                        ForEach(choices) { choice in
                            Toggle(choice.name, isOn: isChosen(choice.id, in: filter))
                        }
                    }
                }
            }
            Divider()
            Button(TicketsTexts.clearFilters) { view.clearFilters() }.disabled(!view.hasFilters)
        } label: {
            CircleSymbol(name: "line.3.horizontal.decrease", isLit: view.hasFilters)
        }
        .modifier(CircleMenu())
        .help(TicketsTexts.filterTickets)
        .accessibilityLabel(TicketsTexts.filters)
    }

    private var columnMenu: some View {
        Menu {
            ForEach(columns) { column in
                Toggle(column.id.title, isOn: isShown(column.id))
            }
            Divider()
            Button(TicketsTexts.showAllColumns) { view.hidden = [] }.disabled(view.hidden.isEmpty)
        } label: {
            CircleSymbol(name: "slider.horizontal.3", isLit: columns.contains { view.hidden.contains($0.id) })
        }
        .modifier(CircleMenu())
        .help(TicketsTexts.columns)
        .accessibilityLabel(TicketsTexts.columns)
    }

    private var scrollButtons: some View {
        HStack(spacing: Theme.Tickets.scrollGap) {
            scrollButton("chevron.left", TicketsTexts.previousColumns, forward: false)
                .disabled(!canScroll || !scroll.canGoBack)
            scrollButton("chevron.right", TicketsTexts.nextColumns, forward: true)
                .disabled(!canScroll || !scroll.canGoForward)
        }
    }

    private func scrollButton(_ symbol: String, _ label: String, forward: Bool) -> some View {
        Button {
            scroll.step(forward: forward)
        } label: {
            CircleSymbol(name: symbol, size: Theme.Tickets.scroll)
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    /// It shows the layout that it goes to.
    private var layoutButton: some View {
        let other: TicketLayout = view.layout == .list ? .board : .list
        let label = other == .board ? TicketsTexts.showAsBoard : TicketsTexts.showAsList
        return Button {
            view.layout = other
        } label: {
            CircleSymbol(name: other.symbol)
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    private func isShown(_ column: TicketGroup) -> Binding<Bool> {
        Binding(
            get: { !view.hidden.contains(column) },
            set: { isOn in
                if isOn { view.hidden.remove(column) } else { view.hidden.insert(column) }
            })
    }

    private func isChosen(_ id: String, in filter: TicketList.Filter) -> Binding<Bool> {
        Binding(
            get: { view[keyPath: filter.chosen].contains(id) },
            set: { isOn in
                if isOn { view[keyPath: filter.chosen].insert(id) } else { view[keyPath: filter.chosen].remove(id) }
            })
    }
}

extension TicketLayout {
    var symbol: String {
        switch self {
        case .list: "list.bullet"
        case .board: "rectangle.split.3x1"
        }
    }
}

/// A round button of the bar. It is lit while what it sets changes what is shown.
private struct CircleSymbol: View {
    let name: String
    var isLit = false
    var size = Theme.Tickets.filter

    var body: some View {
        Image(systemName: name)
            .font(.system(size: Theme.iconSize, weight: .medium))
            .foregroundStyle(isLit ? Theme.text : Theme.muted)
            .frame(width: size, height: size)
            .background(isLit ? Theme.hover : Theme.Tickets.filterFill, in: .circle)
            .overlay { Circle().strokeBorder(isLit ? Theme.edge : Theme.border) }
            .contentShape(.circle)
    }
}

/// A menu that looks like its label only.
private struct CircleMenu: ViewModifier {
    func body(content: Content) -> some View {
        content
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
    }
}
