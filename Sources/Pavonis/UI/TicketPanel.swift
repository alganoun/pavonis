import GitLab
import HerdrCore
import SwiftUI

/// The ticket of the shown session, beside its terminal. Read-only, and it never takes the keys by itself.
struct TicketPanel: View {
    let row: TicketList.Row
    let space: Space
    let model: AppModel
    let openPage: (URL) -> Void
    /// Starts an agent on this ticket.
    let launch: () -> Void

    /// Comments are read again when one of these changes.
    private struct Reading: Equatable {
        let iid: Int
        let readAt: Date?
    }

    private var issue: Issue { row.issue }
    private var entry: SpaceTickets.Entry? { model.tickets.entries[space.id] }

    var body: some View {
        let project = issue.projectPage ?? issue.webUrl
        let agents = model.agents(on: issue.iid)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                place
                Text(verbatim: issue.title)
                    .font(Typeface.text(Theme.TextSize.section, .semibold))
                    .tracking(Theme.Page.titleTracking)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, Theme.Panel.titleTop)
                facts.padding(.top, Theme.Panel.factsTop)
                labels
                if let description = issue.description, !description.isEmpty {
                    MarkdownView(text: description, page: project).padding(.top, Theme.Panel.textTop)
                }
                section(GitLabTexts.linkedAgents) {
                    CloudSettingsButton { model.openCloudSettings(on: entry?.settings.project) }
                }
                VStack(spacing: Theme.Panel.sectionGap) {
                    Button(action: launch) { LaunchAgentLabel().frame(maxWidth: .infinity) }
                        .buttonStyle(PrimaryButtonStyle(height: Theme.LaunchAgent.panelButton))
                        .disabled(!model.isOnline)
                    if !agents.isEmpty {
                        VStack(spacing: Theme.Page.valueGap) {
                            ForEach(agents) { agent in
                                AgentCard(item: agent) { model.show(session: agent.address) }
                            }
                        }
                    }
                }
                .padding(.top, Theme.Panel.sectionGap)
                section(CommentTexts.comments)
                TicketComments(discussion: entry?.discussions[issue.iid], project: project, isCompact: true) {
                    model.tickets.readComments(of: issue.iid, in: space.id)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Panel.inset)
            .padding(.top, Theme.Panel.top)
            .padding(.bottom, Theme.Panel.bottom)
        }
        .font(Typeface.text(Theme.TextSize.body))
        .environment(\.markdownStyle, .panel)
        .environment(\.uploads, UploadReader(tickets: model.tickets, space: space.id))
        .environment(\.openURL, OpenURLAction { follow($0) })
        .overlay(alignment: .leading) { Theme.border.frame(width: Theme.Bar.line) }
        // Under the line. A scroll view that touches the title bar would draw its text behind the title.
        .padding(.top, Theme.Bar.line)
        .background(Theme.surface)
        .onChange(of: Reading(iid: issue.iid, readAt: entry?.tickets?.readAt), initial: true) {
            model.tickets.readComments(of: issue.iid, in: space.id)
        }
        // A text selected here had the keys. Under another page, the terminal must not take them.
        .onDisappear { DispatchQueue.main.async { if model.page == .agents { model.host.takeKeyboardIfFree() } } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(TicketPageTexts.ticket(issue.iid))
    }

    /// Where the ticket is on GitLab.
    private var place: some View {
        HStack(spacing: Theme.Page.valueGap) {
            Button {
                if let page = issue.page { openPage(page) }
            } label: {
                HStack(spacing: Theme.Page.agentGap) {
                    Text(verbatim: TicketPageTexts.reference(issue.iid))
                    Image(systemName: "arrow.up.right.square")
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(issue.page == nil)
            .fixedSize()
            .help(GitLabTexts.openInGitLab)
            .accessibilityLabel(TicketPageTexts.openTicketInGitLab(issue.iid))
            Spacer(minLength: 0)
            if let path = entry?.settings.project.path {
                Text(verbatim: path).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle).help(path)
            }
        }
        .font(Typeface.text(Theme.TextSize.label))
    }

    private var facts: some View {
        HStack(alignment: .top, spacing: Theme.Page.valueGap) {
            HStack(spacing: Theme.Page.valueGap) {
                TicketStatusIcon(group: row.group)
                Text(row.group.title)
            }
            .frame(minHeight: Theme.Page.stateHeight)
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: Theme.Page.valueGap) {
                if issue.assignees.isEmpty { Text(GitLabTexts.nobody).foregroundStyle(Theme.muted) }
                ForEach(issue.assignees) { person in
                    HStack(spacing: Theme.Page.valueGap) {
                        Avatar(people: [person])
                        Text(verbatim: person.name)
                    }
                }
            }
            .frame(minHeight: Theme.Page.stateHeight)
        }
        .lineLimit(1)
    }

    @ViewBuilder private var labels: some View {
        let names =
            [row.type.map { LabelMeaning.type($0).title }].compactMap(\.self)
            + row.projects.map { LabelRules.shortName($0.name) } + row.labels.map(\.name)
        if !names.isEmpty {
            Wrapping(spacing: Theme.Page.valueGap) {
                ForEach(names.indices, id: \.self) { Tag(text: names[$0]) }
            }
            .padding(.top, Theme.Panel.labelsTop)
        }
    }

    @ViewBuilder private func section(
        _ title: String, @ViewBuilder trailing: () -> some View = { EmptyView() }
    ) -> some View {
        Theme.border.frame(height: Theme.Bar.line)
            .padding(.top, Theme.Panel.lineTop)
            .padding(.bottom, Theme.Panel.lineBottom)
        Text(title)
            .font(Typeface.text(Theme.TextSize.card, .semibold))
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading)
            // The button is higher than the title, and moves nothing.
            .overlay(alignment: .trailing) { trailing() }
    }

    private func follow(_ url: URL) -> OpenURLAction.Result {
        switch model.tickets.destination(of: url, in: space.id) {
        case .page(let page): model.show(page, in: space)
        case .web(let url): openPage(url)
        case .nowhere: break
        }
        return .handled
    }
}
