import Git
import GitLab
import SwiftUI

/// Whether a merge request can be merged, and what it changes. Nothing here changes it: « Préparer la fusion » opens
/// the sheet that does.
struct RequestPage: View {
    /// As it was read last.
    let request: MergeRequest
    let reading: RequestReading
    /// The tickets of the list that it is about, each with the agents that are on it.
    let tickets: [(row: TicketList.Row, agents: [SessionItem])]
    /// The web address of the project.
    let project: URL
    /// False while something else in the window has the keyboard, such as the space selector.
    let takesKeys: Bool
    let openPage: (URL) -> Void
    let copy: (String) -> Void
    let openTicket: (Int) -> Void
    /// Shows the terminal of an agent.
    let show: (String) -> Void
    let retry: () -> Void
    let back: () -> Void
    /// Opens the sheet of the merge. Nil while it cannot be prepared: the switch is off, or it is not open.
    let prepareMerge: (() -> Void)?
    @State private var tab = Tab.overview

    private enum Tab: Equatable {
        case overview
        /// From the row where a file starts.
        case diff(from: Int)
    }

    var body: some View {
        VStack(spacing: 0) {
            bar
            Theme.border.frame(height: Theme.Bar.line)
            switch tab {
            case .overview: overview
            case .diff(let row): diff(from: row)
            }
        }
        // Under the line. A scroll view that touches the title bar would draw its text behind the title.
        .padding(.top, Theme.Bar.line)
        .background(Theme.surface)
    }

    private var bar: some View {
        HStack(spacing: Theme.Request.barGap) {
            SegmentedSwitch(
                choices: [
                    .init(value: false, title: MergeRequestTexts.overview),
                    .init(value: true, title: MergeRequestTexts.diff),
                ],
                chosen: tab != .overview, height: Theme.Tickets.stagesHeight, chosenHeight: Theme.Tickets.stageChosen
            ) { isDiff in
                if isDiff != (tab != .overview) { tab = isDiff ? .diff(from: 0) : .overview }
            }
            .frame(width: Theme.Request.switchWidth)
            Text(verbatim: "!\(request.iid) → \(request.targetBranch)")
                .font(Typeface.code(Theme.TextSize.label))
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
            if let prepareMerge {
                Button(action: prepareMerge) {
                    Label {
                        Text(MergeTexts.prepare)
                    } icon: {
                        MergeRequestShape()
                            .stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                            .frame(width: Theme.Request.icon, height: Theme.Request.icon)
                    }
                }
                .buttonStyle(CardButtonStyle(isMain: true))
                .fixedSize()
            }
        }
        .padding(.horizontal, Theme.Request.barInset)
        .frame(height: Theme.Request.bar)
    }

    // MARK: The diff

    @ViewBuilder private func diff(from row: Int) -> some View {
        if let diff = reading.diff, !diff.text.rows.isEmpty {
            DiffView(
                diff: diff, place: nil, start: row, takesKeys: takesKeys, keep: { _ in }, copy: copy,
                leave: { tab = .overview })
        } else {
            FileMessage(text: noDiff)
                .background { if takesKeys { PageKeys { if $0 == .back { tab = .overview } } } }
        }
    }

    private var noDiff: String {
        if let problem = reading.problem { return GitLabTexts.problem(problem.title) }
        guard reading.details != nil else { return MergeRequestTexts.readingDiff }
        return reading.files == nil
            ? MergeRequestTexts.filesNotGiven
            : MergeRequestTexts.changesNoFile
    }

    // MARK: The overview

    private var overview: some View {
        // No size of its own: else the page would ask the window to be as tall as its text.
        GeometryReader { area in
            let isNarrow = area.size.width < Theme.Page.narrow
            HStack(alignment: .top, spacing: 0) {
                column(isNarrow: isNarrow)
                if !isNarrow {
                    Theme.border.frame(width: Theme.Bar.line)
                    ScrollView {
                        panel
                            .padding(.horizontal, Theme.Page.panelInset)
                            .padding(.top, Theme.Page.panelTop)
                            .padding(.bottom, Theme.Page.bottom)
                    }
                    .frame(width: Theme.Page.panel - Theme.Bar.line)
                }
            }
        }
    }

