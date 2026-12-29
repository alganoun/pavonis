import SwiftUI

/// At the bottom of the sidebar: what each program with a live agent has used of its quota, board 06.
struct QuotaBlocks: View {
    let model: AppModel
    /// Of the sidebar.
    let height: CGFloat

    var body: some View {
        let live = model.quotaAgents
        // Without a window nor a failure, there is nothing to say.
        let shown = QuotaReader.agents.compactMap { agent in
            live.contains(agent) ? model.quotas.readings[agent].map { (agent: agent, reading: $0) } : nil
        }
        .filter { !$0.reading.windows.isEmpty || $0.reading.hasFailed }
        // In a short window the list keeps its room.
        let isShort = height < Theme.Quota.tall + CGFloat(shown.count) * Theme.Quota.tallPerAgent
        ForEach(shown, id: \.agent) { agent, reading in
            QuotaBlock(agent: agent, reading: reading, isShort: isShort)
        }
    }
}

private struct QuotaBlock: View {
    let agent: AgentProgram
    let reading: AgentQuotas.Reading
    let isShort: Bool

    private var name: String { agent == .claudeCode ? "Claude" : agent.name }
    /// Says that the figures are not those of the last try.
    private var stale: String? { reading.hasFailed ? reading.readAt.map { QuotaTexts.lastRead($0.when) } : nil }

    var body: some View {
        Group {
            if isShort { line } else { block }
        }
        .padding(.leading, Theme.Quota.leading)
        .padding(.trailing, Theme.Quota.trailing)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .top) {
            Theme.border.frame(height: Theme.Bar.line).padding(.horizontal, Theme.Row.margin)
        }
    }

    private var block: some View {
        VStack(alignment: .leading, spacing: 0) {
            title {
                if reading.windows.isEmpty {
                    unreadable
                } else if let stale {
                    Text(stale)
                }
            }
            .padding(.top, Theme.Quota.titleTop)
            VStack(spacing: Theme.Quota.windowGap) {
                ForEach(Array(reading.windows.enumerated()), id: \.offset) { _, window in
                    QuotaRow(window: window, spoken: spoken(window))
                }
            }
            .padding(.top, reading.windows.isEmpty ? 0 : Theme.Quota.titleGap)
        }
        .padding(.bottom, reading.windows.isEmpty ? Theme.Quota.titleTop : Theme.Quota.bottom)
    }

    /// The fullest window only.
    private var line: some View {
        title {
            if let window = reading.windows.max(by: { $0.usedPercent < $1.usedPercent }) {
                HStack(spacing: 0) {
                    Text(window.shortLabel)
                    // The name of a model is what gives room in a narrow sidebar.
                    Text(" · ").fixedSize()
                    Text("\(window.usedPercent)%").font(Typeface.code(Theme.TextSize.secondary))
                        .foregroundStyle(window.level.ink ?? Theme.text).fixedSize()
                }
                .help([window.reset, stale].compactMap(\.self).joined(separator: ", "))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel([spoken(window), stale].compactMap(\.self).joined(separator: ", "))
            } else {
                unreadable
            }
        }
        .frame(height: Theme.Quota.short)
    }

    private func title(@ViewBuilder trailing: () -> some View) -> some View {
        HStack(spacing: 0) {
            AgentLogo(program: agent, isSelected: false)
                .padding(.trailing, Theme.Quota.nameX - Theme.Quota.leading - Theme.Row.tile)
            Text(name).font(Typeface.text(Theme.TextSize.body, .semibold)).fixedSize()
            Spacer(minLength: Theme.Space.x2)
            trailing().font(Typeface.text(Theme.TextSize.secondary)).foregroundStyle(Theme.muted)
        }
        .lineLimit(1)
        .frame(height: Theme.Quota.title)
    }

    private var unreadable: some View {
        Text(QuotaTexts.unreadable).help(QuotaTexts.noAnswer(from: agent.name))
    }

    private func spoken(_ window: QuotaWindow) -> String {
        let label = window.label
        let lowered = "\(label.prefix(1).lowercased())\(label.dropFirst())"
        guard let moment = window.resetsAt?.when else {
            return QuotaTexts.spoken(program: name, window: lowered, percent: window.usedPercent)
        }
        return QuotaTexts.spoken(program: name, window: lowered, percent: window.usedPercent, reset: moment)
    }
}

/// One window: its name, its bar and its figure, and under them the hour of its reset.
private struct QuotaRow: View {
    let window: QuotaWindow
    let spoken: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text(window.label).foregroundStyle(Theme.muted)
                    .frame(width: Theme.Quota.barX - Theme.Quota.leading, alignment: .leading)
                bar
                Text("\(window.usedPercent)%").font(Typeface.code(Theme.TextSize.secondary))
                    .foregroundStyle(window.level.ink ?? Theme.text)
                    .frame(width: Theme.Quota.percent, alignment: .trailing)
            }
            .frame(height: Theme.Quota.window)
            if let reset = window.reset {
                Text(reset).font(Typeface.text(Theme.Quota.resetText)).foregroundStyle(Theme.muted)
                    .frame(height: Theme.Quota.reset)
            }
        }
        .font(Typeface.text(Theme.TextSize.secondary))
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var bar: some View {
        GeometryReader { space in
            Capsule().fill(Theme.border)
                .overlay(alignment: .leading) {
                    Capsule().fill(window.level.ink ?? Theme.accent)
                        .frame(width: space.size.width * min(CGFloat(window.usedPercent) / 100, 1))
                }
        }
        .frame(height: Theme.Quota.bar)
    }
}

extension QuotaWindow {
    var label: String {
        switch kind {
        case .fiveHours: QuotaTexts.fiveHours
        case .week: QuotaTexts.week
        case .weekOf(let model): QuotaTexts.week(of: model)
        case .other(let minutes?): QuotaTexts.window(of: Self.length(minutes))
        case .other(nil): QuotaTexts.window
        }
    }

    fileprivate var shortLabel: String {
        switch kind {
        case .fiveHours: QuotaTexts.fiveHoursShort
        case .week: QuotaTexts.weekShort
        case .weekOf: label
        case .other(let minutes): minutes.map(Self.length) ?? label
        }
    }

    fileprivate var reset: String? { resetsAt.map { QuotaTexts.reset($0.when) } }

    private static func length(_ minutes: Int) -> String {
        minutes.isMultiple(of: 1440)
            ? ActivityTexts.days(minutes / 1440)
            : minutes.isMultiple(of: 60) ? ActivityTexts.hours(minutes / 60) : ActivityTexts.minutes(minutes)
    }
}

extension QuotaWindow.Level {
    /// Nil for the usual inks.
    fileprivate var ink: Color? {
        switch self {
        case .normal: nil
        case .close: Theme.Quota.close
        case .critical: Theme.error
        }
    }
}

extension Date {
    /// "à 14 h 30", or "le 31 déc. à 18 h 00" on another day.
    fileprivate var when: String {
        Calendar.current.isDateInToday(self) ? QuotaTexts.today(at: dayAndTime) : QuotaTexts.anotherDay(dayAndTime)
    }
}
