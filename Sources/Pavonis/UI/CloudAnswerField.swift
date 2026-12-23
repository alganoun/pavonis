import CloudAgents
import SwiftUI

/// Where a cloud agent that waits for an answer gets it, with what will be sent.
struct CloudAnswerField: View {
    let cloud: CloudFollowing
    let agent: CloudAgent
    let triggerLabel: String
    var focus: FocusState<Bool>.Binding

    private var draft: AnswerDraft { cloud.answer(to: agent) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Répondre sur GitLab")
                .font(Typeface.text(Theme.Page.text, .semibold))
                .frame(height: Theme.Cloud.line)
                .accessibilityAddTraits(.isHeader)
            if !cloud.canWrite(to: agent.repository) {
                note(
                    "Pour répondre d’ici, ouvre « Projet GitLab… » dans le menu d’un espace de "
                        + "\(agent.repository.project) et autorise les changements.", Theme.muted
                )
                .padding(.top, Theme.Cloud.answerTop)
            } else if draft.step == .sent {
                note("Réponse envoyée. L’agent est relancé.", Theme.muted).padding(.top, Theme.Cloud.answerTop)
            } else {
                field.padding(.top, Theme.Cloud.answerTop)
                if case .failed(let problem) = draft.step {
                    note(problem.sendingMessage, problem == .changed ? Theme.waiting : Theme.error)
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
                        Text("Répondre dans le ticket…")
                            .font(Typeface.text(Theme.Page.text))
                            .foregroundStyle(Theme.muted)
                            .padding(.leading, Theme.Page.editorInset)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityLabel("Réponse")
                .padding(.horizontal, Theme.Cloud.answerInset)
                .padding(.top, Theme.Cloud.answerTextTop)
            HStack(spacing: Theme.Space.x3) {
                Text(draft.step == .running ? "Envoi…" : "⌘ ↩")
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
        let title = draft.isPublished ? "Relancer l’agent" : "Commenter et relancer"
        return Button(title) { Task { await cloud.sendAnswer(to: agent.id) } }
            .buttonStyle(CardButtonStyle(isMain: true))
            .keyboardShortcut(focus.wrappedValue ? .init(.return, modifiers: .command) : nil)
            .help("\(title) (⌘↩)")
            .disabled(!draft.canSend)
    }

    /// What the button sends, before it is pressed.
    private var steps: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "1. Publier un commentaire sur #\(agent.id.key).").strikethrough(draft.isPublished)
            Text("2. Reposer le label \(Text(verbatim: triggerLabel).font(code)) pour relancer le bot.")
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

extension CloudAgentError {
    /// Why an agent was not started or answered, and what is left to do. A second try never sends the same thing twice.
    var sendingMessage: String {
        switch self {
        case .notAllowed:
            "Accès refusé : il faut un token avec le droit « api », et un rôle dans le projet qui le permet."
        case .notFound: "GitLab ne trouve pas ce ticket, ou ton agent n’y est plus."
        case .unsupported: "Les changements dans GitLab ne sont plus autorisés pour ce projet."
        case .unreachable, .badAnswer:
            "GitLab n’a pas confirmé : il l’a peut-être reçu. Réessaie, rien ne sera envoyé deux fois."
        case .tooManyRequests(let until?) where until.timeIntervalSinceNow <= 86400:
            "GitLab demande d’attendre jusqu’à \(until.clockTime)."
        case .tooManyRequests: "GitLab demande d’attendre quelques minutes."
        case .busy: "L’agent cloud de quelqu’un d’autre travaille déjà sur ce ticket. Rien n’a été lancé."
        case .changed: "L’agent a changé depuis. Rien n’est parti : relis avant de renvoyer."
        case .onlyPublished(let reason):
            "Ton commentaire est publié, mais l’agent n’est pas relancé. \(reason.sendingMessage)"
        }
    }
}
