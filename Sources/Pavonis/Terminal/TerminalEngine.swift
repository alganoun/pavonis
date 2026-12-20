import AppKit
import HerdrCore
import SwiftTerm

/// SwiftTerm, with what Pavonis needs around it: Core decides the grid, and the font follows.
@MainActor
final class TerminalEngine {
    private let terminal: PavonisTerminalView
    var view: NSView { terminal }
    /// Called on the main thread, in order; nil drops everything. SwiftTerm may be in the middle of its work:
    /// do not call it back from here.
    var onInput: ((TerminalInput) -> Void)? {
        get { terminal.onInput }
        set { terminal.onInput = newValue }
    }
    private var grid: Grid?
    private var appliedGrid: Grid?
    private var proposal = TerminalStyle.fontSize
    /// What the whole grid takes with the normal font.
    private var normalSize = CGSize.zero
    private let delegate = KeysDelegate()

    init(metal: Bool) {
        terminal = PavonisTerminalView(
            frame: CGRect(x: 0, y: 0, width: 800, height: 480),
            font: .monospacedSystemFont(ofSize: TerminalStyle.fontSize, weight: .regular)
        )
        terminal.nativeBackgroundColor = TerminalStyle.background
        terminal.nativeForegroundColor = TerminalStyle.foreground
        terminal.terminalDelegate = delegate
        terminal.wantsMetal = metal
        // As Meta on every key, Option could not type `{`, `[`, `|` and `\` on a French layout, among others.
        terminal.optionAsMetaKey = false
        terminal.optionAsMetaKeyForFunctionalKeys = true
        terminal.allowMouseReporting = false
    }

    /// Takes the grid Core announced and makes it fit in `size`, with a smaller font if needed.
    /// The screen may be damaged on the way: call it only when Core is about to paint again.
    func fit(_ grid: Grid, in size: CGSize) {
        // Every font tried gives another grid, which a program may have asked to be told. The right one is still
        // reported in the end, because Core's paint asks for it again.
        let onInput = terminal.onInput
        terminal.onInput = nil
        defer { terminal.onInput = onInput }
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

    /// The grid that fills `size` with the normal font.
    func grid(filling size: CGSize) -> Grid? {
        // Until the first fit, the view has the normal font.
        let now = terminal.terminalDimensions
        let shown = grid ?? Grid(cols: now.cols, rows: now.rows)
        let needed = grid == nil ? terminal.getOptimalFrameSize().size : normalSize
        return Grid(
            cols: Int(size.width * CGFloat(shown.cols) / needed.width),
            rows: Int(size.height * CGFloat(shown.rows) / needed.height))
    }

    /// Whether `size` now calls for another font than the one in use.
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

    /// Takes raw program output. `done` runs once the bytes are taken, so that Core may send more.
    func feed(_ data: Data, done: @escaping @Sendable (Int) -> Void) {
        terminal.isAnswering = true
        terminal.feed(byteArray: [UInt8](data)[...])
        terminal.isAnswering = false
        done(data.count)
    }
}

private final class PavonisTerminalView: TerminalView {
    var wantsMetal = false
    /// A program gets nothing from a session that is only watched, so there the mouse always selects.
    var onInput: ((TerminalInput) -> Void)? { didSet { allowMouseReporting = onInput != nil } }
    /// Set while program output is parsed.
    var isAnswering = false

    /// Metal can only be turned on once the view is in a window.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if wantsMetal, window != nil, !isUsingMetalRenderer {
            do { try setUseMetal(true) } catch { NSLog("Pavonis: Metal unavailable: \(error)") }
        }
    }

    /// A press that selected nothing, until a drag does.
    private var press: NSEvent?
    /// Whether the mouse selects letter by letter, and not by word, by line, or for the program.
    private var isSelecting = false

    override func mouseDown(with event: NSEvent) {
        // Shift extends a selection at once.
        isSelecting = event.clickCount == 1 && event.modifierFlags.contains(.shift) && selectionActive
        super.mouseDown(with: isSelecting ? towardsNearestEdge(event) : event)
        press = event.clickCount == 1 && !selectionActive ? event : nil
    }

    override func mouseDragged(with event: NSEvent) {
        super.mouseDragged(with: isSelecting ? towardsNearestEdge(event) : event)
        guard let press, selectionActive else { return }
        // Started again from the right edge. A mere click has to stay where it is, on a link for instance.
        self.press = nil
        isSelecting = true
        super.mouseDown(with: towardsNearestEdge(press))
        super.mouseDragged(with: towardsNearestEdge(event))
    }

    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: isSelecting ? towardsNearestEdge(event) : event)
        press = nil
        isSelecting = false
    }

    /// SwiftTerm selects from the left edge of the cell pressed to the left edge of the cell where the button is
    /// released, which leaves out the letter there. Half a cell further, both are the edges nearest to the pointer.
    private func towardsNearestEdge(_ event: NSEvent) -> NSEvent {
        var place = event.locationInWindow
        place.x += getOptimalFrameSize().width / CGFloat(terminalDimensions.cols) / 2
        return NSEvent.mouseEvent(
            with: event.type, location: place, modifierFlags: event.modifierFlags, timestamp: event.timestamp,
            windowNumber: event.windowNumber, context: nil, eventNumber: event.eventNumber,
            clickCount: event.clickCount, pressure: event.pressure) ?? event
    }

    /// Answers leave this way, and so do mouse reports and some pastes. Answers come while output is parsed, or
    /// from another thread; what the user does comes from neither.
    override nonisolated func send(source: Terminal, data: ArraySlice<UInt8>) {
        let data = Data(data)
        guard !TerminalInput.isFocusReport(data) else { return }
        if Thread.isMainThread {
            MainActor.assumeIsolated { onInput?(isAnswering ? .reply(data) : .keys(data)) }
        } else {
            DispatchQueue.main.async { self.onInput?(.reply(data)) }
        }
    }
}

/// Takes the keys, which come straight from the view, and drops the rest. Core decides the size.
private final class KeysDelegate: TerminalViewDelegate {
    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {}
    func setTerminalTitle(source: TerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func send(source: TerminalView, data: ArraySlice<UInt8>) {
        (source as? PavonisTerminalView)?.onInput?(.keys(Data(data)))
    }
    func scrolled(source: TerminalView, position: Double) {}
    func clipboardCopy(source: TerminalView, content: Data) {}
    func clipboardRead(source: TerminalView) -> Data? { nil }
    func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {}
    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
    func bell(source: TerminalView) {}
}
