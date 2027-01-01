import CloudAgents
import GitLab
import SwiftUI

/// The page of one cloud agent: what it said last, and beside that its links, its history and the labels of its
/// ticket. An agent that waits is answered under its comment.
struct CloudAgentPage: View {
    let model: AppModel
    let id: CloudAgent.ID
    /// False while something else in the window has the keyboard, such as the space selector.
    let takesKeys: Bool
    let openPage: (URL) -> Void
    @FocusState private var isAnswering: Bool

    var body: some View {
        Group {
            if let source = model.cloud.source(of: id), let agent = model.cloud.agent(id) {
                page(agent, of: source)
            } else {
                FileMessage(text: CloudAgentTexts.isNoLongerFollowed)
                    .background {
                        if takesKeys { PageKeys(leavesList: true) { if $0 == .back { back() } } }
                    }
            }
        }
        // Under the line. A scroll view that touches the title bar would draw its text behind the title.
        .padding(.top, Theme.Bar.line)
        .background(Theme.surface)
        .overlay(alignment: .top) { Theme.border.frame(height: Theme.Bar.line) }
        .environment(\.openURL, OpenURLAction { open($0) })
        .task(id: id) { await model.cloud.refresh(id) }
    }

    private func back() {
        model.page = .agents
        model.host.takeKeyboard()
    }

    /// Only a page of the web: the addresses and the comments come from the server.
    @discardableResult private func open(_ url: URL) -> OpenURLAction.Result {
        if url.isWebPage { openPage(url) }
        return .handled
    }

    private func page(_ agent: CloudAgent, of source: CloudFollowing.Source) -> some View {
        // No size of its own: else the page would ask the window to be as tall as its text.
        GeometryReader { area in
            let isNarrow = area.size.width < Theme.Page.narrow
            HStack(alignment: .top, spacing: 0) {
                column(agent, of: source, height: isNarrow ? nil : area.size.height)
                if !isNarrow {
                    Theme.border.frame(width: Theme.Bar.line)
                    ScrollView {
                        panel(agent)
                            .padding(.horizontal, Theme.Cloud.panelInset)
                            .padding(.top, Theme.Cloud.panelTop)
                            .padding(.bottom, Theme.Page.bottom)
                    }
                    .frame(width: Theme.Cloud.panel - Theme.Bar.line)
                }
            }
        }
    }

