import GitLab
import SwiftUI

/// The merge requests of a space: the open ones, then those merged lately.
struct RequestsList: View {
    /// Nil when the project does not show them.
    let requests: [MergeRequest]?
    /// False while something else in the window has the keyboard, such as an open page.
    let takesKeys: Bool
    let open: (Int) -> Void
    let openPage: (URL) -> Void
    @State private var selection: Int?

    var body: some View {
        // One that was closed while its page was open is still among them.
        if let requests = requests?.filter({ $0.state != "closed" }), !requests.isEmpty {
            List(selection: $selection) {
                section("Ouvertes", requests.filter { $0.state == "opened" })
                section("Fusionnées", requests.filter { $0.state == "merged" })
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 0)
            .scrollContentBackground(.hidden)
            // A double click, and Return.
            .contextMenu(forSelectionType: Int.self) { iids in
                if let page = requests.first(where: { iids.contains($0.iid) })?.webUrl, page.isWebPage {
                    Button("Ouvrir dans GitLab") { openPage(page) }
                }
            } primaryAction: { iids in
                if let iid = iids.first { open(iid) }
            }
            .background { if takesKeys { ListFocus() } }
        } else {
            FileMessage(
                text: requests == nil
                    ? "GitLab ne montre pas les merge requests de ce projet à ton compte."
                    : "Aucune merge request ouverte, ni fusionnée récemment.")
        }
    }

    @ViewBuilder private func section(_ title: String, _ requests: [MergeRequest]) -> some View {
        if !requests.isEmpty {
            HStack(spacing: Theme.Tickets.countGap) {
                Text(title).font(Typeface.text(Theme.TextSize.body, .medium))
                Text(verbatim: "\(requests.count)").monospacedDigit().foregroundStyle(Theme.muted)
                Spacer(minLength: 0)
            }
            .padding(.leading, Theme.Request.listIconCentre - Theme.Tickets.margin - Theme.Request.icon / 2)
            .frame(height: Theme.Tickets.header)
            .background(Theme.rail, in: .rect(cornerRadius: Theme.Tickets.headerRadius))
            .padding(.vertical, Theme.Tickets.headerBottom)
            .background(SystemHighlightRemover())
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .selectionDisabled()
            .modifier(CellInsets())
            ForEach(requests, id: \.iid) { request in
                RequestRow(request: request, isSelected: selection == request.iid)
                    .accessibilityAction { open(request.iid) }
                    .modifier(CellInsets())
            }
        }
    }
}

/// A cell is not as far from the edges as a row must be: the content goes out of it by the difference.
private struct CellInsets: ViewModifier {
    func body(content: Content) -> some View {
        content
            .listRowInsets(
                EdgeInsets(
                    top: 0, leading: Theme.Tickets.margin - Theme.Tickets.cellLeading, bottom: 0,
                    trailing: Theme.Tickets.margin - Theme.Tickets.cellTrailing)
            )
            .listRowSeparator(.hidden)
    }
}

private struct RequestRow: View {
    let request: MergeRequest
    let isSelected: Bool
    @State private var isHovered = false

    var body: some View {
        let icon = Theme.Request.icon
        HStack(spacing: Theme.Space.x3) {
            RequestIcon(state: request.state)
                .padding(.leading, Theme.Request.listIconCentre - Theme.Tickets.margin - icon / 2)
            Text(verbatim: "!\(request.iid)").monospacedDigit().foregroundStyle(Theme.muted).fixedSize()
            Text(verbatim: request.title).lineLimit(1).truncationMode(.tail).help(request.title).layoutPriority(1)
            Text(verbatim: request.sourceBranch)
                .font(Typeface.code(Theme.TextSize.label))
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(request.sourceBranch)
            Spacer(minLength: 0)
            if let readiness = request.readiness { Tag(text: readiness.title).fixedSize() }
            Avatar(people: [request.author].compactMap(\.self))
            Text(request.updatedAt.ticketDay())
                .font(Typeface.text(Theme.TextSize.label))
                .foregroundStyle(Theme.muted)
                .fixedSize()
                .frame(width: Theme.Tickets.dateWidth, alignment: .trailing)
                .help("Mise à jour le \(request.updatedAt.longDayAndTime)")
                .padding(.trailing, Theme.Tickets.dateRight - Theme.Tickets.margin)
        }
        .font(Typeface.text(Theme.TextSize.body))
        .frame(height: Theme.Tickets.row)
        .background(SystemHighlightRemover())
        .background { RowBackground(isSelected: isSelected, isHovered: isHovered) }
        .onHover { isHovered = $0 }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var spoken: String {
        [
            "Merge request \(request.iid)", request.title, request.readiness?.title ?? request.stateTitle,
            request.author?.name, request.updatedAt.ticketDay(),
        ].compactMap(\.self).joined(separator: ", ")
    }
}

/// The mark of a merge request, in the color of its state.
struct RequestIcon: View {
    let state: String

    var body: some View {
        MergeRequestShape()
            .stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
            .foregroundStyle(state == "merged" ? Theme.done : state == "closed" ? Theme.muted : Theme.working)
            .frame(width: Theme.Request.icon, height: Theme.Request.icon)
            .accessibilityHidden(true)
    }
}
