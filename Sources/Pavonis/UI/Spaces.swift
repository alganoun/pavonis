import GitLab
import HerdrCore
import SwiftUI
import UniformTypeIdentifiers

/// What the fields of the sheet hold, checked before anything is sent.
struct SpaceDraft: Equatable {
    var name = ""
    /// As shown, with `~`.
    var folder = "~"
    /// The name that nobody typed: it follows the folder.
    private var suggestion = ""

    /// Ready to be saved as it is.
    static var first: SpaceDraft {
        var draft = SpaceDraft(name: tr(fr: "Personnel", en: "Personal"))
        draft.suggestion = draft.name
        return draft
    }

    enum Problem: LocalizedError, Equatable {
        case noName, notAFolder

        var errorDescription: String? {
            switch self {
            case .noName: tr(fr: "Donne un nom à l’espace.", en: "Give the space a name.")
            case .notAFolder: tr(fr: "Ce dossier n’existe pas.", en: "This folder does not exist.")
            }
        }
    }

    init(name: String = "", folder: String = NSHomeDirectory()) {
        self.name = name
        self.folder = (folder as NSString).abbreviatingWithTildeInPath
    }

    /// Takes a chosen folder, and its name unless the user has typed one.
    mutating func choose(folder path: String) {
        folder = (path as NSString).abbreviatingWithTildeInPath
        guard name == suggestion else { return }
        suggestion = (path as NSString).lastPathComponent
        name = suggestion
    }

    func checked() throws -> (name: String, folder: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw Problem.noName }
        let path = (folder.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath
        var isFolder: ObjCBool = false
        guard path.hasPrefix("/"), FileManager.default.fileExists(atPath: path, isDirectory: &isFolder),
            isFolder.boolValue
        else { throw Problem.notAFolder }
        return (name, path)
    }
}

/// What the person is doing with the spaces and the sessions. One owner, so that the menus, the sidebar and the
/// detail open the same sheet.
@MainActor
@Observable
final class Dialogs {
    enum Sheet: Identifiable {
        case create
        case edit(Space)
        case project(of: Space)
        /// Nil for "Hors espace".
        case agent(in: Space?)
        case rename(SessionItem)
        case ticket(SessionItem)
        /// An agent on a ticket, in a folder of its own.
        case launch(TicketList.Row, in: Space)
        /// With what its header or its goal chooses for it.
        case newTicket(in: Space, status: TicketStatus = .backlog, goal: String? = nil)
        /// The merge that the model of the space prepares.
        case merge(in: Space)

        var id: String {
            switch self {
            case .create: "new"
            case .edit(let space): space.id
            case .project(let space): "project " + space.id
            case .agent(let space): "agent " + (space?.id ?? "")
            case .rename(let item): "rename " + item.address
            case .ticket(let item): "ticket " + item.address
            case .launch(let row, let space): "launch \(space.id) \(row.issue.iid)"
            case .newTicket(let space, _, _): "new ticket " + space.id
            case .merge(let space): "merge " + space.id
            }
        }
    }

    var sheet: Sheet?
    var deleting: Space?
    /// A session whose program works, or with a folder of its own: ending it needs a yes.
    var closing: Closing?
    var failure: String?

    /// A sheet or an alert is open.
    var isAsking: Bool { sheet != nil || deleting != nil || closing != nil || failure != nil }

    func newTerminal(in space: Space?, model: AppModel) {
        run { try await model.start(in: space) }
    }

    /// Asks first when that would interrupt its program, or when Pavonis made it a folder.
    func close(_ item: SessionItem, model: AppModel) {
        run { [self] in
            let folder = await model.folderToClose(of: item.address)
            if folder != nil || item.isBusy {
                closing = Closing(item: item, folder: folder)
            } else {
                try await model.close(item.address)
            }
        }
    }

    /// Shows what went wrong, if anything.
    func run(_ action: @escaping () async throws -> Void) {
        Task {
            do { try await action() } catch { failure = error.localizedDescription }
        }
    }

    /// Shows or hides the ticket beside the shown terminal. False when there is none.
    func toggleTicketPanel(in model: AppModel) -> Bool {
        guard model.page.showsSession, model.isOnline, let address = model.selection, model.ticket(of: address) != nil
        else { return false }
        let isOpen = model.ticketBeside != nil
        run { try await model.setTicketPanel(!isOpen, for: address) }
        return true
    }

    func move(_ space: Space, before other: String?, in model: AppModel) {
        run(on: model) { $0.move(space.id, before: other) }
    }

    func delete(_ space: Space, in model: AppModel) {
        run(on: model) { $0.remove(space.id) }
    }

