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
    // Not `@State`: in the macOS 27 SDK it is a macro whose plugin only comes with Xcode.
    private static let options = LaunchOptions()
    private static let model = AppModel(engine: options.engine ?? .swiftTermMetal)

    init() {
        // Needed when the program runs outside its .app bundle (`swift run`).
        // A check must not take the focus, nor end up as a tilted Stage Manager thumbnail.
        NSApplication.shared.setActivationPolicy(Self.options.isCheck ? .accessory : .regular)
    }

    var body: some Scene {
        Window("Pavonis", id: "main") {
            MainView(model: Self.model)
                .preferredColorScheme(.dark)
                .task { await Self.model.run() }
                .task { await Self.options.apply(to: Self.model) }
        }
        .defaultSize(width: 1180, height: 760)
    }
}
