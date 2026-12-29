import HerdrCore
import SwiftUI

/// The command of a new agent, as typed: a program and its arguments, separated by spaces.
struct AgentCommand: Equatable {
    static let claudeCode = "claude"

    var text = claudeCode

    var argv: [String] { text.split(whereSeparator: \.isWhitespace).map(String.init) }

    /// With the first message of the agent, as its program takes it.
    func argv(with message: String) -> [String] {
        let argv = argv
        guard let program = argv.first, !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return argv
        }
        return argv + AgentProgram.arguments(giving: message, to: (program as NSString).lastPathComponent)
    }

    /// What Core answers for a program it cannot start, in words for the user.
    func explain(_ error: any Error) -> String {
        guard case CoreError.remote("spawn_failed", _) = error, let program = argv.first else {
            return error.localizedDescription
        }
        return SessionTexts.commandNotFound(program)
    }
}

/// New sessions, from the menu bar. They go to the space of the shown session.
struct SessionCommands: Commands {
    let model: AppModel
    let dialogs: Dialogs
    let selector: SpaceSelector

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button(CommonTexts.newTerminal) {
                selector.close()
                dialogs.newTerminal(in: model.currentSpace, model: model)
            }
            .keyboardShortcut("t")
            .disabled(!model.isOnline)
            Button(CommonTexts.newAgentWithMore) { dialogs.sheet = .agent(in: model.currentSpace) }
                .disabled(!model.isOnline)
            Divider()
            Button(MenuBarTexts.newSpace) { dialogs.sheet = .create }
                .disabled(!model.isOnline)
        }
        CommandGroup(replacing: .appInfo) {
            Button(MenuBarTexts.aboutPavonis) { About.show(link: model.link, session: model.endpoint.session) }
            if let updates = model.updates {
                Button(MenuBarTexts.checkForUpdates) { updates.check() }.disabled(!updates.canCheck)
            }
        }
        CommandMenu(MenuBarTexts.session) {
            // Not the one under the tickets: nobody must end a session that they do not see.
            if model.page.showsSession, let item = model.selection.flatMap({ model.items[$0] }) {
                Group { SessionActions(item: item, model: model, dialogs: dialogs) }.disabled(dialogs.sheet != nil)
            } else {
                Button(CommonTexts.noSession) {}.disabled(true)
            }
        }
        CommandMenu(MenuBarTexts.terminals) {
            let terminals = model.shortcutTerminals
            ForEach(Array(terminals.enumerated()), id: \.element) { index, address in
                Button(model.items[address]?.title ?? address) { model.show(session: address) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                    .disabled(dialogs.sheet != nil)
            }
            if terminals.isEmpty { Button(MenuBarTexts.noTerminal) {}.disabled(true) }
        }
    }
}

/// What can be done to one session, from its row, its title and the menu bar.
struct SessionActions: View {
    let item: SessionItem
    let model: AppModel
    let dialogs: Dialogs

    var body: some View {
        if item.isLive {
            if model.isWriting(in: item.address) {
                Button(SessionTexts.backToReading) { model.setAccess(.watching) }
            } else {
                Button(SessionTexts.write) { model.write(in: item.address) }.disabled(!model.canWrite(in: item.address))
            }
            Divider()
        }
        Button(SessionTexts.rename) { dialogs.sheet = .rename(item) }
        Menu(SessionTexts.moveTo) {
            ForEach(model.spaces) { space in
                Button(space.name) { dialogs.run { try await model.move(item.address, to: space) } }
            }
            Divider()
            Button(CommonTexts.outsideSpaces) { dialogs.run { try await model.move(item.address, to: nil) } }
        }
        // A ticket is one of the project of the space.
        if let space = model.space(of: item.address), let entry = model.tickets.entries[space.id] {
            Menu(SessionTexts.ticket) {
                let row = model.ticket(of: item.address)
                Button(SessionTexts.openTicketPage) {
                    if let row { model.show(.ticket(row.issue.iid), in: space) }
                }
                .disabled(row == nil)
                Divider()
                Button(SessionTexts.chooseTicket) { dialogs.sheet = .ticket(item) }.disabled(entry.list == nil)
                Button(SessionTexts.removeTicket) { dialogs.run { try await model.choose(.none, for: item.address) } }
                    .disabled(row == nil)
                Divider()
                Button(SessionTexts.followBranch) {
                    dialogs.run { try await model.choose(.byBranch, for: item.address) }
                }
                .disabled(item.ticketChoice == .byBranch)
            }
        }
        Divider()
        if item.isLive {
            Button(item.isBusy || item.worktree != nil ? SessionTexts.closeWithQuestion : CommonTexts.close) {
                dialogs.close(item, model: model)
            }
        } else {
            Button(CommonTexts.startAgain) { dialogs.run { try await model.startAgain(item.address) } }
            Button(item.worktree != nil ? SessionTexts.deleteWithQuestion : CommonTexts.delete) {
                dialogs.close(item, model: model)
            }
        }
    }
}

struct AgentSheet: View {
    let space: Space?
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("agentCommand") private var lastCommand = AgentCommand.claudeCode
    @State private var command = AgentCommand()
    @State private var problem: String?
    @State private var starting = false

    private var canStart: Bool { !command.argv.isEmpty && !starting && model.isOnline }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x3) {
            Text(CommonTexts.newAgent).sheetTitle()
            Text(place).foregroundStyle(Theme.muted).lineLimit(2).truncationMode(.middle)
            Form {
                TextField(SessionTexts.command, text: $command.text, prompt: Text(AgentCommand.claudeCode))
                    .onSubmit { Task { await start() } }
            }
            if let problem { Text(problem).foregroundStyle(Theme.error).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button(CommonTexts.cancel, role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(SessionTexts.start) { Task { await start() } }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!canStart)
            }
        }
        .sheetSurface(width: 440)
        .onAppear { command.text = lastCommand }
    }

    private var place: String {
        let folder = ((space?.folder ?? NSHomeDirectory()) as NSString).abbreviatingWithTildeInPath
        return space.map { SessionTexts.place(inSpace: $0.name, folder: folder) }
            ?? SessionTexts.placeOutsideSpaces(folder: folder)
    }

    private func start() async {
        guard canStart else { return }
        starting = true
        defer { starting = false }
        do {
            try await model.start(command.argv, in: space)
            lastCommand = command.text
            dismiss()
        } catch {
            problem = command.explain(error)
        }
    }
}

struct RenameSheet: View {
    let item: SessionItem
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var problem: String?

    init(item: SessionItem, model: AppModel) {
        self.item = item
        self.model = model
        _name = State(initialValue: item.title)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x3) {
            Text(SessionTexts.renameTitle).sheetTitle()
            Form {
                TextField(SessionTexts.name, text: $name, prompt: Text(SessionTexts.titleOfProgram))
                    .onSubmit { Task { await save() } }
            }
            if let problem { Text(problem).foregroundStyle(Theme.error).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button(CommonTexts.cancel, role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(SessionTexts.saveName) { Task { await save() } }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!model.isOnline)
            }
        }
        .sheetSurface(width: 400)
    }

    private func save() async {
        do {
            try await model.rename(item.address, to: name)
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}
