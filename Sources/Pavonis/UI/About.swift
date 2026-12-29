import AppKit
import HerdrCore

/// The standard about panel, with the core it talks to and the fonts it uses in its credits.
enum About {
    /// Which core Pavonis talks to. The technical reason of a failure is kept: it is where to look.
    static func coreLine(link: AppModel.Link, session: String) -> String {
        switch link {
        case .online(let version): "Herdr Core \(version)" + (session == Endpoint.ownSession ? "" : " · \(session)")
        case .connecting: "Connexion à Herdr Core…"
        case .starting: "Démarrage de Herdr Core…"
        case .cannotStart(let reason): "Herdr Core ne démarre pas, nouvel essai… \(reason)"
        case .offline(let reason): "Hors ligne, nouvel essai… \(reason)"
        }
    }

    static let fontsLine = "Polices Geist et JetBrains Mono\nsous licence OFL"
    /// The logos of the agents only say which program a session runs.
    static let marksLine =
        "Les noms et logos des agents appartiennent à leurs propriétaires.\nPavonis n’est affilié à aucun d’eux."

    @MainActor static func show(link: AppModel.Link, session: String) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let credits = NSAttributedString(
            string: coreLine(link: link, session: session) + "\n" + fontsLine + "\n\n" + marksLine,
            attributes: [
                .font: Typeface.nsText(Theme.TextSize.secondary), .foregroundColor: NSColor.labelColor,
                .paragraphStyle: style,
            ])
        NSApplication.shared.orderFrontStandardAboutPanel(options: [
            .credits: credits,
            // Else the number of the build, which is the same, follows in brackets.
            .version: "",
        ])
    }
}
