import AppKit
import Git
import GitLab
import HerdrCore
import SwiftUI

import struct CloudAgents.CloudAgent

/// Above the terminal: which session it is and what it is doing, or which tickets are listed. In the title bar of the
/// window.
struct SessionHeader: ToolbarContent {
    let item: SessionItem?
    /// The room for the title. macOS never makes an item smaller: it puts those that do not fit in a menu.
    let titleWidth: CGFloat
    /// The width of the detail column.
    let room: CGFloat
    let hasSidebar: Bool
    let model: AppModel
    let dialogs: Dialogs
    let openPage: (URL) -> Void
    let copy: (String) -> Void

    private var tickets: (entry: SpaceTickets.Entry, space: String)? {
        guard model.page == .tickets, let space = model.currentSpace?.id, let entry = model.tickets.entries[space]
        else { return nil }
        return (entry, space)
    }

    /// The open ticket of the tickets page, with what the back button goes to.
    private var ticket: (row: TicketList.Row, behind: String, space: String)? {
        guard let (entry, space) = tickets, let row = entry.opened else { return nil }
        return (row, behind(entry), space)
    }

    /// What is under the open page.
    private func behind(_ entry: SpaceTickets.Entry) -> String {
        if let page = entry.path.dropLast().last { return page.name }
        switch entry.base {
        case .requests: return SessionBarTexts.mergeRequests
        case .inbox: return SessionBarTexts.inbox
        case .tickets, .goal: return entry.openedGoal?.goal.kind.title ?? SessionBarTexts.tickets
        }
    }

    /// The inbox, when it is what shows.
    private var inbox: SpaceTickets.Entry? {
        guard let entry = tickets?.entry, entry.base == .inbox, entry.path.isEmpty else { return nil }
        return entry
    }

    /// The open merge request, and what its title and its branch each get of the room.
    private var request:
        (request: MergeRequest, entry: SpaceTickets.Entry, space: String, title: CGFloat, branch: CGFloat)?
    {
        guard let (entry, space) = tickets, let request = entry.openedRequest else { return nil }
        let room = max(0, ticketRoom - 2 * Theme.Changes.itemGap)
        let branch = min(ChangesBranch.wanted(request.sourceBranch, nil), room * 0.4)
        return (request, entry, space, room - branch, branch)
    }

    /// What the title of a ticket and the button that starts an agent share.
    private var ticketRoom: CGFloat {
        let others = Theme.Page.besideTitle + 2 * Theme.Page.actionWidth + (hasSidebar ? 0 : Theme.Bar.windowButtons)
        return room - others
    }

    /// Only its robot, when its words would leave no room for the title.
    private var isLaunchShort: Bool { ticketRoom - Theme.LaunchAgent.button < Theme.LaunchAgent.title }

    /// The room of the title of a ticket, beside its buttons: macOS hides an item that does not fit.
    private var ticketWidth: CGFloat {
        max(0, ticketRoom - (isLaunchShort ? Theme.LaunchAgent.shortButton : Theme.LaunchAgent.button))
    }

    /// The cloud agent of the open page, while it is followed.
    private var cloudAgent: CloudAgent? { model.page.cloudAgent.flatMap { model.cloud.agent($0) } }

    /// What a new ticket can be added to from here: the project, or the goal that is open.
    private var adding: (space: Space, goal: Goal?)? {
        guard let (entry, space) = tickets, entry.path.isEmpty, entry.base != .requests, entry.base != .inbox,
            entry.list != nil,
            TicketEditing(model.tickets, space: space) != nil, let current = model.currentSpace
        else { return nil }
        return (current, entry.openedGoal?.goal)
    }

    /// The room of a title and of the button that adds a ticket.
    private var addRoom: CGFloat {
        room - Theme.Page.besideTitle - (hasSidebar ? 0 : Theme.Bar.windowButtons)
    }

    private func addWidth(to goal: Goal?) -> CGFloat {
        goal == nil ? Theme.NewTicket.button : Theme.NewTicket.goalButton
    }

    /// Only its `+`, when its words would leave no room for the title.
    private func isAddShort(to goal: Goal?) -> Bool { addRoom - addWidth(to: goal) < Theme.NewTicket.title }

    /// The room of the title of the tickets or of a goal, beside the button when there is one.
    private var listWidth: CGFloat {
        guard let goal = adding.map(\.goal) else { return titleWidth }
        let button = isAddShort(to: goal) ? Theme.NewTicket.shortButton : addWidth(to: goal)
        return min(titleWidth, max(0, addRoom - button))
    }

