import AppKit
import HerdrCore
import SwiftUI

enum TerminalStyle {
    /// The smallest text one can read. A grid that does not fit at this size is scrolled.
    static let minFontSize = TerminalFont.sizes[0]
    /// What a program gets in a window that is too small for it.
    static let minGrid = Grid(cols: 20, rows: 5)
    static let background = NSColor(Theme.surface)
    static let foreground = NSColor(Theme.text)

    /// The largest half point size, up to `normal`, at which `needed` (measured at `normal`) fits.
    static func fontSize(_ normal: CGFloat, fitting needed: CGSize, in available: CGSize) -> CGFloat {
        guard needed.width > 0, needed.height > 0 else { return normal }
        let scale = min(1, available.width / needed.width, available.height / needed.height)
        return max(minFontSize, (normal * scale * 2).rounded(.down) / 2)
    }
}
