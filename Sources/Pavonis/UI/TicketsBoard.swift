import AppKit
import GitLab
import SwiftUI

/// The tickets of a space as a board: a column for each status, and a card for each ticket.
struct TicketBoard: View {
    /// Without the hidden ones.
    let columns: [TicketList.Group]
    /// With it, a card can be dragged to another column, or moved from its menu.
    var editing: TicketEditing?
    /// Writes a new ticket in the status of a column.
    var add: (TicketStatus) -> Void = { _ in }
    let folded: Set<TicketGroup>
    /// False while something else in the window has the keyboard, such as the space selector.
    let takesKeys: Bool
    let scroll: BoardScroll
    /// Shows the page of a ticket.
    let open: (Int) -> Void
    let openPage: (URL) -> Void
    let fold: (TicketGroup) -> Void
    let hide: (TicketGroup) -> Void
    @State private var selection: Int?
    /// The arrows pressed. They bring the selected card into sight; a click leaves it under the pointer.
    @State private var moves = 0

    var body: some View {
        @Bindable var scroll = scroll
        ScrollView(.horizontal) {
            HStack(spacing: Theme.Board.gap) {
                ForEach(columns) { column($0) }
            }
            .padding(.horizontal, Theme.Board.margin)
            .padding(.bottom, Theme.Board.margin)
        }
        // The buttons of the bar say that there is more, and scroll without a trackpad.
        .scrollIndicators(.never)
        .scrollPosition($scroll.position)
        .onScrollGeometryChange(for: BoardScroll.Place.self) {
            BoardScroll.Place(
                offset: $0.contentOffset.x + $0.contentInsets.leading, width: $0.containerSize.width,
                content: $0.contentSize.width)
        } action: { _, place in
            scroll.moved(to: place)
        }
        .onChange(of: widths, initial: true) { scroll.widths = widths }
        .onChange(of: moves) {
            if let index = columns.firstIndex(where: { $0.rows.contains { $0.id == selection } }) {
                scroll.reveal(index)
            }
        }
        .onAppear { scroll.position = ScrollPosition() }
        .background {
            if takesKeys { BoardKeys(move: move, open: openSelected) }
        }
    }

    private var unfolded: [TicketList.Group] { columns.filter { !folded.contains($0.id) } }

    private var widths: [CGFloat] {
        columns.map { folded.contains($0.id) ? Theme.Board.folded : Theme.Board.column }
    }

    @ViewBuilder private func column(_ group: TicketList.Group) -> some View {
        Group {
            if folded.contains(group.id) {
                FoldedColumn(group: group) { fold(group.id) }
            } else {
                BoardColumn(
                    group: group, editing: editing, add: add, selection: selection, moves: moves,
                    select: { selection = $0 }, open: open,
                    openPage: openPage, fold: { fold(group.id) }, hide: { hide(group.id) })
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.Board.columnFill, in: .rect(cornerRadius: Theme.Board.columnRadius))
        .clipShape(.rect(cornerRadius: Theme.Board.columnRadius))
        .modifier(DropColumn(group: group.id, editing: editing))
    }

    private func move(_ move: BoardMove) {
        let ids = unfolded.map { $0.rows.map(\.id) }.filter { !$0.isEmpty }
        selection = move.target(from: selection, in: ids)
        moves += 1
    }

    private func openSelected() {
        if let row = unfolded.lazy.flatMap(\.rows).first(where: { $0.id == selection }) { open(row.issue.iid) }
    }
}

/// Where an arrow key takes the selection of the board.
enum BoardMove {
    case up, down, left, right

    /// `columns` are the tickets of each column that is open and has some, in the order on screen. Without a selected
    /// ticket among them, any arrow takes the first one.
    func target(from selected: Int?, in columns: [[Int]]) -> Int? {
        for (column, tickets) in columns.enumerated() {
            guard let index = selected.flatMap(tickets.firstIndex) else { continue }
            switch self {
            case .up: return tickets[max(index - 1, 0)]
            case .down: return tickets[min(index + 1, tickets.count - 1)]
            case .left, .right:
                let next = columns[min(max(column + (self == .left ? -1 : 1), 0), columns.count - 1)]
                return next[min(index, next.count - 1)]
            }
        }
        return columns.first?.first
    }
}

/// The sideways place of the board, which the selection and the buttons of the bar both move.
@MainActor
@Observable
final class BoardScroll {
    struct Place: Equatable {
        var offset: CGFloat = 0
        /// What is in sight, and all there is.
        var width: CGFloat = 0
        var content: CGFloat = 0

