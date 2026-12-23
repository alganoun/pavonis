import GitLab
import SwiftUI

/// Beside the diff: why its file changes, what to look at, and how the whole change compares with the ticket. An agent
/// writes it when the user asks.
struct GuideView: View {
    let model: AppModel
    let review: BranchReview
    let item: SessionItem
    let openPage: (URL) -> Void

    private var ticket: Issue? { model.ticket(of: item.address)?.issue }
    /// The agents of this Mac that can write one. Nil until they are looked for.
    private var agents: [AgentProgram]? { model.installedAgents?.filter(GuideWriter.agents.contains) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // Nothing while the diff of a new choice is not there.
                if review.fileOnScreen != nil {
                    if let guide = review.guide {
                        problem.padding(.bottom, Theme.Space.x3)
                        GuideText(
                            guide: guide, balance: balance(of: guide), go: review.go,
                            openTicket: ticket.flatMap { $0.iid == guide.balance?.ticket ? $0.page : nil }
                                .map { page in { openPage(page) } }
                        ) { again(guide.agent) }
                    } else if review.diff?.text.rows.contains(where: { $0.kind.isCode }) != true {
                        paragraph("Ce fichier n’a pas de ligne à expliquer.")
                    } else {
                        missing
                    }
                } else if review.position == nil {
                    paragraph("Un guide explique un seul fichier. Choisis-en un.")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Changes.guideInset)
            .padding(.top, Theme.Changes.guideTop)
            .padding(.bottom, Theme.Space.x4)
        }
        // A new file starts at its top.
        .id(review.shown)
        .accessibilityLabel("Guide")
        .task { await model.findAgents() }
    }

    /// Nil when the guide has none, and without what it would be checked against, such as tickets not read yet.
    private func balance(of guide: ReviewGuide) -> String? {
        guard let balance = guide.balance, let compared = review.guideRequest(for: ticket)?.compared else { return nil }
        return compared == balance.compared
            ? balance.text
            : "Le ticket ou d’autres fichiers ont changé depuis. Régénère le guide pour un nouveau bilan."
    }

    // MARK: Without a guide

    @ViewBuilder private var missing: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x3) {
            Text(review.hasGuideOfOtherVersion ? "Ce fichier a changé depuis son guide" : "Aucun guide pour ce fichier")
                .font(Typeface.text(Theme.Changes.guideHeading, .semibold))
                .accessibilityAddTraits(.isHeader)
            if let writer = review.guideWriter {
                paragraph("\(writer.name) écrit le guide…")
            } else if let agents {
                if agents.isEmpty {
                    paragraph("Aucun agent de ce Mac ne sait l’écrire. Installe Claude Code ou Codex.")
                } else {
                    paragraph(
                        "Un agent peut expliquer pourquoi il change et quoi vérifier. Il reçoit le diff de la branche"
                            + (ticket.map { " et le ticket #\($0.iid)" } ?? "")
                            + ", sans rien pouvoir modifier. Il utilise ton abonnement.")
                    problem
                    ForEach(agents, id: \.self) { agent in
                        Button("Écrire avec \(agent.name)") { write(agent) }
                            .buttonStyle(CardButtonStyle())
                    }
                }
            }
        }
    }

    // MARK: Writing

    private func write(_ agent: AgentProgram) { review.writeGuide(with: agent, for: ticket) }

    /// « Régénérer », with the same agent or, when there are several, the one that is chosen.
    @ViewBuilder private func again(_ writer: AgentProgram) -> some View {
        if review.guideWriter != nil {
            Text("Écriture…").foregroundStyle(Theme.muted).fixedSize()
        } else if let agents, !agents.isEmpty {
            let label = HStack(spacing: Theme.Space.x2) {
                Image(systemName: "arrow.clockwise").font(.system(size: Theme.TextSize.label, weight: .medium))
                Text("Régénérer")
            }
            .foregroundStyle(Theme.muted)
            .contentShape(.rect)
            Group {
                if agents == [writer] {
                    Button {
                        write(writer)
                    } label: {
                        label
                    }
                } else {
                    Menu {
                        ForEach(agents, id: \.self) { agent in Button("Avec \(agent.name)") { write(agent) } }
                    } label: {
                        label
                    }
                    .menuStyle(.button)
                    .menuIndicator(.hidden)
                }
            }
            .buttonStyle(.plain)
            .fixedSize()
            .help("Écrire un nouveau guide de cette version du fichier")
        }
    }

    @ViewBuilder private var problem: some View {
        if let problem = review.guideProblem {
            paragraph(problem.words, Theme.error)
        }
    }

    private func paragraph(_ text: String, _ color: Color = Theme.muted) -> some View {
        Text(verbatim: text)
            .lineSpacing(Theme.Changes.guideLeading)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension GuideProblem {
    var words: String {
        switch self {
        case .noProgram(let agent): "« \(agent.command) » est introuvable dans le PATH de ton shell."
        case .tooLong: "Le diff de ce fichier est trop long pour un guide."
        case .tooSlow: "L’agent n’a pas répondu en cinq minutes."
        case .unreadable: "La réponse de l’agent n’est pas un guide."
        case .refused(let words): "L’agent a échoué. Il dit : \(words)"
        }
    }
}

extension ReviewGuide.Line {
    /// With the sign that a removed line has in the diff: the new file can have a line of that number too.
    var shown: String { isRemoved ? "-\(number)" : "L\(number)" }
}

/// A guide, as board 13 draws it.
private struct GuideText<Again: View>: View {
    let guide: ReviewGuide
    let balance: String?
    let go: (ReviewGuide.Line) -> Void
    /// Nil without a page to open.
    let openTicket: (() -> Void)?
    @ViewBuilder let again: Again

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: guide.title)
                .font(Typeface.text(Theme.Changes.guideTitle, .semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 0) {
                Image(nsImage: guide.agent.logo)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: Theme.Changes.guideLogo, height: Theme.Changes.guideLogo)
                    .foregroundStyle(guide.agent.ink)
                    .padding(.trailing, Theme.Space.x2)
                    .accessibilityHidden(true)
                Text("\(guide.agent.name)  ·  Analyse du fichier").foregroundStyle(Theme.muted).lineLimit(1)
                Spacer(minLength: Theme.Space.x2)
                again
            }
            .padding(.top, Theme.Space.x1)
            section("Pourquoi ce fichier change", guide.why)
            section("Ce qui change", guide.changes)
            if !guide.example.isEmpty {
                GuideExample(terms: guide.example).padding(.top, Theme.Space.x2)
            }
            if !guide.points.isEmpty || guide.lostPoints > 0 { points }
            if let balance, let ticket = guide.balance?.ticket { self.balance(balance, ticket) }
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(Typeface.text(Theme.Changes.guideHeading, .semibold))
            .accessibilityAddTraits(.isHeader)
    }

    private func text(_ text: String, _ color: Color = Theme.rowText) -> some View {
        Text(verbatim: text)
            .lineSpacing(Theme.Changes.guideLeading)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func section(_ title: String, _ words: String) -> some View {
        heading(title).padding(.top, Theme.Changes.guideSection)
        text(words).padding(.top, Theme.Space.x2)
    }

    @ViewBuilder private var points: some View {
        HStack(spacing: Theme.Space.x2) {
            Circle().fill(Theme.Changes.point)
                .frame(width: Theme.Changes.pointDot, height: Theme.Changes.pointDot)
                .accessibilityHidden(true)
            heading("Points d’attention")
            Text(verbatim: "\(guide.points.count)").foregroundStyle(Theme.muted)
        }
        .padding(.top, Theme.Changes.guideSection)
        ForEach(Array(guide.points.enumerated()), id: \.offset) { _, point in
            Button {
                go(point.line)
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Changes.pointTextGap) {
                    Text(verbatim: point.line.shown)
                        .font(Typeface.code(Theme.TextSize.label))
                        .foregroundStyle(Theme.Changes.point)
                        .padding(.horizontal, Theme.Space.x1)
                        .frame(minWidth: Theme.Changes.pointWidth)
                        .frame(height: Theme.Changes.pointHeight)
                        .background(Theme.Changes.pointFill, in: .rect(cornerRadius: Theme.Changes.pointRadius))
                        .fixedSize()
                    text(point.text).multilineTextAlignment(.leading)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(point.line.isRemoved ? "Montrer cette ligne supprimée" : "Montrer cette ligne")
            .accessibilityLabel(
                Text(
                    verbatim:
                        "\(point.line.isRemoved ? "Ligne supprimée" : "Ligne") \(point.line.number) : \(point.text)")
            )
            .padding(.top, Theme.Space.x2)
        }
        if guide.lostPoints > 0 {
            let many = guide.lostPoints > 1
            text(
                "\(guide.lostPoints) point\(many ? "s" : "") sans ligne dans ce diff \(many ? "ne sont" : "n’est") pas "
                    + "montré\(many ? "s" : "").", Theme.muted
            )
            .padding(.top, Theme.Space.x2)
        }
    }

    @ViewBuilder private func balance(_ words: String, _ ticket: Int) -> some View {
        Theme.border.frame(height: Theme.Bar.line).padding(.top, Theme.Space.x4)
        HStack(spacing: Theme.Space.x2) {
            Image(systemName: "square.on.square").font(.system(size: Theme.TextSize.label)).accessibilityHidden(true)
            heading("Bilan du ticket")
            Button {
                openTicket?()
            } label: {
                HStack(spacing: Theme.Space.x1) {
                    Text(verbatim: "#\(ticket)").font(Typeface.code(Theme.TextSize.label))
                    if openTicket != nil { Image(systemName: "arrow.up.right.square") }
                }
                .foregroundStyle(Theme.done)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(openTicket == nil)
            .help("Ouvrir dans GitLab")
            // Verbatim: else the number is read « 1 842 ».
            .accessibilityLabel(Text(verbatim: "Ouvrir le ticket \(ticket) dans GitLab"))
        }
        .padding(.top, Theme.Space.x3)
        text(words, Theme.muted).padding(.top, Theme.Space.x2)
    }
}

/// « Payé 240 € - Remboursé 60 € = Plafond 180 € », on one line when it fits.
private struct GuideExample: View {
    let terms: [ReviewGuide.Term]

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.button)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                ForEach(Array(terms.enumerated()), id: \.offset) { index, term in
                    if index > 0 {
                        Spacer(minLength: Theme.Space.x1)
                        sign(term).padding(.top, Theme.Space.x4)
                        Spacer(minLength: Theme.Space.x1)
                    }
                    VStack(alignment: .leading, spacing: Theme.Space.x1) {
                        label(term)
                        value(term, isLast: index == terms.count - 1)
                    }
                }
            }
            .frame(height: Theme.Changes.exampleHeight)
            Grid(alignment: .leading, verticalSpacing: Theme.Space.x1) {
                ForEach(Array(terms.enumerated()), id: \.offset) { index, term in
                    GridRow {
                        sign(term)
                        label(term)
                        value(term, isLast: index == terms.count - 1).gridColumnAlignment(.trailing)
                    }
                }
            }
            .padding(.vertical, Theme.Space.x2)
        }
        .padding(.horizontal, Theme.Changes.exampleInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.raised, in: shape)
        .overlay { shape.strokeBorder(Theme.border) }
        .accessibilityElement(children: .combine)
    }

    private func sign(_ term: ReviewGuide.Term) -> some View {
        Text(verbatim: term.sign).font(Typeface.code(Theme.TextSize.body)).foregroundStyle(Theme.muted)
    }

    private func label(_ term: ReviewGuide.Term) -> some View {
        Text(verbatim: term.label).font(Typeface.text(Theme.TextSize.secondary)).foregroundStyle(Theme.muted).lineLimit(
            1)
    }

    private func value(_ term: ReviewGuide.Term, isLast: Bool) -> some View {
        Text(verbatim: term.value)
            .font(Typeface.code(Theme.TextSize.body))
            .foregroundStyle(isLast ? Theme.working : Theme.text)
            .lineLimit(1)
    }
}
