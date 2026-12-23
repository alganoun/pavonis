import HerdrCore
import SwiftUI

/// Where a note is written, over the diff and beside its line.
struct NoteCard: View {
    let review: BranchReview
    @FocusState private var isFocused: Bool

    var body: some View {
        if let note = review.writing { card(note) }
    }

    private func card(_ note: ReviewNote) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card)
        let row = review.writingPlace.row
        let line = row.flatMap { review.text?.rows[$0].line } ?? note.line
        return VStack(alignment: .leading, spacing: Theme.Space.x2) {
            HStack(spacing: Theme.Space.x2) {
                Text("Note").font(Typeface.text(Theme.TextSize.label, .semibold)).foregroundStyle(Theme.text)
                Text(verbatim: line.shown).font(Typeface.code(Theme.TextSize.label)).foregroundStyle(Theme.done)
                if row == nil {
                    Text("Cette ligne a changé depuis.").foregroundStyle(Theme.waiting).lineLimit(1)
                }
            }
            .font(Typeface.text(Theme.TextSize.label))
            TextEditor(text: Binding(get: { review.writing?.text ?? "" }, set: review.type))
                .font(Typeface.text(Theme.TextSize.body))
                .scrollContentBackground(.hidden)
                .scrollIndicators(.never)
                .focused($isFocused)
                .onKeyPress(.escape) {
                    review.closeNote()
                    return .handled
                }
                .overlay(alignment: .topLeading) {
                    if note.text.isEmpty {
                        Text("Ce que l’agent doit savoir de cette ligne…")
                            .foregroundStyle(Theme.muted)
                            .padding(.leading, Theme.Page.editorInset)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityLabel("Note sur la ligne \(line.number)")
                // AppKit puts the text a little to the right of its view.
                .padding(.leading, -Theme.Page.editorInset)
            HStack(spacing: Theme.Space.x2) {
                Text("Gardée sur ce Mac").font(Typeface.text(Theme.TextSize.label)).foregroundStyle(Theme.muted)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if !note.isEmpty { Button("Supprimer") { review.remove(note) }.buttonStyle(CardButtonStyle()) }
                Button("Fermer") { review.closeNote() }
                    .buttonStyle(CardButtonStyle())
                    .keyboardShortcut(.return, modifiers: .command)
                    .help("Fermer la note, qui est gardée (⌘↩)")
            }
        }
        .font(Typeface.text(Theme.TextSize.body))
        .foregroundStyle(Theme.text)
        .padding(Theme.Space.x3)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.raised, in: shape)
        .overlay { shape.strokeBorder(Theme.panelEdge) }
        .onAppear { isFocused = true }
    }
}

/// « Notes », above the diff, with how many there are.
struct NotesButton: View {
    let review: BranchReview

    var body: some View {
        let count = review.notes.count
        Button {
            review.isNotesListOpen.toggle()
        } label: {
            HStack(spacing: Theme.Tickets.switchIconGap) {
                Image(systemName: "bubble.left").font(.system(size: Theme.Changes.icon))
                Text("Notes")
                if count > 0 { Text(verbatim: "\(count)").monospacedDigit().foregroundStyle(Theme.done) }
            }
            .foregroundStyle(review.isNotesListOpen ? Theme.text : Theme.muted)
            .frame(height: Theme.Space.x6)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel(count > 0 ? "Notes, \(count)" : "Notes")
        .accessibilityAddTraits(review.isNotesListOpen ? .isSelected : [])
    }
}

/// All the notes of the folder, over the diff.
struct NotesList: View {
    let review: BranchReview

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.panel)
        let notes = review.notes
        Group {
            if notes.isEmpty {
                Text("Aucune note. Clique sur le + à gauche d’une ligne, ou appuie sur N dans le diff.")
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Theme.Space.x4)
            } else {
                ScrollView {
                    VStack(spacing: Theme.Space.x1) {
                        ForEach(notes) { NoteRow(note: $0, review: review) }
                    }
                    .padding(Theme.Space.x2)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: Theme.Changes.notesListHeight)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(width: Theme.Changes.notesList)
        .background(Theme.raised, in: shape)
        .overlay { shape.strokeBorder(Theme.panelEdge) }
        .shadow(color: Theme.shadow, radius: Theme.Space.x3, y: Theme.Space.x1)
        .padding(Theme.Space.x2)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Liste des notes")
    }
}

private struct NoteRow: View {
    let note: ReviewNote
    let review: BranchReview
    @State private var isHovered = false

