import GitLab
import SwiftUI

/// Where a comment is written, under those of a ticket.
struct CommentField: View {
    let editing: TicketEditing
    let iid: Int
    /// False until the comments are read: the others are told from those that the user has seen.
    let isRead: Bool
    var focus: FocusState<Bool>.Binding

    private var draft: CommentDraft { editing.comment(on: iid) }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Page.sectionGap) {
            field
            HStack(alignment: .top, spacing: Theme.Space.x3) {
                status
                Spacer(minLength: 0)
                send
            }
        }
    }

    private var field: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card)
        return TextEditor(
            text: Binding(get: { draft.text }, set: { editing.tickets.type($0, on: iid, in: editing.space) })
        )
        .font(Typeface.text(Theme.Page.text))
        .scrollContentBackground(.hidden)
        // With a mouse, macOS draws the track of the scroller even in an empty field.
        .scrollIndicators(.never)
        .focused(focus)
        .disabled(draft.isBusy)
        .padding(.horizontal, Theme.Page.fieldInset)
        .padding(.vertical, Theme.Page.fieldInset)
        .frame(height: Theme.Page.commentField)
        .background(Theme.raised, in: shape)
        .overlay { shape.strokeBorder(focus.wrappedValue ? Theme.edge : Theme.border) }
        .overlay(alignment: .topLeading) {
            if draft.text.isEmpty {
                Text(CommentTexts.placeholder)
                    .font(Typeface.text(Theme.Page.text))
                    .foregroundStyle(Theme.muted)
                    .padding(.leading, Theme.Page.fieldInset + Theme.Page.editorInset)
                    .padding(.top, Theme.Page.fieldInset)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityLabel(CommentTexts.comment)
    }

    private var send: some View {
        var title = CommentTexts.send
        if case .changed = draft.step { title = CommentTexts.sendAnyway }
        return Button(title) { editing.tickets.sendComment(of: iid, in: editing.space) }
            .buttonStyle(CardButtonStyle())
            .keyboardShortcut(focus.wrappedValue ? .init(.return, modifiers: .command) : nil)
            .help(CommentTexts.withShortcut(title))
            .disabled(!isRead || draft.isBusy || draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    @ViewBuilder private var status: some View {
        switch draft.step {
        case .ready: EmptyView()
        case .running: note(GitLabTexts.sending, Theme.muted)
        case .changed:
            note(CommentTexts.newOnesArrived, Theme.waiting)
        case .failed(let problem): note(CommentTexts.notSent(because: problem.writeMessage), Theme.error)
        case .sent(let posted):
            switch posted.removal {
            case .running: note(CommentTexts.deleting, Theme.muted)
            case .no:
                note(CommentTexts.sent, Theme.muted)
                undo
            case .failed(let problem):
                note(CommentTexts.notDeleted(because: problem.writeMessage), Theme.error)
                undo
            }
        }
    }

    private var undo: some View {
        Button(GitLabTexts.undo) { editing.tickets.undoComment(of: iid, in: editing.space) }
            .buttonStyle(CardButtonStyle())
            .help(CommentTexts.undoExplanation)
    }

    private func note(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(Typeface.text(Theme.TextSize.body))
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            .frame(minHeight: Theme.Card.button)
    }
}
