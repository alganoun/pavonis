import CloudAgents
import SwiftUI

/// The cloud agents in the sidebar: the rows of each repository, then a line that says how recent they are.
struct CloudSection: View {
    let cloud: CloudFollowing

    var body: some View {
        Section {
            if cloud.hasUnreadableSettings { CloudLine(text: "Réglages des agents cloud illisibles") }
            ForEach(cloud.sources) { source in
                ForEach(source.ordered, id: \.row) { CloudRow(agent: $0).sidebarRow().selectionDisabled() }
                CloudLine(text: source.line, help: source.help)
            }
        } header: {
            SectionHeader(title: "Cloud", count: cloud.sources.reduce(0) { $0 + $1.agents.count }) {}
        }
        .collapsible(false)
    }
}

private struct CloudLine: View {
    let text: String
    var help = ""

    var body: some View {
        Text(text)
            .font(Typeface.text(Theme.TextSize.secondary))
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: Theme.Row.line, alignment: .leading)
            .padding(.leading, Theme.Row.tileX)
            .padding(.trailing, Theme.Row.trailing)
            .help(help)
            .sidebarRow()
            .selectionDisabled()
    }
}

/// Its number and title, then its project and what it is doing. It has no page yet (#29).
private struct CloudRow: View {
    let agent: CloudAgent

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Row.secondCentre - Theme.Row.titleCentre - Theme.Row.line) {
            HStack(spacing: Theme.Space.x2) {
                Text("#\(agent.id.key)").foregroundStyle(Theme.muted).layoutPriority(1)
                Text(agent.name).foregroundStyle(Theme.text).truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .font(Typeface.text(Theme.TextSize.body))
            .frame(height: Theme.Row.line)
            HStack(spacing: Theme.Space.x2) {
                Text(agent.repository.project).foregroundStyle(Theme.muted).truncationMode(.middle)
                Spacer(minLength: 0)
                HStack(spacing: Theme.Space.x1) {
                    CloudStatusIcon(status: agent.status)
                    Text(agent.status.words).foregroundStyle(agent.status.color)
                }
                .layoutPriority(1)
            }
            .font(Typeface.text(Theme.TextSize.secondary))
            .frame(height: Theme.Row.line)
        }
        .lineLimit(1)
        .padding(.top, Theme.Row.titleCentre - Theme.Row.line / 2)
        .padding(.leading, Theme.Row.tileX)
        .padding(.trailing, Theme.Row.trailing)
        .frame(height: Theme.Row.agentHeight, alignment: .top)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(agent.spoken)
    }
}

/// The icons of the sessions where the status is the same, else a symbol.
private struct CloudStatusIcon: View {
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

    fileprivate var ofSession: SessionStatus? {
        switch self {
        case .running: .working
        case .finished: .done
        case .needsInput: .waiting
        case .error: .error
        case .queued, .cancelled, .unknown: nil
        }
    }

    fileprivate var color: Color { ofSession?.color ?? Theme.muted }
}

extension CloudAgent {
    var row: SidebarRow { .cloud(id) }

    /// What VoiceOver reads for its row.
    var spoken: String { "#\(id.key), \(name), \(status.words)" }
}

extension CloudFollowing.Source {
    /// « périodique » as a forge is asked from time to time, then when it last answered.
    var line: String {
        guard let problem else { return "GitLab · périodique · \(answeredAt?.dayAndTime ?? "lecture…")" }
        let known = answeredAt.map { " · état de \($0.dayAndTime)" } ?? ""
        return "GitLab · \(problem.words)\(known)"
    }

    var help: String {
        // A broken header can give a date that means nothing.
        guard case .provider(.tooManyRequests(let until?)) = problem, until.timeIntervalSinceNow <= 86400 else {
            return id
        }
        return "\(id)\nGitLab demande d’attendre jusqu’à \(until.clockTime)."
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
        case .provider(.badAnswer), .provider(.unsupported): "réponse inattendue"
        }
    }
}
