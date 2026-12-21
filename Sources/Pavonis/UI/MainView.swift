import HerdrCore
import SwiftUI

struct MainView: View {
    let model: AppModel
    let dialogs: Dialogs

    var body: some View {
        NavigationSplitView {
            Sidebar(model: model, dialogs: dialogs)
                .navigationSplitViewColumnWidth(min: 200, ideal: Theme.sidebarWidth, max: 380)
        } detail: {
            TerminalScreen(model: model, dialogs: dialogs)
                .navigationTitle(model.selection.flatMap { model.items[$0]?.title } ?? "Pavonis")
        }
        .frame(minWidth: 760, minHeight: 440)
        .dialogs(dialogs, model: model)
        .font(.system(size: Theme.TextSize.body))
        .foregroundStyle(Theme.text)
        .tint(Theme.accent)
        .containerBackground(Theme.surface, for: .window)
        // The title bar shows the background of each column.
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
    }
}

private struct Sidebar: View {
    @Bindable var model: AppModel
    let dialogs: Dialogs
    /// The ids of the folded sections, as `SpaceList.Section.id`.
    @State private var folded: Set<String> = []

    /// The selected session and its section: when it changes, a folded section that holds it opens.
    private struct Place: Equatable {
        var address: String
        var section: String
    }

    private var place: Place? {
        guard let address = model.selection,
            let section = model.sections.first(where: { $0.sessions.contains(address) })
        else { return nil }
        return Place(address: address, section: section.id)
    }

    private func isExpanded(_ id: String) -> Binding<Bool> {
        Binding(
            get: { !folded.contains(id) },
            set: { if $0 { folded.remove(id) } else { folded.insert(id) } })
    }

    var body: some View {
        List(selection: $model.selection) {
            ForEach(model.sections) { section in
                Section(isExpanded: isExpanded(section.id)) {
                    ForEach(section.sessions, id: \.self) { address in
                        if let item = model.items[address] {
                            SessionRow(item: item)
                                .contextMenu { SessionActions(item: item, model: model, dialogs: dialogs) }
                                .listRowBackground(RowBackground(isSelected: address == model.selection))
                        }
                    }
                } header: {
                    Group {
                        if let space = section.space {
                            SpaceHeader(space: space, model: model, dialogs: dialogs)
                        } else {
                            Text("Hors espace")
                        }
                    }
                    .font(.system(size: Theme.TextSize.label, weight: .medium))
                    .foregroundStyle(Theme.muted)
                }
            }
        }
        .onChange(of: place) { _, place in
            if let place { folded.remove(place.section) }
        }
        .toolbar {
            Button {
                dialogs.newTerminal(in: model.currentSpace, model: model)
            } label: {
                Label("Nouveau terminal", systemImage: "apple.terminal")
            }
            .help("Nouveau terminal (⌘T)")
            .disabled(!model.isOnline)
            Button {
                dialogs.sheet = .agent(in: model.currentSpace)
            } label: {
                Label("Nouvel agent", systemImage: "sparkles")
            }
            .help("Nouvel agent")
            .disabled(!model.isOnline)
            Button {
                dialogs.sheet = .create
            } label: {
                Label("Nouvel espace", systemImage: "plus")
            }
            .help("Nouvel espace")
            .disabled(!model.isOnline)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.rail)
        .safeAreaInset(edge: .bottom) { LinkStatus(link: model.link, session: model.endpoint.session) }
    }
}

private struct RowBackground: View {
    let isSelected: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: Theme.Radius.row)
            .fill(isSelected ? Theme.selected : .clear)
            .strokeBorder(isSelected ? Theme.edge : .clear)
            .padding(.horizontal, Theme.Space.x2)
            .background(SystemHighlightRemover())
    }
}

/// The list draws its selection in the accent color of the system, above our background, and SwiftUI cannot turn that off.
private struct SystemHighlightRemover: NSViewRepresentable {
    final class Finder: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            var view = superview
            while let current = view, !(current is NSTableView) { view = current.superview }
            (view as? NSTableView)?.selectionHighlightStyle = .none
        }
    }

    func makeNSView(context: Context) -> Finder { Finder() }
    func updateNSView(_ view: Finder, context: Context) {}
}

private struct SessionRow: View {
    let item: SessionItem

    var body: some View {
        HStack(spacing: Theme.Space.x2) {
            StatusIcon(status: status)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.system(size: Theme.TextSize.body, weight: .medium))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Text(item.folder)
                    .font(.system(size: Theme.TextSize.secondary))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .opacity(item.isLive ? 1 : 0.5)
        .accessibilityElement(children: .combine)
        .accessibilityValue(label)
        .help(label)
    }

    private var status: SessionStatus? { item.state.flatMap(SessionStatus.init) }
    private var label: String { item.isLive ? status?.label ?? "Terminal" : "Terminé" }
}

private struct LinkStatus: View {
    let link: AppModel.Link
    let session: String

    var body: some View {
        Text(text)
            .font(.system(size: Theme.TextSize.secondary))
            .foregroundStyle(Theme.muted)
            .lineLimit(3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Space.x3)
    }

