import AppKit
import SwiftUI

/// The search over the whole window: its field, then what it finds, by kind. A click anywhere else closes it.
struct SearchPanel: View {
    let search: Search
    let selector: SpaceSelector
    let model: AppModel
    /// The last place of the mouse that moved the choice: rows that pass under a still mouse must not take it.
    @State private var mouse = NSEvent.mouseLocation

    var body: some View {
        GeometryReader { window in
            ZStack(alignment: .top) {
                Color.clear.contentShape(.rect).onTapGesture { selector.close() }
                panel(room: window.size.height - Theme.Search.top - Theme.Search.margin - Theme.Search.field)
                    .frame(width: min(Theme.Search.width, window.size.width - 2 * Theme.Search.margin))
                    .padding(.top, Theme.Search.top)
            }
        }
        // ⌘1 to ⌘9 show another session under the panel, with its own files.
        .task(id: model.selection) { await search.read() }
        .onChange(of: search.sessions) { search.refresh() }
    }

    /// `room` is what is left under the field: the list gives way.
    private func panel(room: CGFloat) -> some View {
        ScrollViewReader { scroller in
            VStack(spacing: 0) {
                PanelSearchRow {
                    SearchField(
                        name: "Rechercher une session, un espace, un ticket ou un fichier",
                        onChange: { search.type($0) },
                        onMove: { step in
                            guard let result = search.move(step) else { return }
                            scroller.scrollTo(result.id)
                            announce(result.name)
                        },
                        onChoose: { if search.takeTarget() { selector.close(.chosen) } },
                        onCancel: { selector.close() },
                        // Something else took the keys, or the other panel is open: it keeps them.
                        onLostKeyboard: { if selector.search === search { selector.close(.taken) } },
                        takeKeyboard: { [opening = selector.opening] in selector.giveKeyboard(to: opening, take: $0) }
                    )
                }
                Theme.border.frame(height: Theme.Bar.line)
                let isPartial = search.isPartial && !search.answered.isEmpty
                list(room: room - (isPartial ? Theme.Search.header : 0))
                if isPartial {
                    Text("Seuls les 20 000 premiers fichiers sont cherchés.")
                        .font(Typeface.text(Theme.TextSize.secondary))
                        .foregroundStyle(Theme.muted)
                        .frame(height: Theme.Search.header)
                }
            }
            .floatingPanel()
            .background { FirstLetter() }
            .onChange(of: search.answered) {
                if let first = search.groups.first { scroller.scrollTo(first.id, anchor: .top) }
            }
        }
    }

    @ViewBuilder private func list(room: CGFloat) -> some View {
        if search.groups.isEmpty {
            Text(search.answered.isEmpty ? "Aucune session" : "Aucun résultat")
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity)
                .frame(height: min(Theme.Search.message, max(0, room)))
        } else {
            let rows = CGFloat(search.groups.reduce(0) { $0 + $1.results.count })
            let content =
                rows * Theme.Search.row + CGFloat(search.groups.count) * Theme.Search.header + Theme.Search.inset
            let target = search.target
            ScrollView {
                // Only the rows in sight are made, which is most of the time of the first letter.
                LazyVStack(spacing: 0) {
                    ForEach(search.groups) { group in
                        header(group).id(group.id)
                        ForEach(group.results) { result in
                            SearchRow(result: result, model: model, isPointed: result.id == target) {
                                if search.show(result.id) { selector.close(.chosen) }
                            }
                            .onContinuousHover { if case .active = $0 { hover(result.id) } }
                        }
                    }
                }
                .padding(.horizontal, Theme.Search.inset)
                .padding(.bottom, Theme.Search.inset)
            }
            .frame(height: max(0, min(content, Theme.Search.list, room)))
            .accessibilityLabel("Résultats")
        }
    }

    private func header(_ group: SearchGroup) -> some View {
        HStack(spacing: Theme.Space.x2) {
            Text(group.id.title)
            Text(group.count > group.results.count ? "\(group.results.count) sur \(group.count)" : "\(group.count)")
                .foregroundStyle(Theme.idle).monospacedDigit()
        }
        .font(Typeface.text(Theme.TextSize.secondary, .medium))
        .foregroundStyle(Theme.muted)
        .padding(.horizontal, Theme.Search.rowInset)
        .padding(.bottom, Theme.Space.x1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: Theme.Search.header, alignment: .bottom)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func hover(_ target: SearchResult.Target) {
        let now = NSEvent.mouseLocation
        guard now != mouse else { return }
        mouse = now
        search.point(target)
    }
}

/// Loads what the first letter would else wait for, as the panel opens: the spelling of macOS, and the drawing of a
/// `Canvas` by the graphics card, for the status of a ticket. It is behind the panel, never in sight.
private struct FirstLetter: View {
    var body: some View {
        TicketStatusIcon(group: .backlog)
            .frame(width: Theme.Search.icon, height: Theme.Search.icon)
            .accessibilityHidden(true)
            .task { _ = NSSpellChecker.shared }
    }
}

extension SearchGroup.Kind {
    fileprivate var title: String {
        switch self {
        case .sessions: "Sessions"
        case .spaces: "Espaces"
        case .tickets: "Tickets"
        case .files: "Fichiers"
        }
    }
}

/// What was found: its icon, its name, and at the right where it is.
private struct SearchRow: View {
    let result: SearchResult
    let model: AppModel
    let isPointed: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(spacing: Theme.Space.x2) {
                icon.frame(width: Theme.Search.icon)
                if case .ticket(let iid, _) = result.id {
                    Text(verbatim: "#\(iid)").font(Typeface.code(Theme.TextSize.label)).foregroundStyle(Theme.muted)
                }
                Text(verbatim: result.name).foregroundStyle(Theme.text).truncationMode(.tail).layoutPriority(1)
                Spacer(minLength: Theme.Space.x2)
                Text(verbatim: result.place)
                    .font(Typeface.text(Theme.TextSize.secondary))
                    .foregroundStyle(Theme.muted)
                    .truncationMode(.head)
                if let status = session?.status { StatusIcon(status: status) }
            }
            .lineLimit(1)
            .padding(.horizontal, Theme.Search.rowInset)
            .frame(height: Theme.Search.row)
            .background(isPointed ? Theme.pointed : .clear, in: .rect(cornerRadius: Theme.Radius.button))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            [number, result.name, session?.status?.label, result.place].compactMap(\.self).filter { !$0.isEmpty }
                .joined(separator: ", ")
        )
        .accessibilityAddTraits(isPointed ? .isSelected : [])
    }

    private var number: String? { if case .ticket(let iid, _) = result.id { "#\(iid)" } else { nil } }

    private var session: SessionItem? {
        if case .session(let address) = result.id { model.items[address] } else { nil }
    }

    @ViewBuilder private var icon: some View {
        switch result.id {
        case .session:
            if let session, session.isAgent {
                AgentLogo(program: session.agent, isSelected: false)
            } else {
                StatusIcon(status: nil)
            }
        case .space(let id):
            SpaceMark(
                space: model.sections.first { $0.id == id }?.space, in: model.spaces, size: Theme.Search.icon)
        case .ticket(let iid, let space):
            if let row = model.tickets.entries[space]?.list?.row(iid) { TicketStatusIcon(group: row.group) }
        case .file:
            Image(systemName: "doc").font(.system(size: Theme.Files.icon)).foregroundStyle(Theme.muted)
        }
    }
}
