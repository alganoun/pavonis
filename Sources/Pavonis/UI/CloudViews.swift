import CloudAgents
import SwiftUI

/// The cloud agents in the sidebar: the rows of each repository, then a line that says how recent they are.
struct CloudSection: View {
    let cloud: CloudFollowing
    /// The row that the sidebar lights.
    let listed: SidebarRow?
    /// Opens the settings, or asks again.
    let act: (CloudAdvice.Action) -> Void

    var body: some View {
        Section {
            ForEach(cloud.sources) { source in
                ForEach(source.ordered, id: \.row) { CloudRow(agent: $0, isSelected: $0.row == listed).sidebarRow() }
                CloudLine(text: source.line, help: source.help, advice: source.advice, act: act)
            }
            if let advice = cloud.advice { CloudLine(advice: advice, act: act) }
        } header: {
            SectionHeader(title: "Cloud", count: cloud.sources.reduce(0) { $0 + $1.agents.count }) {
                CloudSettingsButton { act(.settings(nil)) }
            }
        }
        .collapsible(false)
    }
}

/// A row that is not an agent: the line of a source, with what to do when something is wrong, or what the whole section
/// says.
private struct CloudLine: View {
    /// Nil for the advice of the section, which says what happens itself.
    var text: String?
    var help = ""
    let advice: CloudAdvice?
    let act: (CloudAdvice.Action) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Cloud.adviceTextGap) {
            if let text { Text(text) }
            if let advice { CloudAdviceNote(advice: advice, saysWhatHappens: text == nil, act: act) }
        }
        .font(Typeface.text(Theme.TextSize.secondary))
        .foregroundStyle(Theme.muted)
        // A sidebar list cuts a text at one line.
        .lineLimit(nil)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, minHeight: Theme.Row.line, alignment: .leading)
        .padding(.leading, Theme.Row.tileX)
        .padding(.trailing, Theme.Row.trailing)
        // So that its button is not taken for the one of what follows.
        .padding(.bottom, advice == nil ? 0 : Theme.Space.x2)
        .help(help)
        .sidebarRow()
        .selectionDisabled()
    }
}

/// An advice in a card, on the page of an agent and in the sheet that starts one.
struct CloudAdviceView: View {
    let advice: CloudAdvice
    let act: (CloudAdvice.Action) -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.row)
        HStack(alignment: .firstTextBaseline, spacing: Theme.Cloud.adviceIconGap) {
            Image(systemName: advice.isProblem ? "exclamationmark.triangle" : "info.circle")
                .foregroundStyle(advice.isProblem ? Theme.error : Theme.muted)
                .frame(width: Theme.Cloud.icon)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Cloud.adviceButtonTop) {
                VStack(alignment: .leading, spacing: Theme.Cloud.adviceTextGap) {
                    Text(verbatim: advice.happens).font(Typeface.text(Theme.TextSize.body, .semibold))
                    Text(verbatim: advice.todo).foregroundStyle(Theme.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                if let action = advice.action {
                    Button(action.title) { act(action) }.buttonStyle(CardButtonStyle())
                }
            }
        }
        .font(Typeface.text(Theme.TextSize.body))
        .padding(Theme.Cloud.cardInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.raised, in: shape)
        .overlay { shape.strokeBorder(Theme.border) }
    }
}

/// An advice where there is little room: muted text, and the button as words.
struct CloudAdviceNote: View {
    let advice: CloudAdvice
    /// False under a line that says it already.
    var saysWhatHappens = true
    let act: (CloudAdvice.Action) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Cloud.adviceTextGap) {
            VStack(alignment: .leading, spacing: 0) {
                if saysWhatHappens { Text(verbatim: advice.happens) }
                Text(verbatim: advice.todo)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            if let action = advice.action {
                Button {
                    act(action)
                } label: {
                    Text(action.title).underline().contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.text)
            }
        }
        .foregroundStyle(Theme.muted)
    }
}

extension CloudAdvice.Action {
    /// What its button says.
    var title: String {
        switch self {
        case .settings: "Ouvrir les réglages"
        case .retry: "Réessayer"
        }
    }
}

