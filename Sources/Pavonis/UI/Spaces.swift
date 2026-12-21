import HerdrCore
import SwiftUI
import UniformTypeIdentifiers

/// What the fields of the sheet hold, checked before anything is sent.
struct SpaceDraft: Equatable {
    var name = ""
    /// As shown, with `~`.
    var folder = "~"

    enum Problem: LocalizedError, Equatable {
        case noName, notAFolder

        var errorDescription: String? {
            switch self {
            case .noName: "Donne un nom à l’espace."
            case .notAFolder: "Ce dossier n’existe pas."
            }
        }
    }

    init(name: String = "", folder: String = NSHomeDirectory()) {
        self.name = name
        self.folder = (folder as NSString).abbreviatingWithTildeInPath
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
        /// Nil for "Hors espace".
        case agent(in: Space?)
        case rename(SessionItem)

        var id: String {
            switch self {
            case .create: "new"
            case .edit(let space): space.id
            case .agent(let space): "agent " + (space?.id ?? "")
            case .rename(let item): "rename " + item.address
            }
        }
    }

    var sheet: Sheet?
    var deleting: Space?
    /// A session whose program works: ending it needs a yes.
    var closing: SessionItem?
    var failure: String?

    func newTerminal(in space: Space?, model: AppModel) {
        run { try await model.start(in: space) }
    }

    /// Asks first when that would interrupt its program.
    func close(_ item: SessionItem, model: AppModel) {
        if item.isBusy { closing = item } else { run { try await model.close(item.address) } }
    }

    /// Shows what went wrong, if anything.
    func run(_ action: @escaping () async throws -> Void) {
        Task {
            do { try await action() } catch { failure = error.localizedDescription }
        }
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
                case .agent(let space): AgentSheet(space: space, model: model)
                case .rename(let item): RenameSheet(item: item, model: model)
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
                "Fermer « \(dialogs.closing?.title ?? "") » ?",
                isPresented: Binding(get: { dialogs.closing != nil }, set: { if !$0 { dialogs.closing = nil } }),
                presenting: dialogs.closing
            ) { item in
                Button("Fermer", role: .destructive) { dialogs.run { try await model.close(item.address) } }
                Button("Annuler", role: .cancel) {}
            } message: { _ in
                Text("Son programme travaille encore et sera arrêté.")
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
}

/// What every sheet looks like.
extension View {
    func sheetTitle() -> some View { font(.system(size: Theme.TextSize.body, weight: .semibold)) }

    func sheetSurface(width: CGFloat) -> some View {
        padding(Theme.Space.x5)
            .frame(width: width)
            .presentationBackground(Theme.raised)
    }
}

/// The main button of a sheet, in the accent of the theme: the system draws its own in its own color.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.medium)
            .foregroundStyle(Theme.surface)
            .padding(.horizontal, Theme.Space.x2)
            .frame(minHeight: Theme.Space.x5)
            .background(Theme.accent, in: .rect(cornerRadius: Theme.Radius.button))
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.8 : 1)
    }
}

/// The header of a space in the sidebar, with the actions on it.
struct SpaceHeader: View {
    let space: Space
    let model: AppModel
    let dialogs: Dialogs

    private var index: Int? { model.spaces.firstIndex { $0.id == space.id } }
    private var isFirst: Bool { index == 0 }
    private var isLast: Bool { index == model.spaces.count - 1 }

    var body: some View {
        HStack {
            Text(space.name).lineLimit(1)
            Spacer()
            Menu {
                actions
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Actions de l’espace « \(space.name) »")
        }
        .help((space.folder as NSString).abbreviatingWithTildeInPath)
        .contextMenu { actions }
        .disabled(!model.isOnline)
    }

    @ViewBuilder private var actions: some View {
        Button("Nouveau terminal") { dialogs.newTerminal(in: space, model: model) }
        Button("Nouvel agent…") { dialogs.sheet = .agent(in: space) }
        Divider()
        Button("Modifier…") { dialogs.sheet = .edit(space) }
        Button("Monter") {
            if let index { dialogs.move(space, before: model.spaces[index - 1].id, in: model) }
        }
        .disabled(isFirst)
        Button("Descendre") {
            if let index {
                let after = index + 2 < model.spaces.count ? model.spaces[index + 2].id : nil
                dialogs.move(space, before: after, in: model)
            }
        }
        .disabled(isLast)
        Divider()
        Button("Supprimer…", role: .destructive) { dialogs.deleting = space }
    }
}

private struct SpaceSheet: View {
    /// Nil for a new one.
    let editing: Space?
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft: SpaceDraft
    @State private var problem: String?
    @State private var saving = false
    @State private var choosing = false

    init(editing: Space?, model: AppModel) {
        self.editing = editing
        self.model = model
        _draft = State(initialValue: editing.map { SpaceDraft(name: $0.name, folder: $0.folder) } ?? SpaceDraft())
    }

    private var isNew: Bool { editing == nil }
    private var canSave: Bool {
        !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !saving && model.isOnline
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x3) {
            Text(isNew ? "Nouvel espace" : "Modifier l’espace").sheetTitle()
            Form {
                TextField("Nom", text: $draft.name)
                HStack {
                    TextField("Dossier", text: $draft.folder)
                    Button("Choisir…") { choosing = true }
                }
            }
            .onSubmit { Task { await save() } }
            if let problem { Text(problem).foregroundStyle(Theme.error).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Annuler", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(isNew ? "Créer" : "Enregistrer") { Task { await save() } }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!canSave)
            }
        }
        .sheetSurface(width: 440)
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { draft.folder = (url.path as NSString).abbreviatingWithTildeInPath }
        }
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
            }
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}
