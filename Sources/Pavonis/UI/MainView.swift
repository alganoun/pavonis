import HerdrCore
import SwiftUI

struct MainView: View {
    let model: AppModel
    let dialogs: Dialogs
    @Bindable var sidebar: SidebarState
    /// Opens an address of the web. Given from outside, so that a test opens no browser.
    var openPage: (URL) -> Void = { NSWorkspace.shared.open($0) }
    /// Puts a text on the clipboard. Given from outside, so that a test leaves the real one alone.
    var copy: (String) -> Void = { text in
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
    /// In the coordinates of the window.
    @State private var detail = CGRect.zero
    @State private var windowWidth: CGFloat = 0

    private var selector: SpaceSelector { sidebar.selector }
    private var columns: NavigationSplitViewVisibility { sidebar.columns }
    private var shown: SessionItem? { model.selection.flatMap { model.items[$0] } }

    /// The buttons of the window and of the sidebar are beside the title when the sidebar is hidden.
    private var titleWidth: CGFloat {
        let beside =
            switch model.page {
            case .files: Theme.Files.besideTitle
            case .changes: Theme.Changes.besideTitle
            case .agents, .tickets, .conversation: Theme.Bar.besideTitle
            case .cloud: Theme.Cloud.besideTitle
            case .activity: model.lostAt == nil ? Theme.Activity.besideTitle : Theme.Activity.besideOutage
            case .cloudSettings: Theme.CloudSettings.besideTitle
            case .appearance: Theme.Settings.besideTitle
            }
        let others =
            beside
            + (columns == .detailOnly ? Theme.Bar.windowButtons : 0)
            + (model.page.showsSession && model.ticketBeside != nil ? Theme.Panel.hideButton : 0)
            + (model.page.showsSession && model.selection.map(model.hasConversation) == true
                ? Theme.Conversation.headerButton : 0)
        return max(0, room - others)
    }

    /// The room of the detail column. When the sidebar comes back, the title gets smaller before it: macOS puts a header
    /// that does not fit for one moment in its menu, and leaves it there.
    private var room: CGFloat { min(detail.width, windowWidth - (columns == .detailOnly ? 0 : sidebar.width)) }

    var body: some View {
        NavigationSplitView(columnVisibility: $sidebar.columns) {
            Sidebar(model: model, dialogs: dialogs, sidebar: sidebar)
                .onGeometryChange(for: CGFloat.self, of: \.size.width) { sidebar.measured($0) }
                .navigationSplitViewColumnWidth(
                    min: Theme.sidebarWidths[0], ideal: Theme.sidebarWidth,
                    max: Theme.sidebarWidths[Theme.sidebarWidths.count - 1])
        } detail: {
            // The conversation covers the terminal only, inside its screen.
            let isCovered = !model.page.showsSession
            ZStack {
                // Stays under the other pages: taking it out would resize the terminal.
                TerminalScreen(model: model, dialogs: dialogs, selector: selector, openPage: openPage)
                    .accessibilityHidden(isCovered)
                    .allowsHitTesting(!isCovered)
                if model.page == .tickets {
                    TicketsScreen(
                        model: model, dialogs: dialogs, selector: selector, openPage: openPage, copy: copy)
                } else if model.page == .files, let item = shown {
                    FilesScreen(
                        model: model, browser: model.files(of: item.address), item: item, selector: selector, copy: copy
                    )
                    .id(item.address)
                } else if model.page == .changes, let item = shown {
                    ChangesScreen(
                        model: model, review: model.review(of: item.address), item: item, selector: selector,
                        copy: copy,
                        openPage: openPage
                    )
                    .id(item.address)
                } else if case .cloud(let id) = model.page {
                    CloudAgentPage(model: model, id: id, takesKeys: !selector.isOpen, openPage: openPage)
                        // Each agent has a page of its own, from its top.
                        .id(id)
                } else if model.page == .cloudSettings {
                    CloudSettingsPage(model: model)
                } else if model.page == .appearance {
                    AppearancePage(model: model, sidebar: sidebar)
                } else if model.page == .activity {
                    ActivityPage(model: model, takesKeys: !selector.isOpen)
                }
            }
            .navigationTitle(shown?.title ?? "Pavonis")
            .toolbar(removing: .title)
            .toolbar {
                SessionHeader(
                    item: shown, titleWidth: titleWidth, room: room,
                    hasSidebar: columns != .detailOnly, model: model, dialogs: dialogs, openPage: openPage, copy: copy)
            }
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .global)
            } action: {
                detail = $0
            }
        }
        .frame(minWidth: 760, minHeight: 440)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { windowWidth = $0 }
        // Over the black line that macOS draws between the two columns.
        .overlay(alignment: .leading) {
            Theme.border.frame(width: Theme.Bar.line).offset(x: detail.minX - Theme.Bar.line)
                .ignoresSafeArea().allowsHitTesting(false)
        }
        // Wider than the sidebar, so over all of the window.
        .overlay {
            if selector.showsSpaces {
                SpacePanel(selector: selector, model: model, dialogs: dialogs).id(selector.opening)
            }
        }
        .overlay {
            if let search = selector.search {
                SearchPanel(search: search, selector: selector, model: model).id(selector.opening)
            }
        }
        .onChange(of: columns) { if columns == .detailOnly { selector.close() } }
        // At once: macOS keeps in its menu an item of the title bar that did not fit for one moment.
        .onChange(of: model.page) {
            withTransaction(\.disablesAnimations, true) { sidebar.follow(model.page) }
        }
        .onChange(of: model.appearance.terminalFont, initial: true) { model.host.font = model.appearance.terminalFont }
        .onChange(of: dialogs.sheet != nil) { _, isOpen in if isOpen { selector.close() } }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { _ in
            let windows = NSApplication.shared.windows
            let isHidden = !windows.contains { $0.isVisible && $0.occlusionState.contains(.visible) }
            model.cloud.setHidden(isHidden)
            model.quotas.setHidden(isHidden)
        }
        .dialogs(dialogs, model: model)
        .font(Typeface.text(Theme.TextSize.body))
        .foregroundStyle(Theme.text)
        .tint(Theme.accent)
        .containerBackground(Theme.surface, for: .window)
        // The title bar shows the background of each column.
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
    }
}