/// Its number and title, then its service, its project and what it is doing. An agent of Cursor has no number.
private struct CloudRow: View {
    let agent: CloudAgent
    let isSelected: Bool
    @State private var isHovered = false

    var body: some View {
        let waits = agent.status == .needsInput
        VStack(alignment: .leading, spacing: Theme.Row.secondCentre - Theme.Row.titleCentre - Theme.Row.line) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Cloud.numberGap) {
                if let number = agent.number {
                    Text(verbatim: number)
                        .font(Typeface.text(Theme.TextSize.secondary))
                        .foregroundStyle(Theme.muted)
                        .layoutPriority(1)
                }
                Text(verbatim: agent.name)
                    .font(Typeface.text(Theme.TextSize.body, .semibold))
                    .foregroundStyle(Theme.text)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: Theme.Row.line)
            HStack(spacing: 0) {
                CloudServiceChip(service: agent.id.service)
                Text(verbatim: agent.repository.project)
                    .foregroundStyle(Theme.muted)
                    .truncationMode(.middle)
                    .padding(.leading, Theme.Cloud.projectGap)
                Spacer(minLength: Theme.Space.x1)
                HStack(spacing: Theme.Space.x1) {
                    CloudStatusIcon(status: agent.status)
                    Text(agent.status.rowWords)
                        .font(Typeface.text(Theme.TextSize.secondary, waits ? .semibold : .medium))
                        .foregroundStyle(agent.status.color)
                }
                .layoutPriority(1)
            }
            .font(Typeface.text(Theme.TextSize.secondary))
            .frame(height: Theme.Row.line)
        }
        .lineLimit(1)
        .padding(.top, Theme.Row.titleCentre - Theme.Row.line / 2)
        .padding(.leading, Theme.Cloud.leading)
        .padding(.trailing, Theme.Cloud.trailing)
        .frame(height: Theme.Row.agentHeight, alignment: .top)
        .background(SystemHighlightRemover())
        .background {
            if waits {
                WaitingBackground(isSelected: isSelected)
            } else {
                RowBackground(isSelected: isSelected, isHovered: isHovered)
            }
        }
        .onHover { isHovered = $0 }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(agent.spoken)
        .help("\(agent.title)\n\(agent.repository.project)")
    }
}

/// The row of an agent that waits for an answer: tinted, with a bar at its left that follows its corners.
private struct WaitingBackground: View {
    let isSelected: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.row)
        shape.fill(Theme.Cloud.waitingRow)
            .overlay(alignment: .leading) { Theme.waiting.frame(width: Theme.Cloud.waitingBar) }
            .clipShape(shape)
            .overlay { if isSelected { shape.strokeBorder(Theme.Cloud.waitingRowEdge) } }
    }
}

/// The gear that opens the settings of the cloud agents.
struct CloudSettingsButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "gearshape")
                .font(.system(size: Theme.iconSize, weight: .medium))
                .foregroundStyle(Theme.muted)
                .frame(width: Theme.Space.x6, height: Theme.Space.x6)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("Réglages des agents cloud")
        .accessibilityLabel("Réglages des agents cloud")
    }
}

/// The service of an agent.
struct CloudServiceChip: View {
    let service: CloudService
    var fill = Theme.raised

    var body: some View {
        HStack(spacing: Theme.Cloud.chipIconGap) {
            CloudServiceIcon(service: service)
            Text(verbatim: service.words)
        }
        .font(Typeface.text(Theme.Cloud.chipText))
        .foregroundStyle(Theme.rowText)
        .frame(width: Theme.Cloud.chip.width, height: Theme.Cloud.chip.height)
        .background(fill, in: .rect(cornerRadius: Theme.Cloud.chipRadius))
    }
}

struct CloudServiceIcon: View {
    let service: CloudService

    var body: some View {
        Group {
            switch service {
            case .gitLab:
                GitLabShape()
                    .stroke(style: StrokeStyle(lineWidth: Theme.Cloud.chipIconLine, lineCap: .round, lineJoin: .round))
            case .cursor: Image(systemName: "shippingbox").font(.system(size: Theme.Cloud.chipSymbol))
            }
        }
        .frame(width: Theme.Cloud.chipIcon, height: Theme.Cloud.chipIcon)
        .accessibilityHidden(true)
    }
}

