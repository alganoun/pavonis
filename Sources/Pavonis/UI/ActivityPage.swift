import HerdrCore
import SwiftUI

/// The agents of every space: a card for each one that waits for an answer, then the others by what they do.
struct ActivityPage: View {
    let model: AppModel
    /// False while something else in the window has the keyboard, such as the space selector.
    let takesKeys: Bool

    var body: some View {
        let waitingSpaces = Set(model.activity.waiting.compactMap(\.space?.id)).sorted()
        // The durations move by themselves, only while this page is there.
        TimelineView(.periodic(from: .now, by: 30)) { time in
            PageColumn(
                top: Theme.Activity.top, margin: Theme.Activity.margin, takesKeys: takesKeys, leavesList: true,
                back: { model.toggleActivity() }
            ) {
                content(model.activity, at: time.date)
            }
        }
        // Under the line. A scroll view that touches the title bar would draw its text behind the title.
        .padding(.top, Theme.Bar.line)
        .background(Theme.surface)
        .overlay(alignment: .top) { Theme.border.frame(height: Theme.Bar.line) }
        // A card shows the number of a ticket, of a space that may not have been on screen yet.
        .task(id: waitingSpaces) { for space in waitingSpaces { model.tickets.readIfDue(space) } }
    }

    @ViewBuilder private func content(_ activity: Activity, at now: Date) -> some View {
        let spaces = model.spaces.count
        HStack(spacing: Theme.Space.x3) {
            Text(ActivityTexts.agentActivity)
                .font(Typeface.text(Theme.TextSize.section, .semibold))
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Tag(text: ActivityTexts.spaces(spaces))
        }
        .frame(height: Theme.Activity.titleLine)
        if activity.waiting.isEmpty && activity.groups.isEmpty {
            Text(ActivityTexts.noAgent)
                .foregroundStyle(Theme.muted)
                .padding(.top, Theme.Activity.cardTop)
        }
        if !activity.waiting.isEmpty {
            VStack(spacing: Theme.Activity.cardGap) {
                ForEach(activity.waiting) { card($0, at: now) }
            }
            .padding(.top, Theme.Activity.cardTop)
        }
        ForEach(activity.groups) { group in
            header(of: group)
            ForEach(group.agents) { row($0, of: group.kind, at: now) }
        }
    }

    // MARK: Those that wait

