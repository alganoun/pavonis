import GitLab
import HerdrCore
import SwiftUI

/// Prepares the merge of a merge request, then asks to confirm it. Only « Fusionner », on the second step, merges. It is
/// at the other end of the row from « Continuer », and has no key: a double click or a second Return never merges.
struct MergeSheet: View {
    let space: Space
    let tickets: SpaceTickets
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?

    private enum Field { case message, squashMessage, back }

    private var entry: SpaceTickets.Entry? { tickets.entries[space.id] }
    private var merge: PendingMerge? { entry?.merge }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x3) {
            VStack(alignment: .leading, spacing: Theme.Space.x3) {
                if let merge { content(merge) }
            }
            // The same height for every step, so that « Retour » shows where « Continuer » was.
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(height: Theme.Merge.content, alignment: .top)
            buttons.frame(height: Theme.Card.button)
        }
        .font(Typeface.text(Theme.TextSize.body))
        .sheetSurface(width: Theme.Merge.width)
        .interactiveDismissDisabled(merge?.step == .sending)
        .onChange(of: merge == nil, initial: true) { if merge == nil { dismiss() } }
        .onDisappear { tickets.cancelMerge(in: space.id) }
    }

    @ViewBuilder private func content(_ merge: PendingMerge) -> some View {
        switch merge.state {
        case .reading:
            header(entry?.list?.request(merge.iid))
            paragraph("Lecture de la merge request…", Theme.muted)
        case .unread(let problem):
            header(entry?.list?.request(merge.iid))
            ReadProblem(problem: problem) { tickets.prepareMerge(merge.iid, in: space.id) }
        case .drafted(let draft, let step):
            if step == .confirming || step == .sending {
                confirmation(draft)
            } else {
                preparation(draft, step)
            }
        }
    }

    // MARK: Preparing

    private func header(_ request: MergeRequest?) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.x1) {
            Text("Préparer la fusion").sheetTitle()
            if let request {
                line("!\(request.iid) · \(request.title)")
                line("\(request.sourceBranch) → \(request.targetBranch)")
                    .font(Typeface.code(Theme.TextSize.label))
                    .foregroundStyle(Theme.muted)
            }
        }
    }

    @ViewBuilder private func preparation(_ draft: MergeDraft, _ step: PendingMerge.Step) -> some View {
        let request = draft.base.request
        header(request)
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.x3) {
                warning(draft.base, step)
                if let words = request.overWords {
                    paragraph(words, Theme.waiting)
                } else {
                    checks(draft.base)
                    fields(draft)
                }
                if let problem = entry?.requests[request.iid]?.problem {
                    paragraph("GitLab · \(problem.title)", Theme.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // From the top when a warning arrives, so that it is in sight.
        .id(step == .editing)
    }

    @ViewBuilder private func warning(_ sight: MergeSight, _ step: PendingMerge.Step) -> some View {
        switch step {
        // Once it is no longer open, it may be that Pavonis merged it: nothing is said of that here.
        case .changed(let since) where sight.request.state == "opened":
            VStack(alignment: .leading, spacing: Theme.Space.x1) {
                paragraph("La merge request a changé. Rien n’a été fusionné.", Theme.waiting)
                ForEach(MergeDifference.between(since, sight), id: \.self) { difference in
                    paragraph("• \(difference.line(sight))", Theme.waiting)
                }
            }
        case .failed(let problem):
            paragraph(problem.writeMessage, Theme.error).textSelection(.enabled)
        default: EmptyView()
        }
    }

    /// What is there, and what is missing.
    private func checks(_ sight: MergeSight) -> some View {
        let approvals = entry?.requests[sight.request.iid]?.details?.approvals
        let pipeline = sight.pipeline?.state
        return VStack(alignment: .leading, spacing: Theme.Request.checkGap) {
            CheckRow(words: pipeline?.pipelineTitle ?? "Aucun pipeline visible", isDone: pipeline == .passed)
            if let approvals, let words = approvals.words { CheckRow(words: words, isDone: approvals.left == 0) }
            ForEach(sight.words(approvals: approvals), id: \.self) { CheckRow(words: $0, isDone: sight.isMergeable) }
        }
    }

    @ViewBuilder private func fields(_ draft: MergeDraft) -> some View {
        let request = draft.base.request
        // Before the messages, so that a warning does not push them out of sight.
        VStack(alignment: .leading, spacing: Theme.Space.x1) {
            Toggle("Regrouper les commits en un seul", isOn: binding(\.squashes, draft.squashes))
                .disabled(draft.rules.squash != .free)
            if draft.rules.squash != .free {
                let words = draft.rules.squash == .always ? "l’impose" : "ne le permet pas"
                paragraph("Le projet \(words).", Theme.muted)
            }
            Toggle(isOn: binding(\.removesSource, draft.removesSource)) {
                line("Supprimer la branche \(request.sourceBranch) après la fusion")
            }
        }
        if draft.rules.makesMergeCommit {
            editor(
                "Message du commit de fusion", binding(\.message, draft.message), .message,
                height: Theme.Merge.message, isModelled: draft.rules.hasMergeTemplate)
        } else {
            paragraph("Aucun commit de fusion : \(request.targetBranch) avance jusqu’au dernier commit.", Theme.muted)
        }
        if draft.squashes {
            editor(
                "Message du commit regroupé", binding(\.squashMessage, draft.squashMessage), .squashMessage,
                height: Theme.Merge.squashMessage, isModelled: draft.rules.hasSquashTemplate)
        }
    }

    private func editor(
        _ title: String, _ text: Binding<String>, _ field: Field, height: CGFloat, isModelled: Bool
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.LaunchAgent.fieldRadius)
        return VStack(alignment: .leading, spacing: Theme.Space.x1) {
            Text(verbatim: title).foregroundStyle(Theme.muted)
            TextEditor(text: text)
                .font(Typeface.text(Theme.TextSize.body))
                .scrollContentBackground(.hidden)
                // With a mouse, macOS draws the track of the scroller even in an empty field.
                .scrollIndicators(.never)
                .padding(.vertical, Theme.Space.x1)
                .frame(height: height)
                .background(Theme.hover, in: shape)
                .overlay { shape.strokeBorder(Theme.border) }
                .overlay(alignment: .topLeading) {
                    if text.wrappedValue.isEmpty {
                        Text(isModelled ? "GitLab l’écrit avec le modèle du projet" : "GitLab l’écrit")
                            .foregroundStyle(Theme.muted)
                            .padding(Theme.Space.x1)
                            .allowsHitTesting(false)
                    }
                }
                .focused($focus, equals: field)
                .accessibilityLabel(title)
        }
    }

    private func binding<Value>(
        _ field: any WritableKeyPath<MergeDraft, Value> & Sendable, _ shown: Value
    ) -> Binding<Value> where Value: Sendable {
        Binding(
            get: { merge?.draft?[keyPath: field] ?? shown },
            set: { value in tickets.editMerge(in: space.id) { $0[keyPath: field] = value } })
    }

    // MARK: Confirming

    /// What will be sent, in plain words. The messages come last, as they can be long.
    @ViewBuilder private func confirmation(_ draft: MergeDraft) -> some View {
        let request = draft.base.request
        Text(verbatim: "Fusionner \(request.sourceBranch) dans \(request.targetBranch) ?")
            .sheetTitle()
            .lineLimit(2)
            .truncationMode(.middle)
        line("!\(request.iid) · \(request.title)")
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.x3) {
                line("La branche \(request.sourceBranch) sera \(draft.removesSource ? "supprimée" : "gardée").")
                if !draft.squashes { paragraph("Les commits sont gardés tels quels.", Theme.text) }
                if !draft.rules.makesMergeCommit {
                    paragraph("Aucun commit de fusion ne sera créé.", Theme.text)
                } else {
                    written("Un commit de fusion, avec ce message :", draft.message)
                }
                if draft.squashes {
                    written("Les commits sont regroupés en un seul, avec ce message :", draft.squashMessage)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        paragraph("Pavonis ne peut pas annuler une fusion.", Theme.waiting)
    }

    private func written(_ title: String, _ message: String) -> some View {
        let isEmpty = message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(alignment: .leading, spacing: Theme.Space.x1) {
            paragraph(title, Theme.text)
            paragraph(isEmpty ? "Écrit par GitLab." : message, Theme.muted).textSelection(.enabled)
        }
    }

    // MARK: Buttons

    private var buttons: some View {
        HStack(spacing: Theme.Space.x2) {
            switch merge?.step {
            case .sending:
                Text("Fusion…").foregroundStyle(Theme.muted)
                Spacer()
            case .confirming:
                button("Fusionner", isMain: true) { tickets.merge(in: space.id) }
                Spacer()
                button("Retour") { tickets.backToMerge(in: space.id) }
                    .keyboardShortcut(.cancelAction)
                    // With the keyboard navigation of macOS, a second press of Space must not reach « Fusionner ».
                    .focused($focus, equals: .back)
                    .onAppear { focus = .back }
            default:
                if let draft = merge?.draft {
                    button("Actualiser") { tickets.readRequest(draft.base.request.iid, in: space.id) }
                }
                Spacer()
                button("Annuler") { tickets.cancelMerge(in: space.id) }.keyboardShortcut(.cancelAction)
                button("Continuer", isMain: true) { tickets.askMerge(in: space.id) }
                    // In a message, Return is a new line.
                    .keyboardShortcut(focus == .message || focus == .squashMessage ? nil : .defaultAction)
                    .disabled(merge?.draft?.base.isMergeable != true)
            }
        }
    }

    /// All of one width, so that the ends of the two steps are at the same place.
    private func button(_ title: String, isMain: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(verbatim: title).frame(width: Theme.Merge.button) }
            .buttonStyle(CardButtonStyle(isMain: isMain))
    }

    // MARK: Text

    /// One line, whatever the length of a title or of a branch.
    private func line(_ text: String) -> some View {
        Text(verbatim: text).lineLimit(1).truncationMode(.middle).help(text)
    }

    private func paragraph(_ text: String, _ color: Color) -> some View {
        Text(verbatim: text).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
    }
}