        var end: CGFloat { max(content - width, 0) }
    }

    var position = ScrollPosition()
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    @ObservationIgnored private var place = Place()
    /// Of each column on screen, in their order.
    @ObservationIgnored var widths: [CGFloat] = []

    func moved(to place: Place) {
        self.place = place
        // Only a change is told, not each step of a scroll.
        let (back, forward) = (place.offset > 0.5, place.offset < place.end - 0.5)
        if back != canGoBack { canGoBack = back }
        if forward != canGoForward { canGoForward = forward }
    }

    func step(forward: Bool) { scroll(to: offset(stepping: forward)) }

    func reveal(_ column: Int) {
        if let offset = offset(revealing: column) { scroll(to: offset) }
    }

    /// Where the column before or after the one at the left edge starts.
    func offset(stepping forward: Bool) -> CGFloat {
        let next = forward ? starts.first { $0 > place.offset + 0.5 } : starts.last { $0 < place.offset - 0.5 }
        return min(next ?? (forward ? place.end : 0), place.end)
    }

    /// The nearest offset with the whole column in sight. Nil when it is there already.
    func offset(revealing column: Int) -> CGFloat? {
        guard widths.indices.contains(column) else { return nil }
        let start = starts[column]
        let end = start + widths[column] + 2 * Theme.Board.margin
        if place.offset > start { return min(start, place.end) }
        if place.offset + place.width < end { return min(end - place.width, place.end) }
        return nil
    }

    /// The offset that puts each column at the left edge.
    private var starts: [CGFloat] {
        widths.indices.map { widths[..<$0].reduce(0) { $0 + $1 + Theme.Board.gap } }
    }

    private func scroll(to offset: CGFloat) { position.scrollTo(x: offset) }
}

/// Gives the keys of the window to the board, which has no list to take them. A click on the board leaves them here:
/// nothing in it accepts them.
struct BoardKeys: NSViewRepresentable {
    let move: (BoardMove) -> Void
    let open: () -> Void

    final class Catcher: NSView {
        var move: (BoardMove) -> Void = { _ in }
        var open: () -> Void = {}

        override var acceptsFirstResponder: Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // SwiftUI is still putting the window together.
            DispatchQueue.main.async { [weak self] in
                guard let self, let window else { return }
                window.makeFirstResponder(self)
            }
        }

        override func keyDown(with event: NSEvent) {
            guard event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else {
                return super.keyDown(with: event)
            }
            switch event.specialKey {
            case .upArrow: move(.up)
            case .downArrow: move(.down)
            case .leftArrow: move(.left)
            case .rightArrow: move(.right)
            case .carriageReturn, .enter: open()
            default: super.keyDown(with: event)
            }
        }
    }

    func makeNSView(context: Context) -> Catcher {
        let view = Catcher()
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: Catcher, context: Context) { (view.move, view.open) = (move, open) }
}

/// Takes the cards that are dragged to a column, and shows which one would take them.
private struct DropColumn: ViewModifier {
    let group: TicketGroup
    let editing: TicketEditing?
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        if let editing, group.status != nil {
            content
                .overlay {
                    if isTargeted {
                        RoundedRectangle(cornerRadius: Theme.Board.columnRadius).strokeBorder(Theme.accent)
                    }
                }
                .dropDestination(for: URL.self) { urls, _ in
                    editing.drop(urls, on: group)
                } isTargeted: {
                    isTargeted = $0
                }
        } else {
            content
        }
    }
}

/// Lets a card be dragged, as the address of its ticket, while writing is allowed.
private struct DraggableCard: ViewModifier {
    let address: URL?

    func body(content: Content) -> some View {
        if let address { content.draggable(address) } else { content }
    }
}