    /// What « Modifications » takes of the title bar, only for a folder in a repository. Its icon alone when its words
    /// would leave no room for the title.
    private var changesRoom: CGFloat {
        guard model.page.showsSession, let item, model.branches[item.path] != nil else { return 0 }
        return titleWidth - Theme.Changes.button < Theme.Changes.title
            ? Theme.Changes.shortButton : Theme.Changes.button
    }

    /// The file of the files page that git marks as changed.
    private var changedFile: String? {
        guard model.page == .files, let item else { return nil }
        let browser = model.files(of: item.address)
        return browser.content.path.flatMap { browser.marks[$0] == nil ? nil : $0 }
    }

    /// The branch of the page of the changes, and what the title and it each get of the room.
    private var changes: (branch: String, base: BranchChanges.Base?, title: CGFloat, room: CGFloat)? {
        guard model.page == .changes, let item else { return nil }
        let branch = model.branch ?? ""
        let base = model.review(of: item.address).changes?.base
        let wanted = ChangesBranch.wanted(branch, base)
        // Each gets what it wants. When that is too much, the branch keeps at least two fifths.
        let room = min(wanted, max(titleWidth * 0.4, titleWidth - ChangesTitle.wanted(item, model)))
        return (branch, base, max(0, titleWidth - room), room)
    }