/// The outline of the tanuki of boards 04 and 17, on the same 16 x 16 grid as `StatusShape`.
private struct GitLabShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        func line(_ points: (CGFloat, CGFloat)...) { path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) }) }
        line((3, 2), (5.7, 5.8), (10.3, 5.8), (13, 2), (14.7, 8.8), (8, 14), (1.3, 8.8))
        path.closeSubpath()
        line((5.7, 5.8), (8, 14), (10.3, 5.8))
        return path.applying(CGAffineTransform(scaleX: rect.width / 16, y: rect.height / 16))
    }
}

/// The icons of the sessions where the status is the same, else a symbol.
struct CloudStatusIcon: View {
    let status: CloudAgentStatus

    var body: some View {
        if let same = status.ofSession {
            StatusIcon(status: same)
        } else {
            Image(systemName: status == .queued ? "hourglass" : status == .cancelled ? "nosign" : "questionmark")
                .font(.system(size: Theme.Row.cloudSymbol, weight: .medium))
                .foregroundStyle(Theme.muted)
                .frame(width: Theme.iconSize, height: Theme.iconSize)
                .accessibilityHidden(true)
        }
    }
}

extension CloudService {
    var words: String {
        switch self {
        case .gitLab: "GitLab"
        case .cursor: "Cursor"
        }
    }
}

extension CloudAgentStatus {
    var words: String {
        switch self {
        case .queued: "En file"
        case .running: "En cours"
        case .finished: "Terminé"
        case .needsInput: "Réponse attendue"
        case .error: "Erreur"
        case .cancelled: "Annulé"
        case .unknown: "Inconnu"
        }
    }

    /// In a row, what is asked of the user.
    var rowWords: String { self == .needsInput ? "Répondre" : words }

    fileprivate var ofSession: SessionStatus? {
        switch self {
        case .running: .working
        case .finished: .done
        case .needsInput: .waiting
        case .error: .error
        case .queued, .cancelled, .unknown: nil
        }
    }

    var color: Color { ofSession?.color ?? Theme.muted }
}

extension CloudAgent {
    var row: SidebarRow { .cloud(id) }

    /// The one of its issue.
    var number: String? { id.service == .gitLab ? "#\(id.key)" : nil }

    /// With its number when it has one.
    var title: String { [number, name].compactMap(\.self).joined(separator: " ") }

    /// What VoiceOver reads for its row.
    var spoken: String { [number, name, status.words].compactMap(\.self).joined(separator: ", ") }
}

extension CloudFollowing.Source {
    /// « périodique » as a forge is asked from time to time, then when it last answered. Cursor also sends live events.
    var line: String {
        let service = service.words
        guard let problem else {
            let time = answeredAt?.dayAndTime ?? "lecture…"
            return self.service == .gitLab ? "\(service) · périodique · \(time)" : "\(service) · \(time)"
        }
        let known = answeredAt.map { " · état de \($0.dayAndTime)" } ?? ""
        return "\(service) · \(problem == .noToken && self.service == .cursor ? "aucune clé" : problem.words)\(known)"
    }

    /// Above the page of one of its agents, which says more than the rows only when something is wrong.
    var pageLine: String {
        if problem != nil { return line }
        return service == .gitLab ? "Suivi GitLab · périodique" : "Suivi Cursor"
    }

    var help: String {
        let address = "\(repository.host)/\(repository.project)"
        guard let until = waitsUntil else { return address }
        return "\(address)\n\(service.words) demande d’attendre jusqu’à \(until.clockTime)."
    }
}

extension CloudFollowing.Problem {
    fileprivate var words: String {
        switch self {
        case .noToken: "aucun token"
        case .keychain: "Trousseau fermé"
        case .provider(.notAllowed): "accès refusé"
        case .provider(.notFound): "projet introuvable"
        case .provider(.unreachable): "injoignable"
        case .provider(.tooManyRequests): "trop de demandes"
        // The others are never the result of a reading.
        case .provider(.badAnswer), .provider(.unsupported), .provider(.refused), .provider(.busy),
            .provider(.changed), .provider(.onlyPublished):
            "réponse inattendue"
        }
    }
}
