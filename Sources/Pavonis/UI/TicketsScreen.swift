import GitLab
import HerdrCore
import SwiftUI

/// The switch of the sidebar between the sessions and the tickets.
struct PageSwitch: View {
    let model: AppModel

    var body: some View {
        SegmentedSwitch(
            choices: [
                .init(value: Page.agents, title: "Agents", icon: "apple.terminal"),
                .init(value: .tickets, title: "Tickets", icon: "ticket"),
            ],
            chosen: model.page, height: Theme.Tickets.switchHeight, chosenHeight: Theme.Tickets.switchChosen
        ) { model.page = $0 }
    }
}

/// A few choices side by side, one of them chosen.
private struct SegmentedSwitch<Value: Hashable>: View {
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

/// The views of the sidebar on the tickets page.
struct TicketViews: View {
    let model: AppModel

    var body: some View {
        let space = model.currentSpace
        let view = space.flatMap { model.tickets.entries[$0.id]?.view }
        let isMine = view?.isMine == true
        VStack(alignment: .leading, spacing: 0) {
            ViewRow(title: "Mes tickets", icon: "person", isSelected: isMine) {
                if let space { model.tickets.change(space.id) { $0.isMine = true } }
            }
            Text("Vues")
                .font(Typeface.text(Theme.TextSize.label))
                .foregroundStyle(Theme.muted)
                .padding(.leading, Theme.Tickets.viewsTitleX)
                .padding(.bottom, Theme.Tickets.viewsTitleBottom)
                .frame(height: Theme.Tickets.viewsTitle, alignment: .bottom)
                .accessibilityAddTraits(.isHeader)
            ViewRow(title: "Tous les tickets", icon: "square.on.square", isSelected: !isMine) {
                if let space { model.tickets.change(space.id) { ($0.isMine, $0.stage) = (false, .all) } }
            }
        }
        .padding(.horizontal, Theme.Row.margin)
        // Without a project there is nothing to choose from.
        .disabled(view == nil)
    }
}

private struct ViewRow: View {
    let title: String
    let icon: String
    let isSelected: Bool
    let choose: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 0) {
                Image(systemName: icon)
                    .font(.system(size: Theme.Tickets.viewIcon, weight: .medium))
                    .frame(width: Theme.Row.terminalIcon)
                    .padding(.leading, Theme.Row.iconCentre - Theme.Row.terminalIcon / 2)
                Text(title)
                    .font(Typeface.text(Theme.TextSize.body))
                    .lineLimit(1)
                    .padding(.leading, Theme.Row.terminalTextX - Theme.Row.iconCentre - Theme.Row.terminalIcon / 2)
                Spacer(minLength: 0)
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
        let isMine = section?.space.flatMap { model.tickets.entries[$0.id]?.view.isMine } == true
        HStack(spacing: Theme.Bar.titleGap) {
            Image(systemName: "square.3.layers.3d").foregroundStyle(Theme.muted).accessibilityHidden(true)
            if let section {
                Text(SpaceSearch.name(of: section))
                Image(systemName: "chevron.right")
                    .font(.system(size: Theme.TextSize.secondary, weight: .semibold))
                    .foregroundStyle(Theme.muted)
                    .accessibilityHidden(true)
            }
            Text(isMine ? "Mes tickets" : "Tickets").layoutPriority(1)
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
    case noTicket, unknownAccount, filtered, noActive, emptyBacklog, noneMine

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
            return nil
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
        if case .failed(let problem) = self { "GitLab · \(problem.title)" } else { nil }
    }

    var text: String {
        switch self {
        case .noSpace: "Choisis un espace pour voir ses tickets."
        case .noProject: "Cet espace n’a pas encore de projet GitLab."
        case .reading: "Lecture des tickets…"
        case .failed(let problem): problem.advice
        case .noTicket: "Ce projet n’a aucun ticket ouvert, ni fermé depuis \(GitLabReader.closedFor) jours."
        case .unknownAccount: "GitLab n’a pas dit quel compte est le tien. Actualise les tickets."
        case .filtered: "Aucun ticket ne correspond aux filtres."
        case .noActive: "Aucun ticket actif."
        case .emptyBacklog: "Le backlog est vide."
        case .noneMine: "Aucun ticket ne t’est attribué."
        }
    }
}

/// The tickets of the space on screen, over the terminal.
struct TicketsScreen: View {
    let model: AppModel
    let dialogs: Dialogs
    let selector: SpaceSelector
    let openPage: (URL) -> Void