    var body: some ToolbarContent {
        let ticket = ticket
        let request = request
        let changes = changes
        let changesRoom = changesRoom
        let changedFile = changedFile
        if let ticket {
            ToolbarItem(placement: .navigation) {
                TicketPageTitle(row: ticket.row, behind: ticket.behind, width: ticketWidth) {
                    model.tickets.goBack(ticket.space)
                }
            }
            .withoutGlass()
        } else if let request {
            ToolbarItem(placement: .navigation) {
                RequestTitle(
                    request: request.request, ticket: request.entry.list?.tickets(of: request.request).first,
                    counts: request.entry.requests[request.request.iid]?.counts, behind: behind(request.entry),
                    width: request.title
                ) { model.tickets.goBack(request.space) }
            }
            .withoutGlass()
        } else if let goal = tickets?.entry.openedGoal?.goal {
            ToolbarItem(placement: .navigation) { GoalTitle(goal: goal, width: listWidth) }.withoutGlass()
        } else if inbox != nil {
            ToolbarItem(placement: .navigation) { InboxTitle(width: listWidth) }.withoutGlass()
        } else if model.page == .tickets {
            ToolbarItem(placement: .navigation) { TicketsTitle(model: model, width: listWidth) }.withoutGlass()
        } else if model.page == .files, let item {
            ToolbarItem(placement: .navigation) {
                let button = changedFile == nil ? 0 : Theme.Changes.diffButton
                FilesTitle(item: item, model: model, width: max(0, titleWidth - button))
            }
            .withoutGlass()
        } else if let changes, let item {
            ToolbarItem(placement: .navigation) { ChangesTitle(item: item, model: model, width: changes.title) }
                .withoutGlass()
        } else if let agent = model.page.cloudAgent {
            ToolbarItem(placement: .navigation) { CloudTitle(service: agent.service, width: titleWidth) }
                .withoutGlass()
        } else if model.page == .cloudSettings {
            ToolbarItem(placement: .navigation) { CloudSettingsTitle(width: titleWidth) }.withoutGlass()
        } else if model.page == .appearance {
            ToolbarItem(placement: .navigation) { AppearanceTitle(width: titleWidth) }.withoutGlass()
        } else if model.page == .activity {
            ToolbarItem(placement: .navigation) { ActivityTitle(width: titleWidth) }.withoutGlass()
        } else if let item {
            ToolbarItem(placement: .navigation) {
                SessionTitle(item: item, model: model, dialogs: dialogs, width: max(0, titleWidth - changesRoom))
            }
            .withoutGlass()
        }
        // The title of the window did this, and is not shown.
        ToolbarItem(placement: .primaryAction) { Spacer() }.withoutGlass()
        if let ticket {
            ToolbarItem(placement: .primaryAction) {
                TicketActions(
                    address: ticket.row.issue.webUrl, number: OpenPage.ticket(ticket.row.issue.iid).name,
                    openPage: openPage, copy: copy)
            }
            .withoutGlass()
            if let space = model.currentSpace {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        dialogs.sheet = .launch(ticket.row, in: space)
                    } label: {
                        LaunchAgentLabel(isShort: isLaunchShort)
                    }
                    .buttonStyle(PrimaryButtonStyle(height: Theme.Page.backHeight, inset: Theme.Page.backInset))
                    .fixedSize()
                    .disabled(!model.isOnline)
                    .help(CommonTexts.startAgent)
                    .accessibilityLabel(CommonTexts.startAgent)
                    .padding(.leading, Theme.LaunchAgent.gap)
                }
                .withoutGlass()
            }
        }
        if let (request, _, _, _, room) = request {
            ToolbarItem(placement: .primaryAction) {
                ChangesBranch(branch: request.sourceBranch, base: nil, width: room)
                    .padding(.trailing, Theme.Changes.itemGap)
            }
            .withoutGlass()
            ToolbarItem(placement: .primaryAction) {
                TicketActions(
                    address: request.webUrl, number: OpenPage.request(request.iid).name, openPage: openPage, copy: copy)
            }
            .withoutGlass()
        }
        if let changedFile {
            ToolbarItem(placement: .primaryAction) {
                HeaderButton {
                    model.showChanges(of: changedFile)
                } label: {
                    ChangesIcon()
                    Text(SessionBarTexts.viewDiff)
                }
                .help(SessionBarTexts.viewDiffOfFile)
            }
            .withoutGlass()
        }
        if let changes {
            ToolbarItem(placement: .primaryAction) {
                ChangesBranch(branch: changes.branch, base: changes.base, width: changes.room)
                    .padding(.trailing, Theme.Changes.itemGap)
            }
            .withoutGlass()
        }
        if model.page.showsSession, let item {
            if changesRoom > 0 {
                ToolbarItem(placement: .primaryAction) {
                    HeaderButton {
                        _ = model.toggleChanges()
                    } label: {
                        ChangesIcon()
                        if changesRoom == Theme.Changes.button { Text(SessionBarTexts.changes) }
                    }
                    .help(SessionBarTexts.changesWithShortcut)
                    .accessibilityLabel(SessionBarTexts.changes)
                    .padding(.trailing, Theme.Changes.itemGap)
                }
                .withoutGlass()
            }
            if let status = item.status {
                ToolbarItem(placement: .primaryAction) { StatusPill(status: status) }.withoutGlass()
            }
            if model.ticketBeside != nil {
                ToolbarItem(placement: .primaryAction) {
                    HeaderButton {
                        _ = dialogs.toggleTicketPanel(in: model)
                    } label: {
                        Image(systemName: Theme.Panel.symbol)
                        Text(SessionBarTexts.hideTicket)
                    }
                    .help(SessionBarTexts.hideTicketWithShortcut)
                    .padding(.leading, Theme.Panel.hideGap)
                }
                .withoutGlass()
            }
        }
        if let cloudAgent, cloudAgent.number != nil {
            ToolbarItem(placement: .primaryAction) {
                LinkedTicketButton(model: model, agent: cloudAgent, openPage: openPage)
                    .padding(.trailing, Theme.Changes.itemGap)
            }
            .withoutGlass()
        }
        if let id = model.page.cloudAgent {
            ToolbarItem(placement: .primaryAction) {
                CloudSettingsButton {
                    let repository = model.cloud.source(of: id)?.repository
                    model.openCloudSettings(
                        on: repository.flatMap { try? GitLabProject(host: $0.host, path: $0.project) })
                }
                .padding(.trailing, Theme.Changes.itemGap)
            }
            .withoutGlass()
        }
        if model.page == .cloudSettings {
            ToolbarItem(placement: .primaryAction) {
                HeaderButton {
                    model.closeSettings()
                } label: {
                    Text(CommonTexts.close)
                }
                .help(SessionBarTexts.closeSettingsWithShortcut)
                .padding(.trailing, Theme.Changes.itemGap)
            }
            .withoutGlass()
        }
        if model.page == .appearance {
            ToolbarItem(placement: .primaryAction) {
                HeaderButton {
                    model.openCloudSettings()
                } label: {
                    Image(systemName: "cloud")
                    Text(SessionBarTexts.cloudAgents)
                }
                .help(SessionBarTexts.cloudAgentSettings)
                .padding(.trailing, Theme.Changes.itemGap)
            }
            .withoutGlass()
            ToolbarItem(placement: .primaryAction) {
                Button {
                    model.closeSettings()
                } label: {
                    SidebarButtonIcon(name: "xmark")
                }
                .help(SessionBarTexts.closeSettingsWithShortcut)
                .accessibilityLabel(SessionBarTexts.closeSettings)
            }
            .withoutGlass()
        }
        if let adding {
            ToolbarItem(placement: .primaryAction) {
                AddToTitleBar(isOfGoal: adding.goal != nil, isShort: isAddShort(to: adding.goal)) {
                    dialogs.sheet = .newTicket(in: adding.space, goal: adding.goal?.id)
                }
            }
            .withoutGlass()
        }
        if model.page == .activity {
            ToolbarItem(placement: .primaryAction) { ConnectionMark(model: model) }.withoutGlass()
        }
        if let unread = inbox?.unread, unread > 0 {
            ToolbarItem(placement: .primaryAction) {
                Tag(text: InboxTexts.unread(unread)).fixedSize().padding(.trailing, Theme.Changes.itemGap)
            }
            .withoutGlass()
        }
        if model.page.showsSession, let item, model.hasConversation(item.address) {
            ToolbarItem(placement: .primaryAction) { ConversationButton(model: model) }.withoutGlass()
        }
        ToolbarItem(placement: .primaryAction) { FullScreenButton(window: { model.host.container.window }) }
            .withoutGlass()
    }
}