private struct Sidebar: View {
    @Bindable var model: AppModel
    let dialogs: Dialogs
    let sidebar: SidebarState
    @State private var visible = VisibleRows()
    @State private var height = CGFloat.infinity

    var body: some View {
        ScrollViewReader { scroller in
            container(scroller)
                .onChange(of: model.selection) { _, address in
                    // A row in sight stays where it is, and so does the next one, which the arrow keys scroll to.
                    guard let address, !isNearSight(address) else { return }
                    scroller.scrollTo(SidebarRow.session(address), anchor: .center)
                }
        }
    }

    private func isNearSight(_ address: String) -> Bool {
        let sessions = model.current.map(model.listed)?.sessions ?? []
        let seen = sessions.indices.filter { visible.addresses.contains(sessions[$0]) }
        guard let first = seen.first, let last = seen.last, let index = sessions.firstIndex(of: address) else {
            return false
        }
        return (first - 1)...(last + 1) ~= index
    }

    @ViewBuilder private func container(_ scroller: ScrollViewProxy) -> some View {
        Group {
            if model.page == .cloudSettings { CloudRepositories(model: model) } else { pages(scroller) }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
        .task(id: model.currentSpace?.id) { readTickets() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            readTickets()
        }
        // Behind the title bar too.
        .background(Theme.sidebar, ignoresSafeAreaEdges: .all)
        .toolbar {
            if model.page != .cloudSettings {
                ToolbarItem(placement: .primaryAction) { SearchButton(selector: sidebar.selector) }.withoutGlass()
                ToolbarItem(placement: .primaryAction) { FilesButton(model: model) }.withoutGlass()
            }
        }
    }

    private func pages(_ scroller: ScrollViewProxy) -> some View {
        VStack(spacing: 0) {
            if let section = model.current {
                SpaceButton(section: section, model: model, dialogs: dialogs, selector: sidebar.selector)
                    .padding(.horizontal, Theme.Row.margin)
                    .padding(.bottom, Theme.Space.x2)
                    .frame(maxWidth: .infinity)
            }
            PageSwitch(model: model)
                .padding(.horizontal, Theme.Row.margin)
                .padding(.top, Theme.Tickets.switchTop)
            Theme.border.frame(height: Theme.Bar.line)
                .padding(.horizontal, Theme.Row.margin)
                .padding(.top, Theme.Tickets.lineTop)
            switch model.page {
            case .agents, .conversation, .files, .changes, .cloud, .activity, .appearance:
                list
                    .safeAreaPadding(.top, Theme.Tickets.listTop)
                    .overlay(alignment: .top) { hint(.top, scroller) }
                    .overlay(alignment: .bottom) { hint(.bottom, scroller) }
                    .background { if sidebar.wantsSessionList { ListFocus { sidebar.wantsSessionList = false } } }
                    // Coming back from the tickets, the list is a new one, at its top.
                    .onAppear {
                        if let address = model.selection {
                            scroller.scrollTo(SidebarRow.session(address), anchor: .center)
                        }
                    }
            case .tickets:
                TicketViews(model: model)
            case .cloudSettings: EmptyView()
            }
            if let space = model.currentSpace { GitLabLine(space: space, tickets: model.tickets, dialogs: dialogs) }
            QuotaBlocks(model: model, height: height)
            if let updates = model.updates, let version = updates.found {
                UpdateLine(version: version, open: updates.check)
            }
            SidebarBar(model: model)
        }
    }

    private func readTickets() {
        if let space = model.currentSpace { model.tickets.readIfDue(space.id) }
    }

    private var list: some View {
        List(selection: $model.listed) {
            if let section = model.current.map(model.listed) {
                // Both sections are always there, so that their button is.
                rows(section.agents, SidebarTexts.agents, add: CommonTexts.newAgent) {
                    dialogs.sheet = .agent(in: section.space)
                } row: { item, isSelected in
                    AgentRow(item: item, isSelected: isSelected, showsProgram: model.appearance.showsProgram)
                }
                let shortcuts = model.shortcutTerminals
                rows(section.terminals, SidebarTexts.sessions, add: CommonTexts.newTerminal) {
                    dialogs.newTerminal(in: section.space, model: model)
                } row: { item, isSelected in
                    TerminalRow(
                        item: item, isSelected: isSelected,
                        number: shortcuts.firstIndex(of: item.address).map { $0 + 1 })
                }
            }
            CloudSection(cloud: model.cloud, listed: model.listed) { model.act(on: $0) }
        }
        .environment(\.defaultMinListRowHeight, 0)
        .environment(visible)
        .scrollContentBackground(.hidden)
    }

    /// Drawn over the list, at its top or its bottom edge.
    private func hint(_ edge: VerticalEdge, _ scroller: ScrollViewProxy) -> some View {
        WaitingHint(edge: edge, model: model, visible: visible) {
            scroller.scrollTo(SidebarRow.session($0), anchor: .center)
        }
        .frame(height: Theme.Row.hintHeight + 2 * Theme.Row.margin)
    }

    @ViewBuilder private func rows(
        _ addresses: [String], _ title: String, add label: String, action: @escaping () -> Void,
        @ViewBuilder row: @escaping (SessionItem, Bool) -> some View
    ) -> some View {
        SectionTitle(title: title, count: addresses.count) {
            Button(action: action) {
                Image(systemName: "plus").font(.system(size: Theme.iconSize, weight: .medium)).frame(
                    width: Theme.Space.x6, height: Theme.Space.x6
                ).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!model.isOnline)
            .help(label)
            .accessibilityLabel(label)
        }
        ForEach(addresses.map(SidebarRow.session), id: \.self) { entry in
            if case .session(let address) = entry, let item = model.items[address] {
                row(item, entry == model.listed)
                    // Once the list has taken the click, and the keys with it.
                    .background {
                        if !sidebar.selector.isOpen {
                            RowClicks { DispatchQueue.main.async { model.show(session: address) } }
                        }
                    }
                    .contextMenu { SessionActions(item: item, model: model, dialogs: dialogs) }
                    .sidebarRow()
            }
        }
    }
}

/// The title of a section of the sidebar, its count, and at the right what adds to it. It is a row, and not the header of a
/// `Section`: under the mouse, macOS 27 adds an arrow to fold one, also when it is not `collapsible`, and moves the button.
struct SectionTitle<Trailing: View>: View {
    let title: String
    let count: Int
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: Theme.Space.x3) {
            Text(title)
            Text("\(count)").monospacedDigit()
            Spacer()
            trailing
        }
        .font(Typeface.text(Theme.TextSize.label))
        .foregroundStyle(Theme.muted)
        .padding(.leading, Theme.sectionInset)
        .padding(.trailing, Theme.Row.addTrailing)
        .frame(height: Theme.Row.titleHeight)
        .padding(.top, Theme.Row.titleTop)
        .padding(.bottom, Theme.Row.titleBottom)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .sidebarRow(spacing: 0)
        .selectionDisabled()
    }
}

