import CloudAgents
import Git
import GitLab
import HerdrCore
import SwiftUI

/// What the buttons that start an agent on a ticket show.
struct LaunchAgentLabel: View {
    /// The robot alone, where there is no room for the words.
    var isShort = false

    var body: some View {
        HStack(spacing: Theme.LaunchAgent.iconGap) {
            BotIcon(size: Theme.LaunchAgent.icon)
            if !isShort { Text("Lancer un agent") }
        }
    }
}

/// Starts an agent on a ticket: on this Mac, in a branch and a folder made for it, or in the cloud, with a label or
/// with Cursor.
struct LaunchAgentSheet: View {
    let row: TicketList.Row
    let space: Space
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("agentCommand") private var lastCommand = AgentCommand.claudeCode
    /// Nil until the repository is read, and when it cannot be.
    @State private var draft: AgentDraft?
    @State private var agent = TicketAgent(folder: "", branch: "", start: "", message: "")
    @State private var problem: String?
    @State private var isStarting = false
    @FocusState private var focus: Field?

    @State private var place = Place.mac
    /// The first cloud agent of a project is confirmed on a step of its own.
    @State private var isConfirming = false
    @State private var cloudProblem: CloudFailure?
    /// What Cursor is asked. It has the text of the ticket, as Cursor cannot read it.
    @State private var prompt = ""

    private enum Field { case command, message, back }
    private enum Place: Hashable {
        case mac
        case cloud(CloudService)
    }

    private struct CloudFailure {
        let service: CloudService
        let text: String
    }

    /// The services that can start an agent for this space.
    private var sources: [CloudFollowing.Source] { model.cloudSources(for: space) }
    /// The chosen one. Nil on this Mac.
    private var source: CloudFollowing.Source? { sources.first { place == .cloud($0.service) } }

    /// The agent of the user that is at work on the ticket. Those of Cursor are not tied to a ticket.
    private var working: CloudAgent? {
        guard let source, source.service == .gitLab else { return nil }
        return source.agents.first {
            $0.id.key == String(row.issue.iid) && [.queued, .running, .needsInput].contains($0.status)
        }
    }

    /// The agent of Cursor that may have started: the same one is asked for again, so its message stays as it was sent.
    private var unconfirmedPrompt: String? {
        sources.first { $0.service == .cursor }.flatMap {
            model.cloud.unconfirmedPrompt(named: AppModel.cloudName(of: row.issue), in: $0.id)
        }
    }

    /// Nothing can be started there now. An agent that is at work can still be seen.
    private func isBlocked(_ source: CloudFollowing.Source) -> Bool {
        working == nil && source.problem?.blocksStarting == true
    }

    private var canStartInCloud: Bool {
        guard !isStarting, let source, !isBlocked(source) else { return false }
        return source.service != .cursor || !prompt.allSatisfy(\.isWhitespace)
    }