    var body: some View {
        let space = model.currentSpace
        let entry = space.flatMap { model.tickets.entries[$0.id] }
        let groups = entry.flatMap { entry in entry.list?.groups(for: entry.view) } ?? []
        let total = groups.reduce(0) { $0 + $1.rows.count }
        VStack(spacing: 0) {
            if let space, let entry, let list = entry.list {
                TicketsBar(view: view(of: space, entry.view), list: list, total: total)
            }
            if let reason = NoTickets(hasSpace: space != nil, entry: entry, shown: total) {
                // Over the page, as over the terminal: macOS measures the least height of the page at almost no width, where
                // the text of the card is taller than the window.
                Color.clear.overlay { card(reason, space) }
            } else if let space, let entry {
                TicketRows(
                    items: TicketItem.all(of: groups, folded: entry.view.folded), folded: entry.view.folded,
                    takesKeys: !selector.isOpen, openPage: openPage,
                    fold: { group in
                        model.tickets.change(space.id) { $0.folded.formSymmetricDifference([group]) }
                    }
                )
                // Each space has a list of its own, from its top.
                .id(space.id)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .top) { Theme.border.frame(height: Theme.Bar.line) }
        .background(Theme.surface)
    }

    private func view(of space: Space, _ view: TicketView) -> Binding<TicketView> {
        Binding(get: { view }, set: { new in model.tickets.change(space.id) { $0 = new } })
    }

    private func card(_ reason: NoTickets, _ space: Space?) -> some View {
        WelcomeCard(title: reason.title, text: reason.text, titleColor: Theme.waiting) {
            if let space {
                switch reason {
                case .noProject:
                    Button("Choisir le projet…") { dialogs.sheet = .project(of: space) }
                        .buttonStyle(CardButtonStyle(isMain: true))
                case .failed(let problem) where problem.isInSettings:
                    Button("Régler le projet…") { dialogs.sheet = .project(of: space) }
                        .buttonStyle(CardButtonStyle(isMain: true))
                case .failed, .unknownAccount:
                    Button {
                        model.tickets.read(space.id)
                    } label: {
                        Label("Réessayer", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(CardButtonStyle())
                case .filtered:
                    Button("Effacer les filtres") { model.tickets.change(space.id) { $0.clearFilters() } }
                        .buttonStyle(CardButtonStyle())
                default: EmptyView()
                }
            }
        }
    }
}

/// Above the list: which tickets, how many, and the filters.
private struct TicketsBar: View {
    @Binding var view: TicketView
    let list: TicketList
    let total: Int

    var body: some View {
        HStack(spacing: 0) {
            SegmentedSwitch(
                choices: TicketStage.allCases.map { .init(value: $0, title: $0.title) }, chosen: view.stage,
                height: Theme.Tickets.stagesHeight, chosenHeight: Theme.Tickets.stageChosen,
                textSize: Theme.TextSize.label
            ) { view.stage = $0 }
            .frame(width: Theme.Tickets.stagesWidth)
            Text(verbatim: "\(total)")
                .monospacedDigit()
                .foregroundStyle(Theme.muted)
                .padding(.leading, Theme.Tickets.totalGap)
                .fixedSize()
                .accessibilityLabel(total == 1 ? "1 ticket" : "\(total) tickets")
            Spacer(minLength: Theme.Space.x3)
            if view.hasFilters { chosen }
            filterMenu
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
            .help("Effacer les filtres")
            .accessibilityLabel("Effacer les filtres")
        }
    }

    private var filterMenu: some View {
        Menu {
            ForEach(TicketList.Filter.allCases, id: \.self) { filter in
                Menu(filter.title) {
                    ForEach(list.choices(filter, for: view)) { choice in
                        Toggle(choice.name, isOn: isChosen(choice.id, in: filter))
                    }
                }
            }
            Divider()
            Button("Effacer les filtres") { view.clearFilters() }.disabled(!view.hasFilters)
        } label: {
            Image(systemName: "line.3.horizontal.decrease")
                .font(.system(size: Theme.iconSize, weight: .medium))
                .foregroundStyle(view.hasFilters ? Theme.text : Theme.muted)
                .frame(width: Theme.Tickets.filter, height: Theme.Tickets.filter)
                .background(view.hasFilters ? Theme.hover : Theme.Tickets.filterFill, in: .circle)
                .overlay { Circle().strokeBorder(view.hasFilters ? Theme.edge : Theme.border) }
                .contentShape(.circle)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Filtrer les tickets")
        .accessibilityLabel("Filtres")
    }

    private func isChosen(_ id: String, in filter: TicketList.Filter) -> Binding<Bool> {
        Binding(
            get: { view[keyPath: filter.chosen].contains(id) },
            set: { isOn in
                if isOn { view[keyPath: filter.chosen].insert(id) } else { view[keyPath: filter.chosen].remove(id) }
            })
    }
}
