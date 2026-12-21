import AppKit
import HerdrCore
import SwiftUI

enum TerminalStyle {
    static let fontSize = Theme.TextSize.terminal
    /// The smallest text one can read. A grid that does not fit at this size is scrolled.
    static let minFontSize: CGFloat = 10
    /// What a program gets in a window that is too small for it.
    static let minGrid = Grid(cols: 20, rows: 5)
    static let background = NSColor(Theme.surface)
    static let foreground = NSColor(Theme.text)

    /// The largest half point size, up to the normal one, at which `needed` (measured at the normal size) fits.
    static func fontSize(fitting needed: CGSize, in available: CGSize) -> CGFloat {
        guard needed.width > 0, needed.height > 0 else { return fontSize }
        let scale = min(1, available.width / needed.width, available.height / needed.height)
        return max(minFontSize, (fontSize * scale * 2).rounded(.down) / 2)
    }
}