extension View {
    /// The space between two rows is the insets of both. The list puts a cell 16 from the edge, and a row is 10 from
    /// it: the content goes out of the cell by the difference.
    func sidebarRow(spacing: CGFloat = Theme.Row.spacing) -> some View {
        listRowInsets(
            EdgeInsets(
                top: spacing / 2, leading: Theme.Row.margin - Theme.Row.cellInset,
                bottom: spacing / 2, trailing: Theme.Row.margin - Theme.Row.cellInset)
        )
        .listRowSeparator(.hidden)
    }
}

/// In the title bar of the sidebar: the search over everything.
private struct SearchButton: View {
    let selector: SpaceSelector

    var body: some View {
        Button {
            selector.toggleSearch()
        } label: {
            SidebarButtonIcon(name: "magnifyingglass")
        }
        .help(SidebarTexts.searchWithShortcut)
        .accessibilityLabel(SidebarTexts.search)
    }
}

struct SidebarButtonIcon: View {
    let name: String

    var body: some View {
        // A `Label` would get the size of the toolbar.
        Image(systemName: name)
            .font(.system(size: Theme.Bar.buttonIcon, weight: .medium))
            .imageScale(.medium)
            .foregroundStyle(Theme.muted)
    }
}

/// In the title bar of the sidebar: the files of the shown session.
private struct FilesButton: View {
    let model: AppModel