/// « Nouveau ticket » above the tickets, and « Ajouter un ticket » above a goal, with its border.
private struct AddToTitleBar: View {
    let isOfGoal: Bool
    let isShort: Bool
    let action: () -> Void

    private var title: String { isOfGoal ? SessionBarTexts.addTicket : SessionBarTexts.newTicket }

    var body: some View {
        Group {
            if isOfGoal {
                HeaderButton(action: action) { label }
            } else {
                Button(action: action) {
                    HStack(spacing: Theme.NewTicket.iconGap) { label }
                        .font(Typeface.text(Theme.TextSize.body, .medium))
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, Theme.Page.backInset)
                        .frame(height: Theme.Page.backHeight)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .fixedSize()
            }
        }
        .help(title)
        .accessibilityLabel(title)
    }

    @ViewBuilder private var label: some View {
        Image(systemName: "plus").font(.system(size: Theme.NewTicket.icon, weight: .medium))
        if !isShort { Text(title) }
    }
}

/// Which session is shown, with its ticket.
private struct SessionTitle: View {
    let item: SessionItem
    let model: AppModel
    let dialogs: Dialogs
    /// The room of its text when there is no ticket.
    let width: CGFloat

    var body: some View {
        HStack(spacing: Theme.Bar.titleGap) {
            HStack(spacing: Theme.Bar.titleGap) {
                if item.isAgent {
                    AgentLogo(program: item.agent, isSelected: false)
                } else {
                    StatusIcon(status: item.status, size: Theme.Row.terminalIcon)
                }
                Text(item.title)
                    .font(Typeface.text(Theme.TextSize.body, .medium))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
            }
            .contentShape(.rect)
            .contextMenu { SessionActions(item: item, model: model, dialogs: dialogs) }
            .help("\(item.title)\n\(item.folder)")
            // Beside the terminal, the ticket says its number itself.
            if model.ticketBeside == nil, let row = model.ticket(of: item.address) { ticket(row) }
        }
        // Around the ticket too: the title gives up the room, never its button, as macOS hides an item that does not fit.
        .frame(maxWidth: width + Theme.Row.tile + Theme.Bar.titleGap, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, Theme.Bar.titleInset)
        // Else macOS gives the label of the button to the texts beside it.
        .accessibilityElement(children: .contain)
    }

    private func ticket(_ row: TicketList.Row) -> some View {
        HeaderButton {
            _ = dialogs.toggleTicketPanel(in: model)
        } label: {
            Text(verbatim: "#\(row.issue.iid)").font(Typeface.code(Theme.TextSize.label))
            Image(systemName: Theme.Panel.symbol)
        }
        .help(SessionBarTexts.showTicketBeside(row.issue.title))
        .accessibilityLabel(Text(verbatim: SessionBarTexts.showTicket(row.issue.iid, row.issue.title)))
    }
}

/// A button of the header, with an icon and a text.
struct HeaderButton<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: Label

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Page.backRadius)
        Button(action: action) {
            HStack(spacing: Theme.Page.backGap) { label }
                .font(Typeface.text(Theme.TextSize.body, .medium))
                .foregroundStyle(Theme.text)
                .padding(.horizontal, Theme.Page.backInset)
                .frame(height: Theme.Page.backHeight)
                .background(Theme.raised, in: shape)
                .overlay { shape.strokeBorder(Theme.border) }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .fixedSize()
    }
}