    private func column(isNarrow: Bool) -> some View {
        PageColumn(top: Theme.Request.top, takesKeys: takesKeys, back: back) {
            HStack(spacing: Theme.Request.stateGap) {
                Tag(text: request.stateTitle)
                Text(verbatim: MergeRequestTexts.kindAndNumber(request.iid))
                    .font(Typeface.text(Theme.Page.text))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
            }
            Text(verbatim: request.title)
                .font(Typeface.text(Theme.TextSize.page, .semibold))
                .tracking(Theme.Page.titleTracking)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, Theme.Page.titleTop)
            branches.padding(.top, Theme.Request.branchTop)
            if isNarrow { panel.padding(.top, Theme.Page.sectionTop) }
            if let description = request.description, !description.isEmpty {
                heading(MergeRequestTexts.summary).padding(.top, Theme.Request.summaryTop)
                MarkdownView(text: description, page: project).padding(.top, Theme.Page.textTop)
            }
            checks
            if let problem = reading.problem {
                ReadProblem(problem: problem, retry: retry).padding(.top, Theme.Request.cardTop)
            } else if reading.details == nil {
                note(MergeRequestTexts.readingDetails).padding(.top, Theme.Request.cardTop)
            }
            files
        }
    }

    private var branches: some View {
        HStack(spacing: Theme.Bar.branchGap) {
            BranchShape()
                .stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                .frame(width: Theme.Bar.branchIcon, height: Theme.Bar.branchIcon)
                .accessibilityHidden(true)
            Text(verbatim: "\(request.sourceBranch) → \(request.targetBranch)")
                .font(Typeface.code(Theme.TextSize.label))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Theme.muted)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(MergeRequestTexts.branches(from: request.sourceBranch, to: request.targetBranch))
    }

    /// The pipeline, then each thing that GitLab still asks for.
    @ViewBuilder private var checks: some View {
        if let details = reading.details {
            if let pipeline = details.pipeline {
                PipelineCard(pipeline: pipeline, jobs: details.jobs, openPage: openPage)
                    .padding(.top, Theme.Request.cardTop)
            }
            VStack(alignment: .leading, spacing: Theme.Request.checkGap) {
                if details.pipeline == nil, request.state == "opened" {
                    CheckRow(words: PipelineTexts.noPipeline, isDone: false)
                }
                if let approvals = details.approvals, let words = approvals.words {
                    let isDone = approvals.left == 0
                    let approved = Set(approvals.people.map(\.id))
                    CheckRow(
                        words: words, isDone: isDone,
                        people: isDone
                            ? approvals.people : (request.reviewers ?? []).filter { !approved.contains($0.id) })
                }
                if let words = request.missing(approvals: details.approvals) {
                    CheckRow(words: words, isDone: request.readiness == .ready)
                }
            }
            .padding(.top, Theme.Request.checksTop)
        }
    }

    @ViewBuilder private var files: some View {
        if let files = reading.files {
            heading(MergeRequestTexts.changedFiles).padding(.top, Theme.Request.filesTop)
            if files.isEmpty { note(MergeRequestTexts.noFile).padding(.top, Theme.Page.sectionGap) }
            LazyVStack(spacing: 0) {
                ForEach(files) { file in
                    RequestFileRow(file: file, isLeftOut: reading.leftOut.contains(file.path)) {
                        tab = .diff(from: reading.row(of: file.path))
                    }
                }
            }
            .padding(.top, Theme.Request.filesBottom)
        } else if reading.details != nil {
            note(MergeRequestTexts.filesNotGiven).padding(.top, Theme.Request.filesTop)
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(Typeface.text(Theme.TextSize.card, .semibold)).accessibilityAddTraits(.isHeader)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(Typeface.text(Theme.TextSize.body)).foregroundStyle(Theme.muted)
    }

    // MARK: Beside the text

    private var panel: some View {
        VStack(alignment: .leading, spacing: 0) {
            PanelTitle(text: MergeRequestTexts.participants).padding(.bottom, Theme.Page.panelTitleBottom)
            PanelProperty(name: MergeRequestTexts.author) { people([request.author].compactMap(\.self)) }
            PanelProperty(name: MergeRequestTexts.reviewers) { people(request.reviewers ?? []) }
            if !tickets.isEmpty {
                Theme.border.frame(height: Theme.Bar.line).padding(.vertical, Theme.Page.panelGap)
                PanelTitle(text: tickets.count == 1 ? MergeRequestTexts.linkedTicket : MergeRequestTexts.linkedTickets)
                ForEach(tickets, id: \.row.id) { ticket in
                    linked(ticket.row, ticket.agents.first).padding(.top, Theme.Request.ticketTop)
                }
            }
        }
        .font(Typeface.text(Theme.TextSize.body))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func people(_ people: [Person]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Page.valueGap) {
            if people.isEmpty { Text(GitLabTexts.nobody) }
            ForEach(people) { person in
                HStack(spacing: Theme.Page.valueGap) {
                    Avatar(people: [person])
                    Text(verbatim: person.name)
                }
            }
        }
    }

    @ViewBuilder private func linked(_ row: TicketList.Row, _ agent: SessionItem?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                openTicket(row.issue.iid)
            } label: {
                VStack(alignment: .leading, spacing: Theme.Request.ticketGap) {
                    Text(verbatim: "#\(row.issue.iid)")
                        .font(Typeface.code(Theme.TextSize.label))
                        .foregroundStyle(Theme.muted)
                    Text(verbatim: row.issue.title)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(Text(verbatim: MergeRequestTexts.openTicket(row.issue.iid)))
            .accessibilityLabel(Text(verbatim: MergeRequestTexts.spokenTicket(row.issue.iid, row.issue.title)))
            if let agent {
                Button {
                    show(agent.address)
                } label: {
                    Label(ActivityTexts.resume, systemImage: "apple.terminal")
                }
                .buttonStyle(CardButtonStyle())
                .help(MergeRequestTexts.showTerminal(of: agent.title))
                .padding(.top, Theme.Request.resumeTop)
            }
        }
    }
}