    private var text: String {
        switch link {
        case .connecting: "Connexion à Herdr Core…"
        case .online(let version): "Herdr Core \(version)" + (session == Endpoint.ownSession ? "" : " · \(session)")
        case .starting: "Démarrage de Herdr Core…"
        case .cannotStart: "Herdr Core ne démarre pas, nouvel essai…"
        case .offline(let reason): "Hors ligne, nouvel essai… \(reason)"
        }
    }
}

private struct TerminalScreen: View {
    let model: AppModel
    let dialogs: Dialogs
    private var host: TerminalHost { model.host }

    var body: some View {
        VStack(spacing: 0) {
            TerminalSurface(container: host.container).overlay { message }
            HStack {
                mode
                Spacer()
                Group {
                    if let grid = host.grid { Text("\(grid.cols) × \(grid.rows)") }
                    if let time = host.openingTime {
                        Text(
                            "ouvert en \((time / .milliseconds(1)).formatted(.number.precision(.fractionLength(1)))) ms"
                        )
                    }
                }
                .foregroundStyle(host.takesKeys ? Theme.text : Theme.muted)
            }
            .font(.system(size: Theme.TextSize.secondary))
            .monospacedDigit()
            .padding(.horizontal, Theme.Space.x3)
            // Always the same: a bar that grows with its button would resize the terminal, which opens it again.
            .frame(height: 30)
            .background(host.takesKeys ? Theme.accent.opacity(0.3) : .clear)
            .background(Theme.surface)
        }
    }

    @ViewBuilder private var mode: some View {
        switch host.access {
        case .watching:
            Text("Lecture seule").foregroundStyle(Theme.muted)
            if host.phase == .live {
                accessButton("Écrire", .typing, help: "Envoyer les touches à cette session")
            }
        case .typing:
            Label(host.takesKeys ? "Saisie active" : "Ouverture de la saisie…", systemImage: "keyboard")
                .fontWeight(.semibold)
            accessButton("Repasser en lecture", .watching, help: "Ne plus envoyer les touches à cette session")
        }
    }

    private func accessButton(_ title: String, _ access: TerminalHost.Access, help: String) -> some View {
        Button(title) { model.setAccess(access) }
            .controlSize(.small)
            .help(help)
    }

    /// Also for a session that had ended before it was shown, which Core refuses to open.
    @ViewBuilder private var message: some View {
        if model.isOnline, let address = model.selection, model.items[address]?.isLive == false {
            note(
                "Session terminée", "stop.circle",
                actions: [
                    ("Relancer", { dialogs.run { try await model.startAgain(address) } }),
                    ("Supprimer", { dialogs.run { try await model.close(address) } }),
                ])
        } else {
            phaseMessage
        }
    }

    @ViewBuilder private var phaseMessage: some View {
        switch host.phase {
        case .empty:
            switch model.link {
            case .starting: note("Démarrage de Herdr Core…", "hourglass")
            case .cannotStart(let reason): note("Herdr Core ne démarre pas", "exclamationmark.triangle", reason)
            case .online where model.spaces.isEmpty:
                note(
                    "Crée ton premier espace", "square.stack",
                    "Un espace réunit les sessions d’un projet, avec son dossier.",
                    actions: [("Nouvel espace…", { dialogs.sheet = .create })])
            case .online where model.items.isEmpty:
                note(
                    "Aucune session", "terminal",
                    actions: [
                        ("Nouveau terminal", { dialogs.newTerminal(in: model.currentSpace, model: model) }),
                        ("Nouvel agent…", { dialogs.sheet = .agent(in: model.currentSpace) }),
                    ])
            case .connecting, .online, .offline: note("Choisis une session", "terminal")
            }
        case .ended:
            if model.isOnline {
                note("Session terminée", "stop.circle")
            } else {
                note("Connexion perdue, nouvel essai…", "bolt.horizontal.circle")
            }
        case .failed(let reason): note(reason, "exclamationmark.triangle")
        case .opening, .live: EmptyView()
        }
    }

    private func note(
        _ text: String, _ symbol: String, _ details: String? = nil, actions: [(title: String, run: () -> Void)] = []
    ) -> some View {
        ContentUnavailableView {
            Label(text, systemImage: symbol)
        } description: {
            if let details { Text(details).foregroundStyle(Theme.muted) }
        } actions: {
            HStack {
                ForEach(actions.indices, id: \.self) { Button(actions[$0].title, action: actions[$0].run).fixedSize() }
            }
        }
        .frame(maxWidth: 420)
        .fixedSize(horizontal: details == nil, vertical: true)
        .textSelection(.enabled)
        .padding(Theme.Space.x4)
        .background(Theme.raised, in: .rect(cornerRadius: Theme.Radius.card))
        .overlay { RoundedRectangle(cornerRadius: Theme.Radius.card).stroke(Theme.border) }
    }
}

private struct TerminalSurface: NSViewRepresentable {
    let container: TerminalContainer
    func makeNSView(context: Context) -> TerminalContainer { container }
    func updateNSView(_ view: TerminalContainer, context: Context) {}
}
