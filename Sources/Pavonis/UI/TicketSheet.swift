import AppKit
import GitLab
import SwiftUI

/// Chooses by hand the ticket of a session, among those of the project of its space.
struct TicketSheet: View {
    let item: SessionItem
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    /// The number of the ticket that Return takes. The first result when it is not among them.
    @State private var pointed: Int?
    @State private var problem: String?
    @State private var saving = false

    init(item: SessionItem, model: AppModel) {
        self.item = item
        self.model = model
        _pointed = State(initialValue: model.ticket(of: item.address)?.issue.iid)
    }

    /// The tickets that match and the project they are of, both from the same reading of the space.
    private var found: (project: GitLabProject, rows: [TicketList.Row])? {
        guard let space = model.space(of: item.address), let entry = model.tickets.entries[space.id] else { return nil }
        return (entry.settings.project, entry.list?.search(text) ?? [])
    }

    private func target(in rows: [TicketList.Row]) -> TicketList.Row? {
        rows.first { $0.issue.iid == pointed } ?? rows.first
    }

    var body: some View {
        let found = found
        let target = found.flatMap { target(in: $0.rows) }
        VStack(alignment: .leading, spacing: Theme.Space.x3) {
            Text(TicketChoiceTexts.title).sheetTitle()
            ScrollViewReader { scroller in
                VStack(spacing: Theme.Space.x2) {
                    field(scroller)
                    list(found, pointed: target?.id)
                        .frame(height: Theme.Picker.list)
                }
                .onAppear { if let target { scroller.scrollTo(target.id, anchor: .center) } }
                .onChange(of: text) {
                    if let first = self.found?.rows.first { scroller.scrollTo(first.id, anchor: .top) }
                }
            }
            if let problem { Text(problem).foregroundStyle(Theme.error).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button(CommonTexts.cancel, role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                // Return is the field's, which an input method may need.
                Button(TicketChoiceTexts.choose) { takeTarget() }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(target == nil || !model.isOnline)
            }
        }
        .sheetSurface(width: Theme.Picker.width)
    }

    private func field(_ scroller: ScrollViewProxy) -> some View {
        HStack(spacing: Theme.Space.x2) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted).accessibilityHidden(true)
            SearchField(
                name: TicketChoiceTexts.search,
                onChange: { (text, pointed) = ($0, nil) },
                onMove: { move($0, scroller) },
                onChoose: { takeTarget() },
                onCancel: { dismiss() }
            )
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, Theme.Space.x2)
        .frame(height: Theme.Picker.field)
        .overlay { RoundedRectangle(cornerRadius: Theme.Radius.button).strokeBorder(Theme.border) }
    }

    @ViewBuilder private func list(_ found: (project: GitLabProject, rows: [TicketList.Row])?, pointed: Int?)
        -> some View
    {
        if let found, !found.rows.isEmpty {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(found.rows) { row in
                        line(row, isPointed: row.id == pointed) { take(row, of: found.project) }
                    }
                }
            }
            .accessibilityLabel(TicketsTexts.tickets)
        } else {
            Text(TicketChoiceTexts.nothingFound)
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func line(_ row: TicketList.Row, isPointed: Bool, take: @escaping () -> Void) -> some View {
        HStack(spacing: Theme.Space.x2) {
            Text(verbatim: "#\(row.issue.iid)")
                .font(Typeface.code(Theme.TextSize.label))
                .foregroundStyle(Theme.muted)
                .frame(width: Theme.Picker.number, alignment: .leading)
            Text(verbatim: row.issue.title).lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Space.x2)
        .frame(height: Theme.Picker.row)
        .background(isPointed ? Theme.pointed : .clear, in: .rect(cornerRadius: Theme.Radius.button))
        .contentShape(.rect)
        .onTapGesture(count: 2, perform: take)
        .simultaneousGesture(TapGesture().onEnded { pointed = row.issue.iid })
        .help(row.issue.title)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "#\(row.issue.iid), \(row.issue.title)"))
        .accessibilityAddTraits(isPointed ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, take)
    }

    /// Goes round at both ends, as the space selector does.
    private func move(_ step: Int, _ scroller: ScrollViewProxy) {
        guard let rows = found?.rows, let target = target(in: rows), let index = rows.firstIndex(of: target) else {
            return
        }
        let next = rows[(index + step + rows.count) % rows.count]
        pointed = next.issue.iid
        scroller.scrollTo(next.id)
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [
                .announcement: "#\(next.issue.iid), \(next.issue.title)",
                .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ])
    }

    private func takeTarget() {
        if let found, let row = target(in: found.rows) { take(row, of: found.project) }
    }

    private func take(_ row: TicketList.Row, of project: GitLabProject) {
        guard !saving else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await model.choose(.ticket(row.issue.iid, in: project), for: item.address)
                dismiss()
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}
