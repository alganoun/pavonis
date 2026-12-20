import AppKit
import HerdrCore

/// What a terminal emits, told apart by where it comes from: the bytes can be the same.
enum TerminalInput: Equatable {
    /// What the user does: keys, pastes, the mouse.
    case keys(Data)
    /// What the terminal answers to the program by itself.
    case reply(Data)

    /// Core reports the focus to the program, from what we tell it, so the engines drop their own reports. They make
    /// one when the focus changes, and one each time the output asks for them, as every paint of Core does again.
    /// Nothing but the bytes tells the second kind from an answer. They come whole, and no key or answer is the same.
    static func isFocusReport(_ data: Data) -> Bool { data == Data("\u{1b}[I".utf8) || data == Data("\u{1b}[O".utf8) }
}

/// What Pavonis needs from a terminal emulator. Lot 1 has two of them, to choose one on measurements.
@MainActor
protocol TerminalEngine: AnyObject {
    var view: NSView { get }
    /// Called on the main thread, in order; nil drops everything. The engine may be in the middle of its work:
    /// do not call it back from here.
    var onInput: ((TerminalInput) -> Void)? { get set }
    /// Takes the grid Core announced and makes it fit in `size`, with a smaller font if needed.
    /// The screen may be damaged on the way: call it only when Core is about to paint again.
    func fit(_ grid: Grid, in size: CGSize)
    /// The grid that fills `size` with the normal font; nil as long as the engine has not measured it.
    func grid(filling size: CGSize) -> Grid?
    /// Whether `size` now calls for another font than the one in use.
    func needsRefit(in size: CGSize) -> Bool
    /// Takes raw program output. `done` runs once the bytes are taken, so that Core may send more.
    func feed(_ data: Data, done: @escaping @Sendable (Int) -> Void)
    /// Waits until everything fed is parsed.
    func settle()
}

enum EngineKind: String, CaseIterable, Identifiable {
    case swiftTerm, swiftTermMetal, ghostty

    var id: Self { self }

    var label: String {
        switch self {
        case .swiftTerm: "SwiftTerm"
        case .swiftTermMetal: "SwiftTerm (Metal)"
        case .ghostty: "Ghostty"
        }
    }

    @MainActor
    func make() -> any TerminalEngine {
        switch self {
        case .swiftTerm: SwiftTermEngine(metal: false)
        case .swiftTermMetal: SwiftTermEngine(metal: true)
        case .ghostty: GhosttyEngine()
        }
    }
}

enum TerminalStyle {
    static let fontSize: CGFloat = 13
    /// Hard to read, but a very tall grid stays whole: what is cut off is often where the program writes.
    static let minFontSize: CGFloat = 3
    /// What a program gets in a window that is too small for it; the font shrinks instead.
    static let minGrid = Grid(cols: 20, rows: 5)
    static let background = NSColor(srgbRed: 0x12 / 255, green: 0x13 / 255, blue: 0x17 / 255, alpha: 1)
    static let foreground = NSColor(srgbRed: 0xE4 / 255, green: 0xE5 / 255, blue: 0xEA / 255, alpha: 1)

    /// The largest half point size, up to the normal one, at which `needed` (measured at the normal size) fits.
    static func fontSize(fitting needed: CGSize, in available: CGSize) -> CGFloat {
        guard needed.width > 0, needed.height > 0 else { return fontSize }
        let scale = min(1, available.width / needed.width, available.height / needed.height)
        return max(minFontSize, (fontSize * scale * 2).rounded(.down) / 2)
    }
}
