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

/// Makes a branch and a folder for a ticket, then starts an agent in it.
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

    private enum Field { case command, message }

    private var canStart: Bool {
        draft != nil && !isStarting && model.isOnline && !AgentCommand(text: agent.command).argv.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x3) {
            Text("Lancer un agent").sheetTitle()
            Text(verbatim: "#\(row.issue.iid) · \(row.issue.title)").foregroundStyle(Theme.muted).lineLimit(2)
            fields.disabled(isStarting)
            if let draft { paragraph(note(draft), Theme.muted) }
            if let problem { paragraph(problem, Theme.error).textSelection(.enabled) }
            buttons
        }
        .sheetSurface(width: Theme.LaunchAgent.width)
        // Nothing may start after a cancel.
        .interactiveDismissDisabled(isStarting)
        .onAppear {
            agent.command = lastCommand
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
                LabeledContent("Message") { message }
            }
            .disabled(draft == nil)
        }
        .autocorrectionDisabled()
        .onSubmit { Task { await start() } }
    }

    private var message: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.LaunchAgent.fieldRadius)
        return TextEditor(text: $agent.message)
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