private struct BoardColumn: View {
    let group: TicketList.Group
    let editing: TicketEditing?
    let add: (TicketStatus) -> Void
    let selection: Int?
    let moves: Int
    let select: (Int) -> Void
    let open: (Int) -> Void
    let openPage: (URL) -> Void
    let fold: () -> Void
    let hide: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header.frame(height: Theme.Board.header, alignment: .top)
            ScrollViewReader { scroller in
                ScrollView {
                    LazyVStack(spacing: Theme.Board.cardGap) {
                        ForEach(group.rows) { row in
                            BoardCard(
                                row: row, editing: editing, isSelected: selection == row.id, select: select, open: open,
                                openPage: openPage)
                        }
                    }
                    .padding(.horizontal, Theme.Board.cardInset)
                    .padding(.bottom, Theme.Board.cardInset)
                }
                // A scroller that takes room, as with a mouse, would narrow the cards of the long columns only.
                .scrollIndicators(.never)
                .onChange(of: moves) {
                    if let selection, group.rows.contains(where: { $0.id == selection }) {
                        scroller.scrollTo(selection)
                    }
                }
            }
        }
        .frame(width: Theme.Board.column)
    }

    /// A click anywhere on it folds the column, but on its buttons.
    private var header: some View {
        let chevron = Theme.Tickets.symbolWidth
        let icon = Theme.Tickets.statusWidth
        let button = Theme.Space.x6
        return HStack(spacing: 0) {
            Button(action: fold) {
                HStack(spacing: 0) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: Theme.TextSize.secondary, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                        .frame(width: chevron)
                        .padding(.leading, Theme.Board.chevronCentre - chevron / 2)
                    TicketStatusIcon(group: group.id)
                        .padding(
                            .leading,
                            Theme.Board.headerIconCentre - Theme.Board.chevronCentre - chevron / 2 - icon / 2)
                    Text(group.id.title)
                        .font(Typeface.text(Theme.TextSize.body, .medium))
                        .padding(.leading, Theme.Board.headerTextX - Theme.Board.headerIconCentre - icon / 2)
                    Text(verbatim: "\(group.rows.count)")
                        .monospacedDigit()
                        .foregroundStyle(Theme.muted)
                        .padding(.leading, Theme.Tickets.countGap)
                    Spacer(minLength: 0)
                }
                .lineLimit(1)
                .frame(height: Theme.Board.headerContent)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(group.id.title), \(group.rows.count)")
            .accessibilityValue(TicketsTexts.unfolded)
            .accessibilityAddTraits(.isHeader)
            Button(action: hide) {
                Image(systemName: "eye.slash")
                    .font(.system(size: Theme.iconSize, weight: .medium))
                    .foregroundStyle(Theme.muted)
                    .frame(width: button, height: button)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(TicketsTexts.hideColumn)
            .accessibilityLabel(TicketsTexts.hideColumn(group.id.title))
            if let status = editing?.newStatus(in: group.id) {
                AddTicketButton(group: group.id) { add(status) }
                    .padding(.leading, Theme.NewTicket.columnGap)
            }
        }
        .padding(.trailing, Theme.Board.hideCentre - button / 2)
    }
}

/// A folded column: a narrow strip that says what it holds. A click unfolds it.
private struct FoldedColumn: View {
    let group: TicketList.Group
    let unfold: () -> Void

