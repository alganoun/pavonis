import SwiftUI

/// Where a message for the agent is written, under its conversation, and « Arrêter » while it works.
struct MessageField: View {
    let model: AppModel
    let item: SessionItem
    /// False while something else in the window has the keyboard, such as the space selector.
    let takesKeys: Bool
    @FocusState private var isFocused: Bool
    @State private var isStopping = false

    private var draft: MessageDraft { model.message(to: item.address) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Conversation.cardRadius)
        VStack(alignment: .leading, spacing: Theme.Space.x2) {
            editor
            Spacer(minLength: 0)
            HStack(spacing: Theme.Conversation.buttonGap) {
                status
                Spacer(minLength: 0)
                if item.status == .working { stop }
                if item.status != .working || !draft.text.isEmpty { send }
            }
        }
        .padding([.horizontal, .bottom], Theme.Conversation.fieldInset)
        .padding(.top, Theme.Conversation.fieldTextTop)
        .frame(minHeight: Theme.Conversation.field)
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.raised, in: shape)
        .overlay { shape.strokeBorder(isFocused ? Theme.edge : Theme.border) }
        .padding(.horizontal, Theme.Conversation.margin)
        .padding(.bottom, Theme.Conversation.fieldBottom)
        .background(Theme.surface)
        .background {
            // The same key goes to the field, then sends.
            if takesKeys {
                Button(MessageTexts.typeToAgent) { if isFocused { sendDraft() } else { isFocused = true } }
                    .keyboardShortcut(.return, modifiers: .command)
                    .opacity(0)
                    .accessibilityHidden(true)
            }
        }
    }

    private var editor: some View {
        // As tall as its text: an editor takes all the room that it is given.
        Text(verbatim: draft.text + " ")
            .font(Typeface.text(Theme.Page.text))
            .lineLimit(1...Theme.Conversation.fieldLines)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .hidden()
            .overlay {
                TextEditor(text: Binding(get: { draft.text }, set: { model.type($0, to: item.address) }))
                    .font(Typeface.text(Theme.Page.text))
                    .scrollContentBackground(.hidden)
                    .scrollIndicators(.never)
                    .focused($isFocused)
                    .disabled(draft.step == .sending)
                    .accessibilityLabel(MessageTexts.spokenMessage)
                    // AppKit puts the text a little to the right of its view.
                    .padding(.horizontal, -Theme.Page.editorInset)
            }
            .overlay(alignment: .topLeading) {
                if draft.text.isEmpty {
                    Text(item.status == .working ? MessageTexts.addDetail : MessageTexts.typeToAgentHere)
                        .font(Typeface.text(Theme.Page.text))
                        .foregroundStyle(Theme.muted)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }

    private var send: some View {
        Button(CommonTexts.send, action: sendDraft)
            .buttonStyle(CardButtonStyle(isMain: true))
            .help(MessageTexts.sendWithShortcut)
            .disabled(!canSend)
    }

    private var canSend: Bool { draft.canSend && model.isOnline && item.status != .waiting }

    private func sendDraft() { if canSend { Task { await model.sendMessage(to: item.address) } } }

    private var stop: some View {
        Button {
            isStopping = true
            Task {
                await model.stopAgent(of: item.address)
                isStopping = false
            }
        } label: {
            Label {
                Text(MessageTexts.stop)
            } icon: {
                RoundedRectangle(cornerRadius: Theme.Conversation.stopRadius)
                    .frame(width: Theme.Conversation.stopIcon, height: Theme.Conversation.stopIcon)
            }
        }
        .buttonStyle(CardButtonStyle())
        .keyboardShortcut(takesKeys ? .init(".", modifiers: .command) : nil)
        .help(MessageTexts.stopWithShortcut)
        .disabled(isStopping || !model.isOnline)
    }

    @ViewBuilder private var status: some View {
        switch draft.step {
        case .writing:
            if item.status == .waiting {
                note(MessageTexts.answerFirst)
            } else {
                note(isFocused ? "⌘ ↩" : "").accessibilityHidden(true)
            }
        case .sending: note(CommonTexts.sending)
        case .failed(let problem):
            note(problem.words, Theme.error)
            if [.halfTyped, .command].contains(problem) {
                Button(CommonTexts.viewTerminal) { model.answer(item.address) }.buttonStyle(CardButtonStyle())
            }
        }
    }

    private func note(_ text: String, _ color: Color = Theme.muted) -> some View {
        Text(verbatim: text)
            .font(Typeface.text(Theme.TextSize.label))
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }
}
