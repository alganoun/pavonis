import AppKit
import HerdrCore
import SwiftTerm

@MainActor
final class SwiftTermEngine: TerminalEngine {
    private let terminal: WatchedTerminalView
    var view: NSView { terminal }
    private var grid: Grid?
    private var appliedGrid: Grid?
    private var proposal = TerminalStyle.fontSize
    /// What the whole grid takes with the normal font.
    private var normalSize = CGSize.zero
    private let delegate = SilentDelegate()

    init(metal: Bool) {
        terminal = WatchedTerminalView(
            frame: CGRect(x: 0, y: 0, width: 800, height: 480),
            font: .monospacedSystemFont(ofSize: TerminalStyle.fontSize, weight: .regular)
        )
        terminal.nativeBackgroundColor = TerminalStyle.background
        terminal.nativeForegroundColor = TerminalStyle.foreground
        terminal.terminalDelegate = delegate
        terminal.wantsMetal = metal
    }

    func fit(_ grid: Grid, in size: CGSize) {
        self.grid = grid
        normalSize = frameSize(at: TerminalStyle.fontSize)
        proposal = TerminalStyle.fontSize(fitting: normalSize, in: size)
        var points = proposal
        var frame = frameSize(at: points)
        // Cells are snapped to pixels, so the size found by proportion can be a step too big.
        while points > TerminalStyle.minFontSize, frame.width > size.width || frame.height > size.height {
            points -= 0.5
            frame = frameSize(at: points)
        }
        // Half a point more, so that rounding never loses the last column or row.
        terminal.setFrameSize(CGSize(width: frame.width + 0.5, height: frame.height + 0.5))
    }

    func needsRefit(in size: CGSize) -> Bool {
        grid != nil && TerminalStyle.fontSize(fitting: normalSize, in: size) != proposal
    }

    /// Sets the font and returns the frame that shows the whole grid with it.
    private func frameSize(at points: CGFloat) -> CGSize {
        let changesFont = terminal.font.pointSize != points
        if changesFont { terminal.font = .monospacedSystemFont(ofSize: points, weight: .regular) }
        // Changing the font keeps the frame and so changes the grid: put Core's back.
        if let grid, changesFont || grid != appliedGrid {
            terminal.resize(cols: grid.cols, rows: grid.rows)
            appliedGrid = grid
        }
        return terminal.getOptimalFrameSize().size
    }

    func feed(_ data: Data, done: @escaping @Sendable (Int) -> Void) {
        terminal.feed(byteArray: [UInt8](data)[...])
        done(data.count)
    }

    func settle() {}
}

private final class WatchedTerminalView: TerminalView {
    var wantsMetal = false

    /// Metal can only be turned on once the view is in a window.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if wantsMetal, window != nil, !isUsingMetalRenderer {
            do { try setUseMetal(true) } catch { NSLog("Pavonis: Metal unavailable: \(error)") }
        }
    }
}

/// Drops keys, query answers and size changes: the sessions are only watched.
private final class SilentDelegate: TerminalViewDelegate {
    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {}
    func setTerminalTitle(source: TerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func send(source: TerminalView, data: ArraySlice<UInt8>) {}
    func scrolled(source: TerminalView, position: Double) {}
    func clipboardCopy(source: TerminalView, content: Data) {}
    func clipboardRead(source: TerminalView) -> Data? { nil }
    func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {}
    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
    func bell(source: TerminalView) {}
}