    var body: some View {
        Button(action: unfold) {
            VStack(spacing: Theme.Space.x3) {
                Image(systemName: "chevron.down")
                    .font(.system(size: Theme.TextSize.secondary, weight: .semibold))
                    .foregroundStyle(Theme.muted)
                    .rotationEffect(.degrees(-90))
                    .frame(height: Theme.Board.headerContent - 2 * Theme.Space.x3)
                    .padding(.top, Theme.Space.x3)
                TicketStatusIcon(group: group.id)
                Text(verbatim: "\(group.rows.count)")
                    .monospacedDigit()
                    .foregroundStyle(Theme.muted)
                // Turned, a view keeps the room it had: the frame around gives it the room it takes.
                Text(group.id.title)
                    .font(Typeface.text(Theme.TextSize.body, .medium))
                    .lineLimit(1)
                    .frame(width: Theme.Board.foldedTitle, alignment: .leading)
                    .rotationEffect(.degrees(90))
                    .frame(width: Theme.Board.folded, height: Theme.Board.foldedTitle)
            }
            .frame(width: Theme.Board.folded)
            .frame(maxHeight: .infinity, alignment: .top)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(group.id.title), \(group.rows.count)")
        .accessibilityValue(TicketsTexts.folded)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A ticket on three lines: its number, its title, then its priority and what it is about.
private struct BoardCard: View {
    let row: TicketList.Row
    let editing: TicketEditing?
    let isSelected: Bool
    let select: (Int) -> Void
    let open: (Int) -> Void
    let openPage: (URL) -> Void
    @State private var isHovered = false

    private var issue: Issue { row.issue }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            number.frame(height: Theme.Board.numberLine)
            title.padding(.top, Theme.Board.titleTop)
            chips.padding(.top, Theme.Board.chipsTop)
        }
        .font(Typeface.text(Theme.TextSize.body))
        .padding(.top, Theme.Board.cardTop)
        .padding(.bottom, Theme.Board.cardBottom)
        .background { background }
        .contentShape(.rect(cornerRadius: Theme.Radius.row))
        .onHover { isHovered = $0 }
        // The first click of a double one selects at once: it does not wait for the second.
        .onTapGesture(count: 2) { open(issue.iid) }
        .simultaneousGesture(TapGesture().onEnded { select(row.id) })
        .modifier(DraggableCard(address: editing == nil ? nil : issue.webUrl))
        .contextMenu {
            if let editing { Menu(GitLabTexts.status) { StatusChoices(issue: issue, editing: editing) } }
            if let page = issue.page { Button(GitLabTexts.openInGitLab) { openPage(page) } }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.spoken)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction {
            select(row.id)
            open(issue.iid)
        }
    }

    @ViewBuilder private var background: some View {
        if isSelected {
            RowBackground(isSelected: true, isHovered: false)
        } else {
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.row)
            let fill = LinearGradient(
                stops: [
                    .init(color: Theme.Board.cardFill[0], location: 0),
                    .init(color: Theme.Board.cardFill[1], location: 0.5),
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            shape
                .fill(isHovered ? AnyShapeStyle(Theme.hover) : AnyShapeStyle(fill))
                .overlay { shape.strokeBorder(Theme.Board.cardEdge) }
        }
    }

    private var number: some View {
        HStack(spacing: Theme.Board.lineGap) {
            Text(verbatim: "#\(issue.iid)")
                .monospacedDigit()
                .foregroundStyle(Theme.muted)
            if let request = row.mergeRequest { Chip.request(request) }
            Spacer(minLength: 0)
            Text(issue.updatedAt.ticketDay())
                .font(Typeface.text(Theme.TextSize.label))
                .foregroundStyle(Theme.muted)
                .help(GitLabTexts.updated(issue.updatedAt.longDayAndTime))
            Avatar(people: issue.assignees)
        }
        .lineLimit(1)
        .padding(.horizontal, Theme.Board.cardPadding)
    }

    private var title: some View {
        let icon = Theme.Tickets.statusWidth
        return HStack(alignment: .top, spacing: 0) {
            TicketStatusIcon(group: row.group)
                .help(row.group.title)
                .frame(height: Theme.Board.titleLine)
                .padding(.leading, Theme.Board.symbolCentre - icon / 2)
            Text(issue.title)
                .lineLimit(2)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                .help(issue.title)
                .padding(.vertical, Theme.Board.titleInset)
                .frame(minHeight: Theme.Board.titleLine, alignment: .top)
                .padding(.leading, Theme.Board.textX - Theme.Board.symbolCentre - icon / 2)
                .padding(.trailing, Theme.Board.cardPadding)
            Spacer(minLength: 0)
        }
    }

    private var chips: some View {
        let width = Theme.Tickets.symbolWidth
        return HStack(spacing: 0) {
            Group {
                if let priority = row.priority {
                    PriorityIcon(priority: priority)
                } else {
                    Color.clear.frame(height: 0)
                }
            }
            .frame(width: width)
            .padding(.leading, Theme.Board.symbolCentre - width / 2)
            HStack(spacing: Theme.Board.chipGap) {
                if let type = row.type { Chip.type(type) }
                Chip.projects(row.projects, canTruncate: true)
            }
            .padding(.leading, Theme.Board.textX - Theme.Board.symbolCentre - width / 2)
            .padding(.trailing, Theme.Board.cardPadding)
            Spacer(minLength: 0)
        }
        .frame(height: Theme.Tickets.chipHeight)
    }
}
