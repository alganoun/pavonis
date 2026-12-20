import AppKit
import HerdrCore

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