    private func run(on model: AppModel, _ edit: @escaping @Sendable (inout SpaceList) -> Void) {
        run { try await model.editSpaces(edit) }
    }
}

extension View {
    func dialogs(_ dialogs: Dialogs, model: AppModel) -> some View {
        modifier(DialogsModifier(dialogs: dialogs, model: model))
    }
}

private struct DialogsModifier: ViewModifier {
    @Bindable var dialogs: Dialogs
    let model: AppModel

    func body(content: Content) -> some View {
        content
            .sheet(item: $dialogs.sheet) { sheet in
                switch sheet {
                case .create: SpaceSheet(editing: nil, model: model)
                case .edit(let space): SpaceSheet(editing: space, model: model)
                case .project(let space): ProjectSheet(space: space, tickets: model.tickets)
                case .agent(let space): AgentSheet(space: space, model: model)
                case .rename(let item): RenameSheet(item: item, model: model)
                case .ticket(let item): TicketSheet(item: item, model: model)
                case .launch(let row, let space): LaunchAgentSheet(row: row, space: space, model: model)
                case .newTicket(let space, let status, let goal):
                    NewTicketSheet(space: space, status: status, goal: goal, tickets: model.tickets)
                case .merge(let space): MergeSheet(space: space, tickets: model.tickets)
                }
            }
            .alert(
                "Supprimer l’espace « \(dialogs.deleting?.name ?? "") » ?",
                isPresented: Binding(get: { dialogs.deleting != nil }, set: { if !$0 { dialogs.deleting = nil } }),
                presenting: dialogs.deleting
            ) { space in
                Button("Supprimer", role: .destructive) { dialogs.delete(space, in: model) }
                Button("Annuler", role: .cancel) {}
            } message: { space in
                let count = model.sections.first { $0.space?.id == space.id }?.sessions.count ?? 0
                if count == 1 {
                    Text("Sa session continue de tourner et sera dans « Hors espace ».")
                } else if count > 1 {
                    Text("Ses \(count) sessions continuent de tourner et seront dans « Hors espace ».")
                }
            }
            .alert(
                "\(dialogs.closing?.verb ?? "") « \(dialogs.closing?.item.title ?? "") » ?",
                isPresented: Binding(get: { dialogs.closing != nil }, set: { if !$0 { dialogs.closing = nil } }),
                presenting: dialogs.closing
            ) { closing in
                closingButtons(closing)
            } message: { closing in
                Text(closing.message)
            }
            .alert(
                "Le changement a échoué",
                isPresented: Binding(get: { dialogs.failure != nil }, set: { if !$0 { dialogs.failure = nil } })
            ) {
                Button("OK") {}
            } message: {
                Text(dialogs.failure ?? "")
            }
    }

    @ViewBuilder private func closingButtons(_ closing: Closing) -> some View {
        let close = { (removingWorktree: Bool) in
            dialogs.run { try await model.close(closing.item.address, removingWorktree: removingWorktree) }
        }
        if case .removable = closing.folder {
            let isLive = closing.item.isLive
            Button(
                isLive ? "Fermer et supprimer le dossier" : "Supprimer la session et son dossier", role: .destructive
            ) {
                close(true)
            }
            Button(isLive ? "Fermer et garder le dossier" : "Supprimer la session, garder le dossier") { close(false) }
        } else {
            Button(closing.verb, role: .destructive) { close(false) }
        }
        Button("Annuler", role: .cancel) {}
    }
}

/// What every sheet looks like.
extension View {
    func sheetTitle() -> some View { font(Typeface.text(Theme.TextSize.body, .semibold)) }

    func sheetSurface(width: CGFloat) -> some View {
        padding(Theme.Space.x5)
            .frame(width: width)
            .presentationBackground(Theme.raised)
    }
}

/// The main button of a sheet, in the accent of the theme: the system draws its own in its own color.
struct PrimaryButtonStyle: ButtonStyle {
    var height = Theme.Space.x5
    var inset = Theme.Space.x2
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Typeface.text(Theme.TextSize.body, .medium))
            .foregroundStyle(Theme.surface)
            .padding(.horizontal, inset)
            .frame(minHeight: height)
            .background(Theme.accent, in: .rect(cornerRadius: Theme.Radius.button))
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.8 : 1)
    }
}

/// What can be done to one space, from its row in the selector or from its button.
struct SpaceActions: View {
    let space: Space
    let model: AppModel
    let dialogs: Dialogs
    /// Called before an action that goes elsewhere than the selector. "Monter" and "Descendre" stay in it.
    var leaving: () -> Void = {}

