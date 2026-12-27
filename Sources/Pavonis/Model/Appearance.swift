import Foundation
import Observation

/// The look that the user chose. Each property is one setting, applied and kept as soon as it changes. The width of the
/// sidebar is not here: macOS keeps it with the window, also when the user drags its edge.
@MainActor
@Observable
final class Appearance {
    enum Accent: String, CaseIterable { case pierre, iris, sauge }

    enum TextFont: String, CaseIterable { case geist, system }

    /// The one of the app. `Theme` and `Typeface` read it, so a view that uses them is drawn again when it changes.
    static let shared = Appearance()

    var accent = Accent.pierre { didSet { keep(accent.rawValue, .accent) } }
    var textFont = TextFont.geist { didSet { keep(textFont.rawValue, .textFont) } }
    var terminalFont = TerminalFont() {
        didSet {
            keep(terminalFont.face.rawValue, .terminalFace)
            keep(Double(terminalFont.size), .terminalSize)
        }
    }
    /// Beside the status of each agent of the sidebar.
    var showsProgram = true { didSet { keep(showsProgram, .showsProgram) } }
    var showsIdleSubagents = false { didSet { keep(showsIdleSubagents, .showsIdleSubagents) } }

    private enum Key: String {
        case accent = "appearance.accent"
        case textFont = "appearance.textFont"
        case terminalFace = "appearance.terminalFace"
        case terminalSize = "appearance.terminalSize"
        case showsProgram = "appearance.showsProgram"
        case showsIdleSubagents = "appearance.showsIdleSubagents"
    }

    /// Nil to keep nothing, as in the tests.
    @ObservationIgnored private var settings: UserDefaults?

    /// Takes what was chosen before, and keeps each choice from here on. What cannot be read is as if never chosen.
    func follow(_ settings: UserDefaults) {
        self.settings = nil
        func text(_ key: Key) -> String { settings.string(forKey: key.rawValue) ?? "" }
        accent = Accent(rawValue: text(.accent)) ?? .pierre
        textFont = TextFont(rawValue: text(.textFont)) ?? .geist
        var font = TerminalFont()
        if let face = TerminalFont.Face(rawValue: text(.terminalFace)) { font.face = face }
        let size = CGFloat(settings.double(forKey: Key.terminalSize.rawValue))
        if TerminalFont.sizes.contains(size) { font.size = size }
        terminalFont = font
        showsProgram = settings.object(forKey: Key.showsProgram.rawValue) as? Bool ?? true
        showsIdleSubagents = settings.object(forKey: Key.showsIdleSubagents.rawValue) as? Bool ?? false
        self.settings = settings
    }

    private func keep(_ value: Any, _ key: Key) { settings?.set(value, forKey: key.rawValue) }
}

/// What the terminal is written in. A grid too large for the window gets a smaller size.
struct TerminalFont: Equatable {
    enum Face: String, CaseIterable { case jetBrainsMono, sfMono, menlo }

    /// The first is the smallest text one can read.
    static let sizes: [CGFloat] = [10, 11, 12, 13, 14, 15, 16, 18, 20]

    var face = Face.jetBrainsMono
    var size = Theme.TextSize.terminal
}
