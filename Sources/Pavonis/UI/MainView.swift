import HerdrCore
import SwiftUI

struct MainView: View {
    @Bindable var model: AppModel

    var body: some View {
        NavigationSplitView {
            Sidebar(model: model)
                .navigationSplitViewColumnWidth(min: 200, ideal: 250, max: 380)
        } detail: {
            TerminalScreen(host: model.host)
                .navigationTitle(model.selection.flatMap { model.items[$0]?.title } ?? "Pavonis")
                .toolbar {
                    Picker("Moteur du terminal", selection: $model.engine) {
                        ForEach(EngineKind.allCases) { Text($0.label).tag($0) }
                    }
                }
        }
        .frame(minWidth: 760, minHeight: 440)
    }
}

private struct Sidebar: View {
    @Bindable var model: AppModel

    var body: some View {
        List(selection: $model.selection) {
            ForEach(model.sections) { section in
                Section(section.name) {
                    ForEach(section.sessions, id: \.self) { address in
                        if let item = model.items[address] { SessionRow(item: item) }
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) { LinkStatus(link: model.link, session: model.endpoint.session) }
    }
}

private struct SessionRow: View {
    let item: SessionItem

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).lineLimit(1)
                Text(item.folder).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
        }
        .opacity(item.isLive ? 1 : 0.5)
        .accessibilityElement(children: .combine)
        .accessibilityValue(label)
        .help(label)
    }

    private var color: Color {
        switch item.state {
        case "working": .blue
        case "blocked": .orange
        case "done": .green
        case "error": .red
        default: .secondary.opacity(0.4)
        }
    }

    private var label: String {
        guard item.isLive else { return "Terminé" }
        return switch item.state {
        case "working": "Au travail"
        case "blocked": "Attend une réponse"
        case "done": "A fini"
        case "error": "En erreur"
        case "idle": "Au repos"
        default: "Terminal"
        }
    }
}

private struct LinkStatus: View {
    let link: AppModel.Link
    let session: String

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
    }

    private var text: String {
        switch link {
        case .connecting: "Connexion à Herdr Core…"
        case .online(let version): "Herdr Core \(version)" + (session == "default" ? "" : " · \(session)")
        case .offline(let reason): "Hors ligne, nouvel essai… \(reason)"
        }
    }
}

private struct TerminalScreen: View {
    let host: TerminalHost

    var body: some View {
        VStack(spacing: 0) {
            TerminalSurface(container: host.container).overlay { message }
            HStack {
                Text("Lecture seule")
                Spacer()
                if let grid = host.grid { Text("\(grid.cols) × \(grid.rows)") }
                if let time = host.openingTime {
                    Text("ouvert en \((time / .milliseconds(1)).formatted(.number.precision(.fractionLength(1)))) ms")
                }
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
    }

    @ViewBuilder private var message: some View {
        switch host.phase {
        case .empty: note("Choisis une session", "terminal")
        case .ended: note("Session terminée", "stop.circle")
        case .failed(let reason): note(reason, "exclamationmark.triangle")
        case .opening, .live: EmptyView()
        }
    }

    private func note(_ text: String, _ symbol: String) -> some View {
        ContentUnavailableView(text, systemImage: symbol)
            .fixedSize()
            .padding()
            .background(.regularMaterial, in: .rect(cornerRadius: 12))
    }
}

private struct TerminalSurface: NSViewRepresentable {
    let container: TerminalContainer
    func makeNSView(context: Context) -> TerminalContainer { container }
    func updateNSView(_ view: TerminalContainer, context: Context) {}
}