    private var canStart: Bool {
        draft != nil && !isStarting && model.isOnline && !AgentCommand(text: agent.command).argv.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x3) {
            if let source, isConfirming {
                confirmation(source)
            } else {
                Text("Lancer un agent").sheetTitle()
                Text(verbatim: "#\(row.issue.iid) · \(row.issue.title)").foregroundStyle(Theme.muted).lineLimit(2)
                if !sources.isEmpty { places }
                if let source {
                    if let advice = source.advice {
                        CloudAdviceView(advice: advice, act: act).disabled(isStarting)
                    }
                    cloudSteps(source)
                    cloudButtons(source)
                } else {
                    if let gap = model.cloudGap(for: space) {
                        CloudAdviceNote(advice: gap, act: act).disabled(isStarting)
                    }
                    fields.disabled(isStarting)
                    if let draft { paragraph(note(draft), Theme.muted) }
                    if let problem { paragraph(problem, Theme.error).textSelection(.enabled) }
                    buttons
                }
            }
        }
        .sheetSurface(width: Theme.LaunchAgent.width)
        // Nothing may start after a cancel.
        .interactiveDismissDisabled(isStarting)
        .onAppear {
            agent.command = lastCommand
            prompt = unconfirmedPrompt ?? TicketAgent.message(for: row.issue)
            focus = .command
        }
        .task { await prepare() }
    }

    private var fields: some View {
        Form {
            TextField("Commande", text: $agent.command, prompt: Text(AgentCommand.claudeCode))
                .focused($focus, equals: .command)
            Group {
                TextField("Dossier", text: $agent.folder)
                TextField("Branche", text: $agent.branch)
                TextField("À partir de", text: $agent.start)
                LabeledContent("Message") { message($agent.message) }
            }
            .disabled(draft == nil)
        }
        .autocorrectionDisabled()
        .onSubmit { Task { await start() } }
    }

    private func message(_ text: Binding<String>) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.LaunchAgent.fieldRadius)
        return TextEditor(text: text)
            .font(Typeface.text(Theme.TextSize.body))
            .scrollContentBackground(.hidden)
            .padding(.vertical, Theme.Space.x1)
            .frame(height: Theme.LaunchAgent.message)
            .background(Theme.hover, in: shape)
            .overlay { shape.strokeBorder(Theme.border) }
            .focused($focus, equals: .message)
            .accessibilityLabel("Message")
            // Else its label is above it.
            .alignmentGuide(.firstTextBaseline) { _ in Theme.LaunchAgent.firstLine }
    }

    private var buttons: some View {
        HStack {
            if isStarting {
                Text("Création du dossier…").foregroundStyle(Theme.muted)
            } else if draft == nil, problem == nil {
                Text("Lecture du dépôt…").foregroundStyle(Theme.muted)
            }
            Spacer()
            if !isStarting { Button("Annuler", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction) }
            Button("Démarrer") { Task { await start() } }
                // In the message, Return is a new line.
                .keyboardShortcut(focus == .message ? nil : .defaultAction)
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!canStart)
        }
    }

    // MARK: In the cloud

    private var places: some View {
        SegmentedSwitch(
            choices: [.init(value: Place.mac, title: "Sur ce Mac", icon: "laptopcomputer")]
                + sources.map {
                    .init(value: .cloud($0.service), title: "Via \($0.service.words)", icon: "cloud")
                },
            chosen: place, height: Theme.Tickets.switchHeight, chosenHeight: Theme.Tickets.switchChosen
        ) { place = $0 }
        .frame(width: sources.count > 1 ? Theme.LaunchAgent.allPlaces : Theme.LaunchAgent.places)
        .disabled(isStarting)
        // Else the label takes the place of those of the two buttons.
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Où l’agent travaille")
    }

    /// What will be sent, before it is.
    @ViewBuilder private func cloudSteps(_ source: CloudFollowing.Source) -> some View {
        if let working {
            paragraph("Ton agent cloud est déjà sur ce ticket : \(working.status.words.lowercased()).", Theme.text)
        } else if isBlocked(source) {
            // Its advice is in place of what would be sent.
        } else if case .cursor(let config) = source.start {
            message($prompt).disabled(
                isStarting || unconfirmedPrompt != nil)
            VStack(alignment: .leading, spacing: Theme.Space.x1) {
                if let branch = config.startingBranch {
                    Text("Cursor travaille dans \(source.repository.project), à partir de \(code(branch)).")
                } else {
                    Text(
                        verbatim:
                            "Cursor travaille dans \(source.repository.project), à partir de la branche par défaut.")
                }
                if config.opensMergeRequest { Text("Il ouvre une merge request quand il a terminé.") }
            }
            .fixedSize(horizontal: false, vertical: true)
            paragraph("L’agent utilise ta clé et compte dans ton abonnement Cursor.", Theme.muted)
        } else if case .labels(let trigger, let followLabel) = source.start {
            let verb = row.issue.labels.contains(trigger) ? "Reposer" : "Poser"
            let label = code(trigger)
            let follow = followLabel.flatMap { row.issue.labels.contains($0) ? nil : $0 }
            VStack(alignment: .leading, spacing: Theme.Space.x1) {
                Text("1. \(verb) le label \(label) sur #\(String(row.issue.iid)).")
                if let follow { Text("    Avec \(code(follow)), qui sert à suivre l’agent.") }
                Text(verbatim: "2. Le bot du projet \(source.repository.project) lance l’agent.")
            }
            paragraph("L’agent travaille sur GitLab, pas sur ce Mac. Sa page le suit.", Theme.muted)
        }
        if let cloudProblem, cloudProblem.service == source.service {
            paragraph(cloudProblem.text, Theme.error).textSelection(.enabled)
        }
    }

    /// The settings take the place of the sheet.
    private func act(on action: CloudAdvice.Action) {
        if case .settings = action { dismiss() }
        model.act(on: action)
    }

    private func code(_ label: String) -> Text {
        Text(verbatim: label).font(Typeface.code(Theme.TextSize.label))
    }

    private func cloudButtons(_ source: CloudFollowing.Source) -> some View {
        HStack {
            if isStarting { Text("Envoi à \(source.service.words)…").foregroundStyle(Theme.muted) }
            Spacer()
            if !isStarting { Button("Annuler", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction) }
            Button(working == nil ? "Démarrer" : "Voir l’agent") {
                if let working {
                    model.page = .cloud(working.id)
                    dismiss()
                } else if model.tickets.entries[space.id]?.settings.starts(source.service) == true {
                    Task { await startInCloud(with: source.service, isConfirmed: false) }
                } else {
                    isConfirming = true
                }
            }
            // In the message, Return is a new line.
            .keyboardShortcut(focus == .message ? nil : .defaultAction)
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!canStartInCloud)
        }
    }

    /// Its button is at the other end from « Démarrer » and has no key: a double click or a second Return starts nothing.
    @ViewBuilder private func confirmation(_ source: CloudFollowing.Source) -> some View {
        Text(
            verbatim:
                "Lancer un premier agent \(source.service == .cursor ? "Cursor" : "cloud") dans \(source.repository.project) ?"
        ).sheetTitle()
        switch source.start {
        case .labels(let trigger, _):
            paragraph(
                "Le label \(trigger) sera posé sur le ticket #\(row.issue.iid) de \(source.repository.host). Le bot de ce "
                    + "projet y travaillera en ton nom. Pavonis ne le redemandera plus pour ce projet.", Theme.text)
        case .cursor:
            paragraph(
                "Le message, avec le texte du ticket #\(row.issue.iid), sera envoyé à Cursor. L’agent travaillera sur "
                    + "\(source.repository.host) avec ta clé, et Cursor peut te le facturer. Pavonis ne le redemandera "
                    + "plus pour ce projet.", Theme.text)
        }
        HStack {
            Button("Lancer dans \(source.repository.project)") {
                Task { await startInCloud(with: source.service, isConfirmed: true) }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!canStartInCloud)
            Spacer()
            Button("Retour") { isConfirming = false }
                .keyboardShortcut(.cancelAction)
                // With the keyboard navigation of macOS, a second press of Space must not start it.
                .focused($focus, equals: .back)
                .onAppear { focus = .back }
        }
    }

    private func startInCloud(with service: CloudService, isConfirmed: Bool) async {
        guard !isStarting else { return }
        (isStarting, isConfirming, cloudProblem) = (true, false, nil)
        defer { isStarting = false }
        do {
            try await model.startCloudAgent(
                on: row.issue, with: service, saying: prompt, in: space, isConfirmed: isConfirmed)
            dismiss()
        } catch {
            let problem = error as? CloudAgentError
            cloudProblem = CloudFailure(
                service: service, text: problem?.sendingMessage(to: service) ?? error.localizedDescription)
        }
    }

    private func paragraph(_ text: String, _ color: Color) -> some View {
        Text(text).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
    }

    private func note(_ draft: AgentDraft) -> String {
        var lines = ["L’agent travaille dans un nouveau dossier, sur sa branche."]
        if let folder = draft.leftOut {
            lines.append(
                "Les changements non commités de « \((folder as NSString).abbreviatingWithTildeInPath) » n’y seront pas."
            )
        }
        if let usual = draft.taken {
            lines.append("La branche « \(usual) » ou son dossier existe déjà : un autre nom est proposé.")
        }
        return lines.joined(separator: " ")
    }

    private func prepare() async {
        do {
            var read = try await model.prepareAgent(on: row, in: space)
            // It may have been typed meanwhile.
            read.agent.command = agent.command
            (draft, agent) = (read, read.agent)
        } catch {
            problem = error.localizedDescription
        }
    }

    private func start() async {
        guard canStart else { return }
        (isStarting, problem) = (true, nil)
        defer { isStarting = false }
        do {
            try await model.start(agent, on: row.issue.iid, in: space)
            lastCommand = agent.command
            dismiss()
        } catch GitProblem.refused(let words) {
            problem = "\(GitProblem.refused(words).localizedDescription)\nAucun agent n’a été lancé."
        } catch {
            problem = AgentCommand(text: agent.command).explain(error)
        }
    }
}