extension ToolbarContent {
    /// macOS 26 puts glass behind each item, which Pavonis does not want.
    @ToolbarContentBuilder func withoutGlass() -> some ToolbarContent {
        if #available(macOS 26, *) { sharedBackgroundVisibility(.hidden) } else { self }
    }
}

/// From the terminal of a session to its conversation, and back.
private struct ConversationButton: View {
    let model: AppModel

    var body: some View {
        let isRead = model.page == .conversation
        let label = isRead ? SessionBarTexts.terminal : SessionBarTexts.conversation
        Button {
            _ = model.toggleConversation()
        } label: {
            SidebarButtonIcon(name: isRead ? "apple.terminal" : "text.bubble")
        }
        .help(isRead ? SessionBarTexts.terminalWithShortcut : SessionBarTexts.conversationWithShortcut)
        .accessibilityLabel(label)
    }
}

private struct FullScreenButton: View {
    let window: () -> NSWindow?
    @State private var isFull = false

    var body: some View {
        let label = isFull ? SessionBarTexts.leaveFullScreen : SessionBarTexts.fullScreen
        Button {
            window()?.toggleFullScreen(nil)
        } label: {
            // A `Label` would get the size of the toolbar.
            Image(systemName: isFull ? "arrow.up.right.and.arrow.down.left" : "arrow.down.left.and.arrow.up.right")
                .font(.system(size: Theme.Bar.buttonIcon, weight: .medium))
                .imageScale(.medium)
                .foregroundStyle(Theme.muted)
        }
        .help(label)
        .accessibilityLabel(label)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { _ in
            isFull = true
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { _ in
            isFull = false
        }
    }
}

/// Below the terminal: where the session works, which program it is, and whether it can only be watched, with the button
/// to type in it.
/// Its height never changes: that would resize the terminal.
struct SessionFooter: View {
    let model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            if let item = model.selection.flatMap({ model.items[$0] }) {
                Theme.border.frame(height: Theme.Bar.line)
                HStack(spacing: Theme.Space.x4) {
                    if let branch = model.branch {
                        HStack(spacing: Theme.Bar.branchGap) {
                            BranchShape()
                                .stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                                .frame(width: Theme.Bar.branchIcon, height: Theme.Bar.branchIcon)
                            Text(branch).truncationMode(.middle)
                        }
                        .help(branch)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(SessionBarTexts.branch(branch))
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: Theme.Space.x3) {
                        if let program = item.program { Text(program) }
                        if item.isLive, model.host.phase == .live, model.host.access == .watching {
                            if item.program != nil { Text("·").accessibilityHidden(true) }
                            Label(
                                model.host.isUsedElsewhere ? SessionBarTexts.usedElsewhere : SessionBarTexts.readOnly,
                                systemImage: "eye"
                            )
                            .foregroundStyle(Theme.text)
                            Button(SessionBarTexts.typeHere) { model.write(in: item.address) }
                                .buttonStyle(CardButtonStyle())
                                .disabled(!model.canWrite(in: item.address))
                        }
                    }
                    .layoutPriority(1)
                }
                .lineLimit(1)
                .frame(height: Theme.Bar.footerText)
            }
            Spacer(minLength: 0)
        }
        .font(Typeface.code(Theme.TextSize.secondary))
        .foregroundStyle(Theme.muted)
        .padding(.horizontal, Theme.Bar.inset)
        .frame(height: Theme.Bar.footer)
        .background(Theme.surface)
    }
}

/// A branch, on the same 16 x 16 grid as `StatusShape`.
struct BranchShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for (x, y) in [(3.5, 3.0), (3.5, 13.0), (11.5, 5.0)] {
            path.addEllipse(in: CGRect(x: x - 1.8, y: y - 1.8, width: 3.6, height: 3.6))
        }
        path.move(to: CGPoint(x: 3.5, y: 4.8))
        path.addLine(to: CGPoint(x: 3.5, y: 11.2))
        path.move(to: CGPoint(x: 11.2, y: 6.8))
        path.addQuadCurve(to: CGPoint(x: 3.5, y: 11.2), control: CGPoint(x: 10.5, y: 9.4))
        return path.applying(CGAffineTransform(scaleX: rect.width / 16, y: rect.height / 16))
    }
}