    var body: some View {
        Button {
            _ = model.toggleFiles()
        } label: {
            SidebarButtonIcon(name: "folder")
        }
        .disabled(model.selection == nil)
        .help(SidebarTexts.filesWithShortcut)
        .accessibilityLabel(SidebarTexts.files)
    }
}

/// What a row of the sidebar has in common: its height, and its background when it is hovered or selected.
private struct RowStyle: ViewModifier {
    let address: String
    let height: CGFloat
    let alignment: Alignment
    let isSelected: Bool
    @Environment(VisibleRows.self) private var visible
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .frame(height: height, alignment: alignment)
            .background(SystemHighlightRemover())
            .background { RowBackground(isSelected: isSelected, isHovered: isHovered) }
            .tracksVisibility(of: address, in: visible)
            .onHover { isHovered = $0 }
            .contentShape(.rect)
    }
}

/// The background of a row, in the sidebar and in the list of the tickets.
struct RowBackground: View {
    let isSelected: Bool
    let isHovered: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.row)
        if isSelected {
            shape
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: Theme.rowSelected[0], location: 0),
                            .init(color: Theme.rowSelected[1], location: 0.5),
                        ],
                        startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                .overlay {
                    shape.strokeBorder(LinearGradient(colors: Theme.rowEdge, startPoint: .top, endPoint: .bottom))
                }
        } else {
            shape.fill(isHovered ? Theme.hover : .clear)
        }
    }
}

/// The list draws its selection in the accent color of the system, above our background, and SwiftUI cannot turn that off.
struct SystemHighlightRemover: NSViewRepresentable {
    final class Finder: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            var view = superview
            while let current = view, !(current is NSTableView) { view = current.superview }
            (view as? NSTableView)?.selectionHighlightStyle = .none
        }
    }

    func makeNSView(context: Context) -> Finder { Finder() }
    func updateNSView(_ view: Finder, context: Context) {}
}