/// One thing that a merge request has or still asks for.
struct CheckRow: View {
    let words: String
    let isDone: Bool
    var people: [Person] = []

    var body: some View {
        HStack(spacing: 0) {
            Group {
                if isDone {
                    Image(systemName: "checkmark")
                        .font(.system(size: Theme.Request.dot, weight: .bold))
                        .foregroundStyle(Theme.working)
                } else {
                    Circle().strokeBorder(Theme.muted, lineWidth: Theme.Request.dotLine)
                }
            }
            .frame(width: Theme.Request.dot, height: Theme.Request.dot)
            Text(verbatim: words)
                .font(Typeface.text(Theme.Page.text))
                .foregroundStyle(Theme.rowText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, Theme.Request.checkTextX - Theme.Request.dot)
            Spacer(minLength: Theme.Space.x3)
            HStack(spacing: Theme.Space.x1) { ForEach(people) { Avatar(people: [$0]) } }
        }
        .frame(minHeight: Theme.Tickets.avatar)
        .accessibilityElement(children: .combine)
    }
}

/// A file of a merge request. A click shows its diff.
private struct RequestFileRow: View {
    let file: ChangedFile
    let isLeftOut: Bool
    let open: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: Theme.Bar.branchGap) {
                Image(systemName: "doc")
                    .font(.system(size: Theme.Files.icon))
                    .frame(width: Theme.Bar.branchIcon)
                Text(verbatim: file.shownPath)
                    .font(Typeface.code(Theme.TextSize.label))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(file.shownPath)
                Spacer(minLength: Theme.Space.x3)
                if isLeftOut {
                    Text(MergeRequestTexts.diffMissing)
                        .font(Typeface.text(Theme.TextSize.label)).foregroundStyle(Theme.muted)
                } else {
                    LineCounts(added: file.added, removed: file.removed)
                }
                Image(systemName: "chevron.right").font(.system(size: Theme.TextSize.secondary, weight: .semibold))
            }
            .foregroundStyle(Theme.rowText)
            .frame(height: Theme.Request.file)
            .background(isHovered ? Theme.hover : .clear)
            .overlay(alignment: .bottom) { Theme.border.frame(height: Theme.Bar.line) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

// MARK: Title bar

/// The way back, the ticket, then the merge request and what its changes add up to.
struct RequestTitle: View {
    let request: MergeRequest
    let ticket: TicketList.Row?
    let counts: (added: Int, removed: Int)?
    /// What the back button goes to.
    let behind: String
    let width: CGFloat
    let back: () -> Void

    var body: some View {
        let button = Theme.Space.x6
        HStack(spacing: Theme.Bar.titleGap) {
            Button(action: back) {
                Image(systemName: "arrow.left")
                    .font(.system(size: Theme.iconSize, weight: .medium))
                    .foregroundStyle(Theme.muted)
                    .frame(width: button, height: button)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(MergeRequestTexts.backWithShortcut(to: behind))
            .accessibilityLabel(GitLabTexts.back(to: behind))
            if let ticket {
                TicketStatusIcon(group: ticket.group).help(ticket.group.title)
                Text(verbatim: "#\(ticket.issue.iid)")
                    .font(Typeface.code(Theme.TextSize.body))
                    .foregroundStyle(Theme.muted)
                    .fixedSize()
                Image(systemName: "chevron.right")
                    .font(.system(size: Theme.TextSize.secondary, weight: .medium))
                    .foregroundStyle(Theme.muted)
                    .accessibilityHidden(true)
            }
            RequestIcon(state: request.state)
            Text(verbatim: request.title)
                .font(Typeface.text(Theme.TextSize.body, .medium))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(request.title)
            if let counts, width >= Theme.Request.countedTitle {
                LineCounts(added: counts.added, removed: counts.removed)
            }
        }
        .frame(maxWidth: width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, Theme.Bar.titleInset)
        // Else macOS gives the label of the button to the texts beside it.
        .accessibilityElement(children: .contain)
    }
}
