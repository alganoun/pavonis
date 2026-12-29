import AppKit
import CloudAgents
import GitLab
import HerdrCore
import SwiftTerm
import SwiftUI

@main
enum Main {
    static func main() {
        if let bench = Bench(CommandLine.arguments) { bench.run() } else { PavonisApp.main() }
    }
}

struct PavonisApp: App {
    @State private var model: AppModel
    @State private var dialogs = Dialogs()
    @State private var sidebar: SidebarState
    private let options = LaunchOptions()

    init() {
        Appearance.shared.follow(.standard)
        TerminalView.onFramePresented = { Signposts.frameEnded() }
        let environment = ProcessInfo.processInfo.environment
        let cloudSettings = CloudSettings.file(
            session: Endpoint.current().session, home: Endpoint.home(environment))
        let model = AppModel(
            core: OwnCore(for: .current()), lastFile: LastShown.file(for: .current()),
            tickets: SpaceTickets(files: GitLabFiles(folder: SpaceTickets.folder(for: .current()))),
            marks: ReadingMarks(folder: ReadingMarks.folder(for: .current())),
            guides: ReviewGuides(folder: ReviewGuides.folder(for: .current())),
            notes: ReviewNotes(folder: ReviewNotes.folder(for: .current())),
            cloud: CloudFollowing(
                file: cloudSettings, cursor: environment["PAVONIS_CURSOR_API"].flatMap(URL.init(string:))),
            appearance: .shared, conversations: Conversations(folder: Conversations.folder(for: .current())),
            updates: AppUpdates())
        _model = State(initialValue: model)
        _sidebar = State(initialValue: SidebarState(model: model))
        // Needed when the program runs outside its .app bundle (`swift run`).
        // A check must not take the focus, nor end up as a tilted Stage Manager thumbnail.
        NSApplication.shared.setActivationPolicy(options.isCheck ? .accessory : .regular)
    }

    var body: some Scene {
        Window("Pavonis", id: "main") {
            MainView(model: model, dialogs: dialogs, sidebar: sidebar)
                .preferredColorScheme(.dark)
                // The numbers that a view writes by itself.
                .environment(\.locale, AppLanguage.current.locale)
                .task { await model.run() }
                .task(id: model.cloud.edition) { await model.cloud.follow() }
                // Here only, so that no test starts a real agent.
                .task(id: model.quotaAgents) { await model.followQuotas() }
                .task { if !options.isCheck { model.updates?.start() } }
                .task { await options.apply(to: model, sidebar) }
        }
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1180, height: 760)
        .commands {
            SessionCommands(model: model, dialogs: dialogs, selector: sidebar.selector)
            NavigationCommands(model: model, dialogs: dialogs, sidebar: sidebar)
        }
    }
}