    private var index: Int? { model.spaces.firstIndex { $0.id == space.id } }

    var body: some View {
        Group {
            Button("Nouveau terminal") {
                leaving()
                dialogs.newTerminal(in: space, model: model)
            }
            Button("Nouvel agent…") {
                leaving()
                dialogs.sheet = .agent(in: space)
            }
            Divider()
            Button("Modifier…") {
                leaving()
                dialogs.sheet = .edit(space)
            }
            Button("Projet GitLab…") {
                leaving()
                dialogs.sheet = .project(of: space)
            }
            Button("Monter") {
                if let index { dialogs.move(space, before: model.spaces[index - 1].id, in: model) }
            }
            .disabled(index == 0)
            Button("Descendre") {
                if let index {
                    let after = index + 2 < model.spaces.count ? model.spaces[index + 2].id : nil
                    dialogs.move(space, before: after, in: model)
                }
            }
            .disabled(index == model.spaces.count - 1)
            Divider()
            Button("Supprimer…", role: .destructive) {
                leaving()
                dialogs.deleting = space
            }
        }
        .disabled(!model.isOnline)
    }
}

private struct SpaceSheet: View {
    /// Nil for a new one.
    let editing: Space?
    let model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x3) {
            Text(editing == nil ? "Nouvel espace" : "Modifier l’espace").sheetTitle()
            SpaceForm(
                editing: editing, model: model,
                draft: editing.map { SpaceDraft(name: $0.name, folder: $0.folder) } ?? SpaceDraft(),
                close: { dismiss() })
        }
        .sheetSurface(width: 440)
    }
}

/// The name and the folder of a space, with the button that saves them. In a sheet, and in the first window.
struct SpaceForm: View {
    /// Nil for a new one.
    let editing: Space?
    let model: AppModel
    let takesReturn: Bool
    /// Nil outside a sheet, where there is nothing to cancel.
    let close: (() -> Void)?
    @State private var draft: SpaceDraft
    @State private var problem: String?
    @State private var saving = false
    @State private var choosing = false

    init(
        editing: Space? = nil, model: AppModel, draft: SpaceDraft, takesReturn: Bool = true,
        close: (() -> Void)? = nil
    ) {
        self.editing = editing
        self.model = model
        self.takesReturn = takesReturn
        self.close = close
        _draft = State(initialValue: draft)
    }

    private var canSave: Bool {
        !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !saving && model.isOnline
    }

    var body: some View {
        Group {
            Form {
                TextField(tr(fr: "Nom", en: "Name"), text: $draft.name)
                HStack {
                    TextField(tr(fr: "Dossier", en: "Folder"), text: $draft.folder)
                    Button(tr(fr: "Choisir…", en: "Choose…")) { choosing = true }
                }
            }
            .onSubmit { Task { await save() } }
            .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { result in
                if case .success(let url) = result { draft.choose(folder: url.path) }
            }
            if let problem { Text(problem).foregroundStyle(Theme.error).fixedSize(horizontal: false, vertical: true) }
            if let close {
                HStack {
                    Spacer()
                    Button(tr(fr: "Annuler", en: "Cancel"), role: .cancel) { close() }.keyboardShortcut(.cancelAction)
                    saveButton(editing == nil ? tr(fr: "Créer", en: "Create") : tr(fr: "Enregistrer", en: "Save"))
                        .buttonStyle(PrimaryButtonStyle())
                }
            } else {
                saveButton(tr(fr: "Créer l’espace", en: "Create the space")).buttonStyle(CardButtonStyle(isMain: true))
            }
        }
    }

    private func saveButton(_ title: String) -> some View {
        Button(title) { Task { await save() } }
            .keyboardShortcut(takesReturn ? .defaultAction : nil)
            .disabled(!canSave)
    }

    private func save() async {
        guard canSave else { return }
        saving = true
        defer { saving = false }
        do {
            let (name, folder) = try draft.checked()
            if let space = editing {
                // Only what changed, so that the other window's change of the other field stays.
                let (newName, newFolder) = (name == space.name ? nil : name, folder == space.folder ? nil : folder)
                if newName != nil || newFolder != nil {
                    try await model.editSpaces { list in
                        if let newName { list.rename(space.id, to: newName) }
                        if let newFolder { list.setFolder(of: space.id, to: newFolder) }
                    }
                }
            } else {
                let space = Space(name: name, folder: folder)
                try await model.editSpaces { $0.add(space) }
                // Otherwise the new space would be somewhere else than on screen.
                model.show(section: space.id)
            }
            close?()
        } catch {
            problem = error.localizedDescription
        }
    }
}