/// An agent: its logo, its title, and under it what it is doing and which program it is.
private struct AgentRow: View {
    let item: SessionItem
    let isSelected: Bool
    let showsProgram: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            AgentLogo(program: item.agent, isSelected: isSelected)
                .padding(.top, Theme.Row.tileY)
            VStack(alignment: .leading, spacing: Theme.Row.secondCentre - Theme.Row.titleCentre - Theme.Row.line) {
                HStack(spacing: Theme.Space.x2) {
                    Text(item.title)
                        .font(Typeface.text(Theme.TextSize.body))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                    if let status = item.status { StatusIcon(status: status) }
                }
                .frame(height: Theme.Row.line)
                HStack(spacing: Theme.Space.x2) {
                    if let status = item.status {
                        Text(status.label).foregroundStyle(status.rowColor).layoutPriority(1)
                    }
                    Spacer(minLength: 0)
                    if showsProgram, let program = item.program { Text(program).foregroundStyle(Theme.muted) }
                }
                .font(Typeface.text(Theme.TextSize.secondary))
                .lineLimit(1)
                .frame(height: Theme.Row.line)
            }
            .padding(.top, Theme.Row.titleCentre - Theme.Row.line / 2)
            .padding(.leading, Theme.Row.textX - Theme.Row.tileX - Theme.Row.tile)
        }
        .padding(.leading, Theme.Row.tileX)
        .padding(.trailing, Theme.Row.trailing)
        .modifier(
            RowStyle(address: item.address, height: Theme.Row.agentHeight, alignment: .top, isSelected: isSelected)
        )
        .opacity(item.isLive ? 1 : 0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.spoken)
        .help("\(item.title)\n\(item.folder)")
    }
}

/// A terminal: one line, with its shortcut on the right.
private struct TerminalRow: View {
    let item: SessionItem
    let isSelected: Bool
    /// 1 to 9, for the first nine terminals of the space.
    let number: Int?

    var body: some View {
        HStack(spacing: 0) {
            StatusIcon(status: item.status, size: Theme.Row.terminalIcon)
                .padding(.leading, Theme.Row.iconCentre - Theme.Row.terminalIcon / 2)
            Text(item.title)
                .font(Typeface.text(Theme.TextSize.body))
                .foregroundStyle(isSelected ? Theme.text : Theme.rowText)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.leading, Theme.Row.terminalTextX - Theme.Row.iconCentre - Theme.Row.terminalIcon / 2)
            Spacer(minLength: Theme.Space.x2)
            if !item.isLive {
                Text(StatusTexts.ended).font(Typeface.text(Theme.TextSize.secondary)).foregroundStyle(Theme.muted)
                    .lineLimit(1).layoutPriority(1)
            } else if let number {
                Text("⌘\(number)").font(Typeface.code(Theme.TextSize.secondary))
                    .foregroundStyle(Theme.muted)
            }
        }
        .padding(.trailing, Theme.Row.shortcutTrailing)
        .modifier(
            RowStyle(
                address: item.address, height: Theme.Row.terminalHeight, alignment: .center, isSelected: isSelected)
        )
        .opacity(item.isLive ? 1 : 0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.spoken)
        .help("\(item.title)\n\(item.folder)")
    }
}

struct TerminalScreen: View {
    let model: AppModel
    let dialogs: Dialogs
    let selector: SpaceSelector
    let openPage: (URL) -> Void
    private var host: TerminalHost { model.host }
    /// False while something else in the window has the keyboard: the space selector, or the tickets.
    private var takesKeys: Bool { !selector.isOpen && model.page == .agents }
    /// The session that is read as a conversation, over its terminal.
    private var read: SessionItem? {
        model.page == .conversation ? model.selection.flatMap { model.items[$0] } : nil
    }

