import CloudAgents
import SwiftUI

/// Where a cloud agent that waits for an answer gets it, or one of Cursor what to do next, with what will be sent.
struct CloudAnswerField: View {
    let cloud: CloudFollowing
    let agent: CloudAgent
    let source: CloudFollowing.Source
    var focus: FocusState<Bool>.Binding

    private var draft: AnswerDraft { cloud.answer(to: agent) }
    private var isOfGitLab: Bool { source.service == .gitLab }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(isOfGitLab ? CloudAnswerTexts.answerOnGitLab : CloudAnswerTexts.continueWithCursor)
                .font(Typeface.text(Theme.Page.text, .semibold))
                .frame(height: Theme.Cloud.line)
                .accessibilityAddTraits(.isHeader)
            if !cloud.canWrite(to: source) {
                note(CloudAnswerTexts.allowChangesToAnswer(in: agent.repository.project), Theme.muted)
                    .padding(.top, Theme.Cloud.answerTop)
            } else if draft.step == .sent {
                note(isOfGitLab ? CloudAnswerTexts.answerSent : CloudAnswerTexts.messageSent, Theme.muted)
                    .padding(.top, Theme.Cloud.answerTop)
            } else {
                field.padding(.top, Theme.Cloud.answerTop)
                if case .failed(let problem) = draft.step {
                    note(problem.sendingMessage(to: source.service), problem == .changed ? Theme.waiting : Theme.error)
                        .padding(.top, Theme.Cloud.stepsTextTop)
                }
                steps.padding(.top, Theme.Cloud.stepsTextTop)
            }
        }
    }

    private var field: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.row)
        return VStack(spacing: 0) {
            TextEditor(text: Binding(get: { draft.text }, set: { cloud.type($0, to: agent.id) }))
                .font(Typeface.text(Theme.Page.text))
                .scrollContentBackground(.hidden)
                // With a mouse, macOS draws the track of the scroller even in an empty field.
                .scrollIndicators(.never)
                .focused(focus)
                .disabled(!draft.canEdit)
                .overlay(alignment: .topLeading) {
                    if draft.text.isEmpty {
                        Text(isOfGitLab ? CloudAnswerTexts.answerInTicket : CloudAnswerTexts.whatNext)
                            .font(Typeface.text(Theme.Page.text))
                            .foregroundStyle(Theme.muted)
                            .padding(.leading, Theme.Page.editorInset)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityLabel(isOfGitLab ? CloudAnswerTexts.spokenAnswer : CloudAnswerTexts.spokenMessage)
                .padding(.horizontal, Theme.Cloud.answerInset)
                .padding(.top, Theme.Cloud.answerTextTop)
            HStack(spacing: Theme.Space.x3) {
                Text(draft.step == .running ? CommonTexts.sending : "⌘ ↩")
                    .font(Typeface.text(Theme.TextSize.label))
                    .foregroundStyle(Theme.muted)
                    .accessibilityHidden(draft.step != .running)
                Spacer(minLength: 0)
                send
            }
            .padding(Theme.Cloud.answerInset)
        }
        .frame(height: Theme.Cloud.answer)
        .background(Theme.raised, in: shape)
        .overlay { shape.strokeBorder(focus.wrappedValue ? Theme.edge : Theme.border) }
    }

    private var send: some View {
        let onGitLab = draft.isPublished ? CloudAnswerTexts.startAgentAgain : CloudAnswerTexts.commentAndStartAgain
        let title = isOfGitLab ? onGitLab : CloudAnswerTexts.sendAndStartAgain
        return Button(title) { Task { await cloud.sendAnswer(to: agent.id) } }
            .buttonStyle(CardButtonStyle(isMain: true))
            .keyboardShortcut(focus.wrappedValue ? .init(.return, modifiers: .command) : nil)
            .help("\(title) (⌘↩)")
            .disabled(!draft.canSend)
    }

    /// What the button sends, before it is pressed.
    private var steps: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch source.start {
            case .labels(let trigger, _):
                Text(verbatim: CloudAnswerTexts.firstPublishComment(on: agent.id.key)).strikethrough(draft.isPublished)
                Text(CloudAnswerTexts.thenAddLabelAgain(Text(verbatim: trigger).font(code)))
            case .cursor:
                Text(CloudAnswerTexts.goesOnInCursor)
            }
        }
        .font(Typeface.text(Theme.TextSize.label))
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var code: Font { Typeface.code(Theme.TextSize.label) }

    private func note(_ text: String, _ color: Color) -> some View {
        Text(verbatim: text)
            .font(Typeface.text(Theme.TextSize.body))
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
    }
}