    private func card(_ agent: Activity.Agent, at now: Date) -> some View {
        let item = agent.item
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.row)
        return VStack(alignment: .leading, spacing: 0) {
            // In a narrow page, what it is about goes under the pill and the program, so that nothing is cut.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    StatusPill(status: .waiting)
                    facts(agent, at: now).padding(.leading, Theme.Activity.pillGap)
                    Spacer(minLength: Theme.Space.x3)
                    program(of: item)
                }
                VStack(alignment: .leading, spacing: Theme.Space.x2) {
                    HStack(spacing: 0) {
                        StatusPill(status: .waiting)
                        Spacer(minLength: Theme.Space.x3)
                        program(of: item)
                    }
                    facts(agent, at: now)
                }
            }
            .frame(minHeight: Theme.Activity.cardHeader)
            HStack(spacing: Theme.Space.x4) {
                VStack(alignment: .leading, spacing: Theme.Activity.questionTop) {
                    Text(verbatim: item.title)
                        .font(Typeface.text(Theme.TextSize.card, .semibold))
                        .lineLimit(1)
                        .frame(height: Theme.Activity.cardTitle)
                        .help(item.title)
                    question(item.question)
                        .frame(minHeight: Theme.Activity.questionLine)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    model.answer(item.address)
                } label: {
                    Label(ActivityTexts.answer, systemImage: "text.bubble")
                }
                .buttonStyle(CardButtonStyle(isMain: true))
                .fixedSize()
                .accessibilityLabel(ActivityTexts.answer(item.title))
            }
            .padding(.top, Theme.Activity.cardTitleTop)
        }
        .padding(.top, Theme.Activity.cardHeaderTop)
        .padding([.horizontal, .bottom], Theme.Activity.cardInset)
        .background(Theme.Activity.card, in: shape)
        .overlay { shape.strokeBorder(Theme.waitingEdge) }
    }

    /// « Atelier / #1842 · il y a 2 min ».
    private func facts(_ agent: Activity.Agent, at now: Date) -> some View {
        HStack(spacing: Theme.Activity.factGap) {
            Text(verbatim: name(of: agent.space))
            if let number = model.ticket(of: agent.item.address)?.issue.iid {
                Text(verbatim: "/").accessibilityHidden(true)
                Text(verbatim: "#\(number)").fixedSize()
            }
            if let since = agent.item.since {
                Text(verbatim: "·").accessibilityHidden(true)
                Text(verbatim: Elapsed(since: since, at: now).ago).fixedSize()
            }
        }
        .font(Typeface.text(Theme.TextSize.label))
        .foregroundStyle(Theme.muted)
        .lineLimit(1)
    }

    private func program(of item: SessionItem) -> some View {
        HStack(spacing: Theme.Activity.programGap) {
            AgentLogo(program: item.agent, isSelected: false)
            if let program = item.program { Text(verbatim: program).lineLimit(1) }
        }
        .fixedSize()
    }

    @ViewBuilder private func question(_ question: String?) -> some View {
        if let question {
            Text(verbatim: question)
                .foregroundStyle(Theme.rowText)
                .lineLimit(Theme.Activity.questionLines)
                .fixedSize(horizontal: false, vertical: true)
                .help(question)
        } else {
            Text(ActivityTexts.questionIsInTerminal).foregroundStyle(Theme.muted)
        }
    }

    // MARK: The others

    private func header(of group: Activity.Group) -> some View {
        HStack(spacing: 0) {
            StatusIcon(status: group.status).frame(width: Theme.Activity.dot)
            Text(group.kind.title)
                .font(Typeface.text(Theme.TextSize.body, .semibold))
                .padding(.leading, Theme.Activity.groupTextX - Theme.Activity.dot)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: "\(group.agents.count)")
                .font(Typeface.text(Theme.TextSize.label))
                .monospacedDigit()
                .foregroundStyle(Theme.muted)
                .padding(.leading, Theme.Activity.countGap)
        }
        .lineLimit(1)
        .frame(height: Theme.Activity.groupHeader)
        .padding(.top, Theme.Activity.groupTop)
        .padding(.bottom, Theme.Activity.groupBottom)
    }

    private func row(_ agent: Activity.Agent, of kind: Activity.Kind, at now: Date) -> some View {
        let item = agent.item
        let isDone = kind.status == .done
        let count = isDone ? model.lineCounts[item.path] : nil
        let elapsed = item.since.map { Elapsed(since: $0, at: now) }
        // A done row has its lines where the others have their duration.
        let place = [name(of: agent.space), item.program, isDone ? elapsed?.ago : nil]
            .compactMap(\.self).joined(separator: " · ")
        return HStack(spacing: 0) {
            AgentLogo(program: item.agent, isSelected: false)
                .padding(.trailing, Theme.Activity.rowTextX - Theme.Row.tile)
            VStack(alignment: .leading, spacing: Theme.Activity.rowTextGap) {
                Text(verbatim: item.title).frame(height: Theme.Activity.rowLine)
                Text(verbatim: place)
                    .font(Typeface.text(Theme.TextSize.label))
                    .foregroundStyle(Theme.muted)
                    .frame(height: Theme.Activity.rowLine)
            }
            .lineLimit(1)
            .padding(.top, Theme.Activity.rowTextTop)
            .frame(maxHeight: .infinity, alignment: .top)
            .help("\(item.title)\n\(item.folder)")
            Spacer(minLength: Theme.Space.x3)
            if let count {
                LineCounts(added: count.added, removed: count.removed)
            } else if !isDone, let elapsed {
                Text(verbatim: elapsed.short)
                    .font(Typeface.code(Theme.TextSize.label))
                    .foregroundStyle(Theme.muted)
                    .fixedSize()
            }
            button(kind.action(with: count), for: item)
                .padding(.leading, Theme.Activity.buttonGap)
        }
        .frame(height: Theme.Activity.row)
        .overlay(alignment: .bottom) { Theme.border.frame(height: Theme.Bar.line) }
    }

    private func button(_ action: Activity.Action, for item: SessionItem) -> some View {
        Button(action.words) {
            switch action {
            case .watch: model.show(session: item.address)
            case .examine: model.showChanges(ofSession: item.address)
            case .resume: model.answer(item.address)
            }
        }
        .buttonStyle(CardButtonStyle())
        .fixedSize()
        .accessibilityLabel("\(action.words) \(item.title)")
    }

    private func name(of space: Space?) -> String { space?.name ?? CommonTexts.outsideSpaces }
}

