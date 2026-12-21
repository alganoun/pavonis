import AppKit
import HerdrCore
import SwiftUI

@main
enum Main {
    static func main() {
        if let bench = Bench(CommandLine.arguments) { bench.run() } else { PavonisApp.main() }
    }
}

struct PavonisApp: App {
    @State private var model = AppModel(
        core: OwnCore(for: .current()), lastFile: LastShown.file(for: .current()))
    @State private var dialogs = Dialogs()
    private let options = LaunchOptions()

    init() {
        // Needed when the program runs outside its .app bundle (`swift run`).
        // A check must not take the focus, nor end up as a tilted Stage Manager thumbnail.
        NSApplication.shared.setActivationPolicy(options.isCheck ? .accessory : .regular)
    }

    var body: some Scene {
        Window("Pavonis", id: "main") {
            MainView(model: model, dialogs: dialogs)
                .preferredColorScheme(.dark)
                .task { await model.run() }
                .task { await options.apply(to: model) }
        }
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1180, height: 760)
        .commands { SessionCommands(model: model, dialogs: dialogs) }
    }
}