    var body: some View {
        // Nothing moves here when the ticket opens: each step would be another width for the terminal.
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                TerminalSurface(container: host.container).overlay { message }
                SessionFooter(model: model)
            }
            // The conversation is over all of it.
            .accessibilityHidden(read != nil)
            .allowsHitTesting(read == nil)
            .overlay {
                if let item = read, let feed = model.conversation(of: item) {
                    ConversationPage(
                        model: model, item: item, feed: feed, takesKeys: !selector.isOpen, openPage: openPage
                    )
                    // Each journal has a page of its own, from its end.
                    .id(item.journal)
                }
            }
            .overlay {
                if read != nil, let outage {
                    OutageCard(title: outage.title, text: outage.text, model: model, takesKeys: false)
                }
            }
            if let row = model.ticketBeside, let space = model.currentSpace {
                TicketPanel(row: row, space: space, model: model, openPage: openPage) {
                    dialogs.sheet = .launch(row, in: space)
                }
                // Half of the room, within these.
                .frame(minWidth: Theme.Panel.minWidth, maxWidth: Theme.Panel.width)
                // Each ticket has a panel of its own, from its top.
                .id("\(space.id) \(row.issue.iid)")
            }
        }
        .overlay(alignment: .top) { Theme.border.frame(height: Theme.Bar.line) }
    }

    /// Before anything about the session: what is known of it is what the core said last.
    private var outage: (title: String, text: String)? {
        if case .cannotStart(let reason) = model.link {
            return (ConnectionTexts.coreCannotStartTitle, reason)
        }
        if let lostAt = model.lostAt {
            return (
                ConnectionTexts.connectionLostTitle,
                ConnectionTexts.connectionLostExplanation(lastStateAt: lostAt.clockTime)
            )
        }
        guard case .offline = model.link else { return nil }
        return (ConnectionTexts.coreDoesNotAnswerTitle, ConnectionTexts.coreDoesNotAnswerExplanation)
    }

    /// Also for a session that had ended before it was shown, which Core refuses to open.
    @ViewBuilder private var message: some View {
        if let outage {
            OutageCard(title: outage.title, text: outage.text, model: model, takesKeys: takesKeys)
        } else if model.isOnline, let address = model.selection, model.items[address]?.isLive == false {
            note(
                StatusTexts.ended, "stop.circle",
                actions: [
                    (CommonTexts.startAgain, { dialogs.run { try await model.startAgain(address) } }),
                    (CommonTexts.delete, { if let item = model.items[address] { dialogs.close(item, model: model) } }),
                ])
        } else {
            phaseMessage
        }
    }

    @ViewBuilder private var phaseMessage: some View {
        switch host.phase {
        case .empty:
            switch model.link {
            case .starting: note(ConnectionTexts.coreIsStarting, "hourglass")
            case .online where model.spaces.isEmpty:
                FirstSpace(model: model, takesKeys: takesKeys)
            case .online where model.current.map(model.listed)?.sessions.isEmpty ?? true:
                // Another space is another choice.
                EmptySpace(model: model, dialogs: dialogs, takesKeys: takesKeys).id(model.current?.id)
            case .online:
                WelcomeCard(
                    title: ConnectionTexts.noSessionShownTitle, text: ConnectionTexts.noSessionShownExplanation
                ) {}
            case .connecting:
                AfterAWhile { note(ConnectionTexts.connectingToCore, "hourglass") }
            // The outage card above says these.
            case .offline, .cannotStart: EmptyView()
            }
        case .ended: note(StatusTexts.ended, "stop.circle")
        case .failed(let reason): note(reason, "exclamationmark.triangle")
        case .opening, .live, .disconnected: EmptyView()
        }
    }

    private func note(
        _ text: String, _ symbol: String, actions: [(title: String, run: () -> Void)] = []
    ) -> some View {
        ContentUnavailableView {
            Label {
                Text(text).font(Typeface.text(Theme.TextSize.card, .semibold))
            } icon: {
                Image(systemName: symbol)
            }
        } actions: {
            HStack {
                ForEach(actions.indices, id: \.self) { Button(actions[$0].title, action: actions[$0].run).fixedSize() }
            }
        }
        .frame(maxWidth: 420)
        .fixedSize()
        .textSelection(.enabled)
        .padding(Theme.Space.x4)
        .background(Theme.raised, in: .rect(cornerRadius: Theme.Radius.card))
        .overlay { RoundedRectangle(cornerRadius: Theme.Radius.card).stroke(Theme.border) }
    }
}

/// Shows its content only once it has been there for half a second, so that a normal launch does not flash it.
struct AfterAWhile<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var isLate = false

    var body: some View {
        // Something to hang the task on while the content is not there.
        Color.clear.overlay { if isLate { content } }
            .task {
                if (try? await Task.sleep(for: .milliseconds(500))) != nil { isLate = true }
            }
    }
}

/// The core is not there. Pavonis tries again by itself, and at once with the button.
private struct OutageCard: View {
    let title: String
    let text: String
    let model: AppModel
    /// False while something else in the window has the keyboard, such as the space selector.
    let takesKeys: Bool

    var body: some View {
        WelcomeCard(title: title, text: text, titleColor: Theme.waiting) {
            Button {
                model.retry()
            } label: {
                Label(CommonTexts.tryAgain, systemImage: "arrow.clockwise")
            }
            .buttonStyle(CardButtonStyle())
            .keyboardShortcut(takesKeys ? .defaultAction : nil)
        }
    }
}

private struct TerminalSurface: NSViewRepresentable {
    let container: TerminalContainer
    func makeNSView(context: Context) -> TerminalContainer { container }
    func updateNSView(_ view: TerminalContainer, context: Context) {}
}
