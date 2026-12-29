import GitLab
import HerdrCore
import SwiftUI

/// What the user chose for a ticket that does not exist yet.
struct NewTicketDraft: Equatable {
    var title = ""
    var description = ""
    var status = TicketStatus.backlog
    /// The id of a member of the project.
    var assignee: Int?
    var labels: Set<String> = []
    /// The id of an epic or of a milestone.
    var goal: String?

    /// What is sent, or nil without a title. The status is one of its labels, when the project has one for it.
    func ticket(in entry: SpaceTickets.Entry) -> NewTicket? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let statusLabel = entry.settings.labels.statusLabel(status, among: entry.tickets?.labels ?? [])
        return NewTicket(
            title: title, description: description, labels: (statusLabel.map { [$0] } ?? []) + labels.sorted(),
            assignee: entry.tickets?.members?.first { $0.id == assignee },
            goal: goal.flatMap { entry.list?.goal($0)?.goal })
    }
}

/// Writes a ticket, then creates it in the project. It stays open until GitLab has it, with what was typed.
struct NewTicketSheet: View {
    let space: Space
    let tickets: SpaceTickets
    @State private var draft: NewTicketDraft
    @State private var problem: String?
    @State private var isSending = false
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?

    private enum Field { case title, description }

    init(space: Space, status: TicketStatus, goal: String?, tickets: SpaceTickets) {
        (self.space, self.tickets) = (space, tickets)
        _draft = State(initialValue: NewTicketDraft(status: status, goal: goal))
    }

    private var entry: SpaceTickets.Entry? { tickets.entries[space.id] }
    private var ticket: NewTicket? { entry.flatMap(draft.ticket(in:)) }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x3) {
            Text(NewTicketTexts.newTicket).sheetTitle()
            if let editing = TicketEditing(tickets, space: space.id) { fields(editing).disabled(isSending) }
            if let labels = ticket?.labels, !labels.isEmpty {
                paragraph(NewTicketTexts.labelsToSend(labels.joined(separator: ", ")), Theme.muted)
            }
            if let problem { paragraph(problem, Theme.error).textSelection(.enabled) }
            buttons
        }
        .sheetSurface(width: Theme.NewTicket.width)
        .interactiveDismissDisabled(isSending)
        .onAppear { focus = .title }
    }

    private func fields(_ editing: TicketEditing) -> some View {
        Form {
            TextField(NewTicketTexts.title, text: $draft.title)
                .focused($focus, equals: .title)
                .onSubmit { Task { await create() } }
            LabeledContent(NewTicketTexts.description) { description }
            Picker(GitLabTexts.status, selection: $draft.status) {
                ForEach(editing.newStatuses, id: \.self) { Text(LabelMeaning.status($0).title).tag($0) }
            }
            Picker(GitLabTexts.assignee, selection: $draft.assignee) {
                Text(GitLabTexts.nobody).tag(Int?.none)
                ForEach(editing.members) { Text(verbatim: $0.name).tag(Int?.some($0.id)) }
            }
            LabeledContent(GitLabTexts.labels) { labels(editing.labels) }
            Picker(NewTicketTexts.goal, selection: $draft.goal) {
                Text(NewTicketTexts.none).tag(String?.none)
                ForEach(entry?.list?.goals ?? []) { progress in
                    Text(verbatim: "\(progress.goal.kind.title) · \(progress.goal.title)").tag(
                        String?.some(progress.id))
                }
            }
        }
    }

    private var description: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.LaunchAgent.fieldRadius)
        return TextEditor(text: $draft.description)
            .font(Typeface.text(Theme.TextSize.body))
            .scrollContentBackground(.hidden)
            // With a mouse, macOS draws the track of the scroller even in an empty field.
            .scrollIndicators(.never)
            .padding(.vertical, Theme.Space.x1)
            .frame(height: Theme.NewTicket.description)
            .background(Theme.hover, in: shape)
            .overlay { shape.strokeBorder(Theme.border) }
            .focused($focus, equals: .description)
            .accessibilityLabel(NewTicketTexts.description)
            // Else its label is above it.
            .alignmentGuide(.firstTextBaseline) { _ in Theme.LaunchAgent.firstLine }
    }

    private func labels(_ all: [String]) -> some View {
        let chosen = draft.labels.sorted().joined(separator: ", ")
        return Menu(chosen.isEmpty ? NewTicketTexts.none : chosen) {
            ForEach(all, id: \.self) { label in
                Toggle(
                    label,
                    isOn: Binding(
                        get: { draft.labels.contains(label) },
                        set: { _ in draft.labels.formSymmetricDifference([label]) }))
            }
        }
        .disabled(all.isEmpty)
    }

    private var buttons: some View {
        HStack {
            if isSending { Text(NewTicketTexts.creating).foregroundStyle(Theme.muted) }
            Spacer()
            if !isSending { Button(CommonTexts.cancel, role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction) }
            Button(NewTicketTexts.create) { Task { await create() } }
                // In the description, Return is a new line.
                .keyboardShortcut(focus == .description ? nil : .defaultAction)
                .buttonStyle(PrimaryButtonStyle())
                .disabled(ticket == nil || isSending)
        }
    }

    private func paragraph(_ text: String, _ color: Color) -> some View {
        Text(text).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
    }

    private func create() async {
        guard !isSending, let ticket else { return }
        (isSending, problem) = (true, nil)
        defer { isSending = false }
        do {
            try await tickets.create(ticket, in: space.id)
            dismiss()
        } catch let refused as GitLabProblem {
            problem = refused.creationMessage
        } catch is CancellationError {
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}
