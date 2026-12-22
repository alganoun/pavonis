import SwiftUI

/// The card of board 03, for a window that has no session to show.
struct WelcomeCard<Content: View>: View {
    /// Nil for a card that says one sentence.
    var title: String?
    let text: String
    var titleColor = Theme.text
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Card.spacing) {
            if let title {
                Text(title)
                    .font(Typeface.text(Theme.TextSize.card, .semibold))
                    .foregroundStyle(titleColor)
                    .frame(minHeight: Theme.Card.title)
                    .accessibilityAddTraits(.isHeader)
            }
            Text(text)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            content
        }
        .padding(Theme.Card.padding)
        .frame(maxWidth: Theme.Card.width, alignment: .leading)
        .background(Theme.rail, in: .rect(cornerRadius: Theme.Radius.card))
        .overlay { RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.border) }
        .padding(Theme.Space.x4)
    }
}

/// A button of the card: the main one is light, the others have a border.
struct CardButtonStyle: ButtonStyle {
    var isMain = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.button)
        configuration.label
            .labelStyle(CardLabelStyle())
            .font(Typeface.text(Theme.TextSize.label, .medium))
            .lineLimit(1)
            .foregroundStyle(isMain ? Theme.surface : Theme.text)
            .padding(.horizontal, Theme.Card.buttonInset)
            .frame(height: Theme.Card.button)
            .background(isMain ? Theme.accent : Theme.raised, in: shape)
            .overlay { if !isMain { shape.strokeBorder(Theme.border) } }
            .contentShape(shape)
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.8 : 1)
    }
}

/// The system puts more room after an icon than the board.
private struct CardLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Theme.Card.iconGap) {
            configuration.icon
            configuration.title
        }
    }
}

/// No space yet. The form is already filled, so that one key creates the first one.
struct FirstSpace: View {
    let model: AppModel
    /// False while something else in the window has the keyboard, such as the space selector.
    let takesKeys: Bool

    var body: some View {
        WelcomeCard(
            title: "Crée ton premier espace", text: "Un espace réunit les sessions d’un projet, avec son dossier."
        ) {
            SpaceForm(model: model, draft: .first, takesReturn: takesKeys)
        }
    }
}

/// A space without a session: one of the agents of this Mac, or a terminal.
struct EmptySpace: View {
    let model: AppModel
    let dialogs: Dialogs
    /// False while something else in the window has the keyboard, such as the space selector.
    let takesKeys: Bool
    /// The command typed last in "Nouvel agent": its program is proposed first.
    @AppStorage("agentCommand") private var lastCommand = AgentCommand.claudeCode
    @State private var picked: AgentProgram?
    @State private var starting = false

    private var agents: [AgentProgram] { model.installedAgents ?? [] }
    private var chosen: AgentProgram? {
        let last = AgentCommand(text: lastCommand).argv.first
        return agents.first { $0 == picked } ?? agents.first { $0.command == last } ?? agents.first
    }

    var body: some View {
        // Closing the last session of a space is no first launch.
        WelcomeCard(title: model.items.isEmpty ? "Premier lancement" : "Aucune session", text: text) {
            if !agents.isEmpty { choices }
            HStack(spacing: Theme.Card.spacing) {
                if model.installedAgents?.isEmpty != true {
                    Button {
                        if let chosen { start([chosen.command]) }
                    } label: {
                        Label("Lancer un agent", systemImage: "plus")
                    }
                    .buttonStyle(CardButtonStyle(isMain: true))
                    .keyboardShortcut(takesKeys ? .defaultAction : nil)
                    .disabled(chosen == nil)
                }
                let isOnlyChoice = model.installedAgents?.isEmpty == true
                Button {
                    start([])
                } label: {
                    Label("Terminal seul", systemImage: "apple.terminal")
                }
                .buttonStyle(CardButtonStyle(isMain: isOnlyChoice))
                .keyboardShortcut(takesKeys && isOnlyChoice ? .defaultAction : nil)
                .help("Terminal seul (⌘T)")
            }
            .disabled(starting)
        }
        .task { await model.findAgents() }
        // The user may come back from installing one.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.findAgents() }
        }
    }

    private var text: String {
        guard let found = model.installedAgents else { return "Recherche des agents de ce Mac…" }
        if found.isEmpty {
            let names = AgentProgram.allCases.map(\.name).formatted(
                .list(type: .or).locale(Locale(identifier: "fr_FR")))
            return "Aucun agent trouvé sur ce Mac. Installe \(names), puis reviens ici. Le terminal reste accessible."
        }
        return "Aucun agent dans cet espace. Le terminal reste accessible."
    }

    private var choices: some View {
        HStack(spacing: Theme.Card.spacing) {
            ForEach(agents, id: \.self) { agent in
                let isChosen = agent == chosen
                Button {
                    picked = agent
                } label: {
                    HStack(spacing: Theme.Space.x2) {
                        AgentLogo(program: agent, isSelected: false)
                        Text(agent.name).foregroundStyle(isChosen ? Theme.text : Theme.muted)
                    }
                    .padding(.horizontal, Theme.Card.choiceInset)
                    .frame(height: Theme.Card.button)
                    .background(isChosen ? Theme.hover : .clear, in: .rect(cornerRadius: Theme.Radius.button))
                    .overlay {
                        RoundedRectangle(cornerRadius: Theme.Radius.button)
                            .strokeBorder(isChosen ? Theme.edge : .clear)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .background {
            // Without the "Full Keyboard Access" of macOS, buttons never get the focus: the keys are for the window.
            Group {
                Button("Agent précédent") { move(-1) }.keyboardShortcut(.leftArrow, modifiers: [])
                Button("Agent suivant") { move(1) }.keyboardShortcut(.rightArrow, modifiers: [])
            }
            .disabled(!takesKeys)
            .opacity(0)
            .accessibilityHidden(true)
        }
    }

    private func move(_ step: Int) {
        guard let index = agents.firstIndex(where: { $0 == chosen }) else { return }
        picked = agents[(index + step + agents.count) % agents.count]
    }

    private func start(_ argv: [String]) {
        guard !starting else { return }
        starting = true
        let space = model.currentSpace
        Task {
            // Once started, the session takes the place of this card.
            do { try await model.start(argv, in: space) } catch {
                dialogs.failure = AgentCommand(text: argv.joined(separator: " ")).explain(error)
                starting = false
            }
        }
    }
}