    /// With its height when the answer goes at its bottom. Nil in a narrow window, where the panel is under it.
    private func column(_ agent: CloudAgent, of source: CloudFollowing.Source, height: CGFloat?) -> some View {
        PageColumn(
            top: Theme.Cloud.top, margin: Theme.Cloud.margin, takesKeys: takesKeys, leavesList: true,
            minHeight: height, back: back
        ) {
            HStack(spacing: Theme.Cloud.iconGap) {
                CloudStatusIcon(status: agent.status)
                Text(agent.status.words)
                Spacer(minLength: Theme.Space.x3)
                Text(source.pageLine)
                    .font(Typeface.text(Theme.TextSize.label))
                    .foregroundStyle(Theme.muted)
                    .help(source.help)
            }
            .font(Typeface.text(Theme.Page.text, .semibold))
            .foregroundStyle(agent.status.color)
            .lineLimit(1)
            .frame(height: Theme.Cloud.line)
            Text(verbatim: agent.name)
                .font(Typeface.text(Theme.Cloud.title, .semibold))
                .tracking(Theme.Cloud.titleTracking)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, Theme.Cloud.titleTop)
            HStack(spacing: Theme.Space.x2) {
                if let number = agent.number {
                    Image(systemName: "ticket").accessibilityHidden(true)
                    Text(verbatim: number).layoutPriority(1)
                }
                Text(verbatim: agent.repository.project)
                    .truncationMode(.middle)
                    .help(agent.repository.project)
            }
            .font(Typeface.text(Theme.Page.text))
            .foregroundStyle(Theme.muted)
            .lineLimit(1)
            .frame(height: Theme.Cloud.line)
            .padding(.top, Theme.Cloud.numberTop)
            if let advice = source.advice(for: agent) {
                CloudAdviceView(advice: advice) { model.act(on: $0) }.padding(.top, Theme.Cloud.cardTop)
            }
            card(agent).padding(.top, Theme.Cloud.cardTop)
            if source.takesMessage(agent) {
                Spacer(minLength: Theme.Cloud.replyTop).frame(maxHeight: height == nil ? Theme.Cloud.replyTop : nil)
                CloudAnswerField(cloud: model.cloud, agent: agent, source: source, focus: $isAnswering)
            }
            if height == nil { panel(agent).padding(.top, Theme.Page.sectionTop) }
        }
    }

    // MARK: The last comment

    private func card(_ agent: CloudAgent) -> some View {
        let waits = agent.status == .needsInput
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.row)
        return VStack(alignment: .leading, spacing: 0) {
            if let message = agent.lastMessage {
                HStack(spacing: Theme.Page.headerIconGap) {
                    Image(systemName: "bubble.left")
                        .foregroundStyle(waits ? Theme.waiting : Theme.muted)
                        .accessibilityHidden(true)
                    Text(agent.messageTitle)
                        .font(Typeface.text(Theme.TextSize.body, .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: Theme.Space.x3)
                    if let date = message.date {
                        Text(date.dayAndTime)
                            .font(Typeface.text(Theme.TextSize.label))
                            .foregroundStyle(Theme.muted)
                            .help(date.longDayAndTime)
                            .layoutPriority(1)
                    }
                }
                .lineLimit(1)
                .frame(height: Theme.Cloud.line)
                MarkdownView(text: message.text, page: agent.projectPage)
                    .environment(\.uploads, uploads(of: agent))
                    .padding(.top, Theme.Cloud.cardTextTop)
            } else {
                Text(agent.id.service == .gitLab ? CloudAgentTexts.noCommentYet : CloudAgentTexts.noMessage)
                    .foregroundStyle(Theme.muted)
            }
        }
        .padding(.horizontal, Theme.Cloud.cardInset)
        .padding(.top, Theme.Cloud.cardHeaderTop)
        .padding(.bottom, Theme.Cloud.cardInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(waits ? Theme.Cloud.waitingCard : Theme.raised, in: shape)
        .overlay { shape.strokeBorder(waits ? Theme.Cloud.waitingCardEdge : Theme.border) }
    }

    /// The images of a comment are read with the project of the current space, when it is the one of the agent. Without
    /// it, they are said to be unreadable.
    private func uploads(of agent: CloudAgent) -> UploadReader? {
        guard let space = model.currentSpace?.id, let project = model.tickets.entries[space]?.settings.project,
            project == (try? GitLabProject(host: agent.repository.host, path: agent.repository.project))
        else { return nil }
        return UploadReader(tickets: model.tickets, space: space)
    }

    // MARK: Beside the comment

    private func panel(_ agent: CloudAgent) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            heading(CloudAgentTexts.links)
            links(agent).padding(.top, Theme.Cloud.linksTop)
            separator
            heading(CloudAgentTexts.history)
            history(agent)
            if agent.id.service == .gitLab {
                separator
                labels(agent)
            }
        }
        .font(Typeface.text(Theme.TextSize.body))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func labels(_ agent: CloudAgent) -> some View {
        heading(CloudAgentTexts.ticketLabels)
        Wrapping(spacing: Theme.Cloud.labelGap) {
            ForEach(agent.labels, id: \.self) {
                Tag(text: $0, font: Typeface.code(Theme.TextSize.label), height: Theme.Cloud.label)
            }
        }
        .padding(.top, Theme.Cloud.labelsTop)
        if let line = agent.triggerLine {
            Text(line)
                .font(Typeface.text(Theme.TextSize.label))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Theme.Cloud.labelsTop)
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(Typeface.text(Theme.Page.text, .semibold))
            .frame(height: Theme.Cloud.line)
            .accessibilityAddTraits(.isHeader)
    }

    private var separator: some View {
        Theme.border.frame(height: Theme.Bar.line)
            .padding(.top, Theme.Cloud.lineTop)
            .padding(.bottom, Theme.Cloud.lineBottom)
    }

    private func links(_ agent: CloudAgent) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let number = agent.number {
                link(CloudAgentTexts.ticket(number), to: agent.webURL) { Image(systemName: "ticket") }
            } else {
                link(CloudAgentTexts.agentInCursor, to: agent.webURL) { Image(systemName: "shippingbox") }
            }
            if let title = agent.changeTitle, let url = agent.changeURL {
                link(title, to: url) { drawn(MergeRequestShape()) }
            }
            if let branch = agent.branch {
                linkRow {
                    drawn(BranchShape())
                } text: {
                    Text(verbatim: branch)
                        .font(Typeface.code(Theme.TextSize.label))
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .help(branch)
                }
                .foregroundStyle(Theme.muted)
            }
        }
    }

    private func drawn(_ shape: some Shape) -> some View {
        shape.stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
            .frame(width: Theme.Bar.branchIcon, height: Theme.Bar.branchIcon)
    }

    private func link(_ title: String, to url: URL, @ViewBuilder icon: () -> some View) -> some View {
        Button {
            open(url)
        } label: {
            linkRow(icon: icon) {
                HStack(spacing: Theme.Page.agentGap) {
                    Text(verbatim: title)
                    Image(systemName: "arrow.up.right.square")
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!url.isWebPage)
        .help(url.absoluteString)
        .accessibilityLabel(title)
    }

    private func linkRow(@ViewBuilder icon: () -> some View, @ViewBuilder text: () -> some View) -> some View {
        HStack(spacing: 0) {
            icon().frame(width: Theme.Cloud.icon).accessibilityHidden(true)
            text().padding(.leading, Theme.Cloud.textX - Theme.Cloud.icon)
        }
        .lineLimit(1)
        .frame(height: Theme.Cloud.link)
    }

    @ViewBuilder private func history(_ agent: CloudAgent) -> some View {
        let days = agent.historyDays
        if days.isEmpty {
            Text(CloudAgentTexts.noKnownChange).foregroundStyle(Theme.muted).padding(.top, Theme.Cloud.captionTop)
        }
        ForEach(days) { day in
            Text(day.caption)
                .font(Typeface.text(Theme.TextSize.label))
                .foregroundStyle(Theme.muted)
                .frame(height: Theme.Cloud.caption)
                .padding(.top, Theme.Cloud.captionTop)
            VStack(spacing: 0) {
                ForEach(day.steps.indices, id: \.self) { step(day.steps[$0], follows: $0 > 0) }
            }
            .padding(.top, Theme.Cloud.stepsTop)
        }
    }

    private func step(_ step: CloudAgent.Step, follows: Bool) -> some View {
        HStack(spacing: 0) {
            CloudStatusIcon(status: step.status).frame(width: Theme.Cloud.icon)
            Text(step.status.words)
                .font(Typeface.text(Theme.TextSize.body, step.status == .needsInput ? .semibold : .regular))
                .foregroundStyle(step.status.color)
                .padding(.leading, Theme.Cloud.textX - Theme.Cloud.icon)
            Spacer(minLength: Theme.Space.x2)
            Text(step.date.clockTime)
                .font(Typeface.text(Theme.TextSize.label))
                .monospacedDigit()
                .foregroundStyle(Theme.muted)
                .help(step.date.longDayAndTime)
        }
        .lineLimit(1)
        .frame(height: Theme.Cloud.step)
        // Between its icon and the one above.
        .overlay(alignment: .topLeading) {
            if follows {
                Theme.border.frame(width: Theme.Bar.line, height: Theme.Cloud.stepLine)
                    .offset(x: (Theme.Cloud.icon - Theme.Bar.line) / 2, y: -Theme.Cloud.stepLine / 2)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The steps of a history that were on one day.
struct HistoryDay: Equatable, Identifiable {
    let caption: String
    var steps: [CloudAgent.Step]

    var id: Date { steps.first?.date ?? .distantPast }
}

extension CloudAgent {
    /// Above its last comment, or its last message in Cursor.
    var messageTitle: String {
        let title = id.service == .gitLab ? CloudAgentTexts.lastComment : CloudAgentTexts.lastMessage
        return [title, lastMessage?.author].compactMap(\.self).joined(separator: " · ")
    }

    /// Its merge request, by the number at the end of its address. Nil without one. GitHub calls it a pull request.
    var changeTitle: String? {
        guard let changeURL, let number = Int(changeURL.lastPathComponent) else { return nil }
        let isOfGitHub = changeURL.deletingLastPathComponent().lastPathComponent == "pull"
        return isOfGitHub ? CloudAgentTexts.pullRequest(number) : CloudAgentTexts.mergeRequest(number)
    }

    /// The web address of its project, to which the links of its comments can be relative.
    var projectPage: URL {
        if id.service == .cursor {
            return URL(string: "https://\(repository.host)/\(repository.project)") ?? webURL
        }
        let address = webURL.absoluteString
        guard let pages = address.range(of: "/-/", options: .backwards) else { return webURL }
        return URL(string: String(address[..<pages.lowerBound])) ?? webURL
    }

    var historyDays: [HistoryDay] {
        history.reduce(into: []) { days, step in
            if let last = days.last, Calendar.current.isDate(step.date, inSameDayAs: last.id) {
                days[days.count - 1].steps.append(step)
            } else {
                let day = Calendar.current.isDateInToday(step.date) ? CloudAgentTexts.today : step.date.shortDay
                days.append(HistoryDay(caption: days.isEmpty ? CloudAgentTexts.inLocalTime(day) : day, steps: [step]))
            }
        }
    }

    /// When the user last asked for this agent.
    var triggerLine: String? {
        startedAt.map {
            // The date goes to the next line whole.
            let date = $0.dayAndTime.replacing(" ", with: "\u{a0}")
            return Calendar.current.isDateInToday($0)
                ? CloudAgentTexts.triggeredToday(at: date) : CloudAgentTexts.triggered(on: date)
        }
    }
}

// MARK: Title bar

/// Where the open agent is, in place of the title of the session.
struct CloudTitle: View {
    let service: CloudService
    let width: CGFloat

    var body: some View {
        HStack(spacing: Theme.Bar.titleGap) {
            Image(systemName: "cloud")
                .font(.system(size: Theme.iconSize, weight: .medium))
                .foregroundStyle(Theme.muted)
                .accessibilityHidden(true)
            Text(CloudAgentTexts.myCloudAgents)
                .font(Typeface.text(Theme.TextSize.body, .medium))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .truncationMode(.tail)
            // The title gives up its room, never a button: macOS hides an item that does not fit.
            if width >= Theme.Cloud.chippedTitle {
                Image(systemName: "chevron.right")
                    .font(.system(size: Theme.TextSize.secondary, weight: .medium))
                    .foregroundStyle(Theme.muted)
                    .accessibilityHidden(true)
                CloudServiceChip(service: service)
            }
        }
        .frame(maxWidth: width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, Theme.Bar.titleInset)
        .accessibilityElement(children: .combine)
    }
}

/// « Ticket lié »: the ticket of an agent, in Pavonis when the current space lists it, else in the browser.
struct LinkedTicketButton: View {
    let model: AppModel
    let agent: CloudAgent
    let openPage: (URL) -> Void

    var body: some View {
        HeaderButton {
            follow()
        } label: {
            Image(systemName: "ticket")
            Text(CloudAgentTexts.linkedTicket)
        }
        .help(CloudAgentTexts.openTicket(agent.id.key))
    }

    func follow() {
        if let space = model.currentSpace,
            case .page(let page) = model.tickets.destination(of: agent.webURL, in: space.id)
        {
            model.show(page, in: space)
        } else if agent.webURL.isWebPage {
            openPage(agent.webURL)
        }
    }
}