    /// What the user must know before it is sent.
    private var warning: String? {
        guard let file = review.file(of: note) else {
            return "Ce fichier n’est plus dans les modifications : la note ne sera pas envoyée."
        }
        return file.fingerprint == note.version ? nil : "Le fichier a changé depuis."
    }

    var body: some View {
        let isGone = review.file(of: note) == nil
        HStack(alignment: .top, spacing: Theme.Space.x2) {
            Button {
                review.open(note)
            } label: {
                VStack(alignment: .leading, spacing: Theme.Space.x1) {
                    HStack(spacing: Theme.Space.x2) {
                        Text(verbatim: (note.path as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Text(verbatim: note.line.shown).foregroundStyle(Theme.done).fixedSize()
                    }
                    .font(Typeface.code(Theme.TextSize.label))
                    .foregroundStyle(Theme.muted)
                    Text(verbatim: note.text).lineLimit(3).multilineTextAlignment(.leading)
                        .foregroundStyle(isGone ? Theme.muted : Theme.text)
                    if let warning {
                        Text(warning).font(Typeface.text(Theme.TextSize.label)).foregroundStyle(Theme.waiting)
                            .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(isGone)
            .help(note.path)
            Button {
                review.remove(note)
            } label: {
                Image(systemName: "trash").font(.system(size: Theme.TextSize.label)).foregroundStyle(Theme.muted)
                    .frame(width: Theme.Space.x6, height: Theme.Space.x6).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Supprimer la note")
            .accessibilityLabel("Supprimer la note")
        }
        .padding(Theme.Space.x2)
        .background(isHovered ? Theme.hover : .clear, in: .rect(cornerRadius: Theme.Radius.button))
        .onHover { isHovered = $0 }
    }
}

/// Under the diff: what gives the notes to the agent of the session, and what became of them.
struct ContinueBar: View {
    let model: AppModel
    let review: BranchReview
    let item: SessionItem

    private var agent: String { item.agent?.name ?? "l’agent" }

    var body: some View {
        HStack(spacing: Theme.Space.x4) {
            if let request = model.request(of: item.address), let space = model.space(of: item.address) {
                RequestLink(
                    request: request, details: model.tickets.entries[space.id]?.requests[request.iid]?.details
                ) { model.show(.request(request.iid), in: space) }
            }
            Spacer(minLength: 0)
            status
            if item.takesMessages {
                button
            } else if !review.notes.isEmpty {
                note("Ouvre les modifications d’un agent pour lui envoyer tes notes.")
            }
        }
        .padding(.horizontal, Theme.Changes.continueTrailing)
        .frame(height: Theme.Changes.continueBar)
    }

    private var button: some View {
        let count = review.notesToSend.count
        let isRunning = if case .running = review.sending { true } else { false }
        return Button {
            Task { await model.continueReview(in: item.address) }
        } label: {
            HStack(spacing: Theme.Space.x2) {
                Image(systemName: "text.bubble").font(.system(size: Theme.Changes.icon))
                Text("Continuer avec \(agent)")
                if count > 0 { Text(verbatim: "· \(count.notes)").foregroundStyle(Theme.done) }
            }
            .foregroundStyle(Theme.muted)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .disabled(isRunning || !model.canContinue(in: item.address))
        .help(count > 0 ? "Envoyer \(count.notes) à \(agent), en un message" : "Écrire à \(agent) dans son terminal")
    }

    @ViewBuilder private var status: some View {
        switch review.sending {
        case .none: EmptyView()
        case .running(let count): note("Envoi de \(count.notes)…")
        case .sent(let count): note("\(count.notes) envoyée\(count > 1 ? "s" : "") à \(agent)", Theme.working)
        case .failed(let error): note(words(error), Theme.error)
        }
    }

    private func words(_ error: CoreError) -> String {
        switch error {
        case .remote("blocked", _): "\(agent) attend une réponse. Réponds-lui d’abord."
        case .disconnected: "Connexion perdue. Vérifie le terminal avant de renvoyer."
        default: "Pas envoyé. \(error.localizedDescription)"
        }
    }

    private func note(_ text: String, _ color: Color = Theme.muted) -> some View {
        Text(verbatim: text).foregroundStyle(color).lineLimit(1).truncationMode(.tail).help(text)
    }
}

extension Int {
    /// « 3 notes »
    fileprivate var notes: String { "\(self) note\(self > 1 ? "s" : "")" }
}