/// What the activity page is of, in place of the title of a session.
struct ActivityTitle: View {
    let width: CGFloat

    var body: some View {
        HStack(spacing: Theme.Bar.titleGap) {
            Image(systemName: Theme.Activity.symbol).foregroundStyle(Theme.muted).accessibilityHidden(true)
            Text(ActivityTexts.title).fixedSize()
            Text(ActivityTexts.allSpaces).foregroundStyle(Theme.muted)
        }
        .font(Typeface.text(Theme.TextSize.body, .medium))
        .foregroundStyle(Theme.text)
        .lineLimit(1)
        .frame(maxWidth: width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, Theme.Bar.titleInset)
    }
}

/// Whether what the activity page shows is what the core says now.
struct ConnectionMark: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: Theme.Activity.liveGap) {
            if model.isOnline {
                Circle().fill(Theme.working).frame(width: Theme.Activity.liveDot, height: Theme.Activity.liveDot)
                    .accessibilityHidden(true)
                Text(ActivityTexts.live)
            } else if let lostAt = model.lostAt {
                Text(ActivityTexts.lastState(at: lostAt.clockTime))
            } else {
                Text(ActivityTexts.connecting)
            }
        }
        .font(Typeface.text(Theme.TextSize.label))
        .foregroundStyle(Theme.muted)
        .fixedSize()
        .padding(.trailing, Theme.Changes.itemGap)
        .accessibilityElement(children: .combine)
    }
}

/// Above the bottom of the sidebar, once the check of the day has found a new version. It opens the window that installs it.
struct UpdateLine: View {
    let version: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: Theme.Activity.barGap) {
                Image(systemName: "arrow.down.circle")
                Text(SidebarTexts.update(to: version)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .font(Typeface.text(Theme.TextSize.label))
            .foregroundStyle(Theme.accent)
            .padding(.leading, Theme.Quota.leading)
            .frame(height: Theme.Activity.bar)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) {
            Theme.border.frame(height: Theme.Bar.line).padding(.horizontal, Theme.Row.margin)
        }
    }
}

/// The bottom of the sidebar: the settings, and the activity of every space.
struct SidebarBar: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            Button {
                model.toggleAppearance()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: Theme.iconSize, weight: .medium))
                    .foregroundStyle(model.page == .appearance ? Theme.text : Theme.muted)
                    .frame(width: Theme.Activity.barButton, height: Theme.Activity.barButton)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(SidebarTexts.settingsWithShortcut)
            .accessibilityLabel(SidebarTexts.settings)
            .padding(.leading, Theme.Settings.gearCentre - Theme.Activity.barButton / 2)
            Spacer(minLength: 0)
            ActivityButton(model: model).padding(.trailing, Theme.Activity.barTrailing)
        }
        .frame(height: Theme.Activity.bar)
        .overlay(alignment: .top) {
            Theme.border.frame(height: Theme.Bar.line).padding(.horizontal, Theme.Row.margin)
        }
    }
}

/// It says from anywhere that an agent waits.
private struct ActivityButton: View {
    let model: AppModel

    var body: some View {
        let waiting = model.activity.waiting.count
        let color = model.page == .activity ? Theme.text : waiting > 0 ? Theme.waiting : Theme.muted
        Button {
            model.toggleActivity()
        } label: {
            HStack(spacing: Theme.Activity.barGap) {
                Image(systemName: Theme.Activity.symbol)
                Text(SidebarTexts.activity)
                if waiting > 0 { StatusIcon(status: .waiting, size: Theme.Activity.barIcon) }
            }
            .font(Typeface.text(Theme.TextSize.label))
            .foregroundStyle(color)
            .lineLimit(1)
            .frame(height: Theme.Activity.barButton)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(SidebarTexts.activityWithShortcut)
        .accessibilityLabel(spoken(waiting))
    }

    private func spoken(_ waiting: Int) -> String {
        guard waiting > 0 else { return SidebarTexts.activity }
        return SidebarTexts.activity(waiting: waiting)
    }
}
