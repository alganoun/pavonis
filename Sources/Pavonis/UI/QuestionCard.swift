import AgentConversation
import SwiftUI

/// What the agent waits for, with its answers. The terminal shows the same question, and the first answer counts.
struct QuestionCard: View {
    let asked: Conversations.Pending
    let answer: (HeldQuestion.Answer) -> Void
    let openTerminal: () -> Void
    /// The labels that are chosen, by the text of their question.
    @State private var chosen: [String: [String]] = [:]
    /// The second click of a double click on the card before must not answer this one.
    @State private var takesClicks = false

    private var question: PendingQuestion { asked.question }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Conversation.requestGap) {
            if case .ask(let questions) = question.call.action {
                ForEach(questions, id: \.text) { options(of: $0) }
                    .disabled(asked.isAnswered)
            } else {
                Text(verbatim: question.call.permission).fontWeight(.semibold)
                if let details = question.details, !details.isEmpty {
                    Detail(text: details)
                }
                if let reason = question.reason, !reason.isEmpty {
                    Text(verbatim: QuestionTexts.reason(reason))
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: Theme.Conversation.buttonGap) {
                Group {
                    if case .ask(let questions) = question.call.action {
                        Button(QuestionTexts.answer) { answer(.choices(chosen)) }
                            .buttonStyle(CardButtonStyle(isMain: true))
                            .disabled(!questions.allSatisfy { chosen[$0.text]?.isEmpty == false })
                    } else {
                        Button(QuestionTexts.allow) { answer(.allow) }
                            .buttonStyle(CardButtonStyle(isMain: true))
                            .help(QuestionTexts.allowOnce)
                        Button(QuestionTexts.deny) { answer(.refuse) }
                            .buttonStyle(CardButtonStyle())
                            .help(QuestionTexts.denyAndStop)
                    }
                }
                .disabled(asked.isAnswered)
                TerminalAnswerButton(action: openTerminal)
                if asked.isAnswered {
                    Text(QuestionTexts.answerSent)
                        .font(Typeface.text(Theme.TextSize.label))
                        .foregroundStyle(Theme.muted)
                }
            }
        }
        .waitingCard()
        .allowsHitTesting(takesClicks)
        .task {
            try? await Task.sleep(for: .seconds(0.5))
            takesClicks = true
        }
    }

    private func options(of question: ToolCall.Question) -> some View {
        VStack(alignment: .leading, spacing: Theme.Conversation.optionGap) {
            Text(verbatim: question.text).fontWeight(.semibold)
            ForEach(question.options.indices, id: \.self) { index in
                option(question.options[index], of: question)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func option(_ option: ToolCall.Question.Option, of question: ToolCall.Question) -> some View {
        let isChosen = chosen[question.text]?.contains(option.label) == true
        let name = question.allowsMany ? "square" : "circle"
        let mark = question.allowsMany ? "checkmark.square.fill" : "largecircle.fill.circle"
        return Button {
            choose(option.label, of: question)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.x2) {
                Image(systemName: isChosen ? mark : name)
                    .font(.system(size: Theme.Conversation.optionMark))
                    .foregroundStyle(isChosen ? Theme.text : Theme.muted)
                    .accessibilityHidden(true)
                Text(verbatim: option.label)
                if let description = option.description {
                    Text(verbatim: description).foregroundStyle(Theme.muted).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel([option.label, option.description].compactMap(\.self).joined(separator: ", "))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func choose(_ label: String, of question: ToolCall.Question) {
        guard question.allowsMany else { return chosen[question.text] = [label] }
        let labels = Set(chosen[question.text] ?? []).symmetricDifference([label])
        // In the order of the options, as the terminal gives them.
        chosen[question.text] = question.options.map(\.label).filter(labels.contains)
    }
}

/// « Répondre dans le terminal », where every answer is.
struct TerminalAnswerButton: View {
    var isMain = false
    let action: () -> Void

    var body: some View {
        Button(action: action) { Label(QuestionTexts.answerInTerminal, systemImage: "apple.terminal") }
            .buttonStyle(CardButtonStyle(isMain: isMain))
    }
}

extension View {
    /// The card of an agent that waits for an answer.
    func waitingCard() -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.row)
        return font(Typeface.text(Theme.Page.text))
            .textSelection(.enabled)
            .padding(Theme.Conversation.requestInset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.Activity.card, in: shape)
            .overlay { shape.strokeBorder(Theme.waitingEdge) }
    }
}
