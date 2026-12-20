import AppKit
import GhosttyTerminal
import HerdrCore
import Synchronization

@MainActor
final class GhosttyEngine: TerminalEngine, TerminalSurfaceGridResizeDelegate {
    private let terminal = AppTerminalView(frame: CGRect(x: 0, y: 0, width: 800, height: 480))
    private let controller: TerminalController
    private let session: InMemoryTerminalSession
    private let parserGrid: ParserGrid
    private let credit = DeferredCredit()
    private let outlet: InputOutlet
    private var points = TerminalStyle.fontSize
    private var target: (grid: Grid, size: CGSize)?
    /// Output that came before Ghostty had the right grid: parsed earlier, it would scroll away.
    private var held: [(data: Data, done: @Sendable (Int) -> Void)] = []
    private var isReady = false
    private var isFitting = false
    private var hasFont = false
    private var proposal = TerminalStyle.fontSize
    /// A cell with the current font, in pixels.
    private var cell: CGSize?
    /// A cell with the normal font, in pixels. The same for every view, so learned once.
    private static var normalCell: CGSize?
    var view: NSView { terminal }
    var onInput: ((TerminalInput) -> Void)? {
        get { outlet.onInput }
        set { outlet.onInput = newValue }
    }

    init() {
        let parserGrid = ParserGrid()
        self.parserGrid = parserGrid
        let outlet = InputOutlet()
        self.outlet = outlet
        controller = TerminalController(
            configuration: Self.configuration(points: TerminalStyle.fontSize), theme: Self.theme)
        session = InMemoryTerminalSession(
            // Ghostty puts keys and answers in one queue, then sends both from the same thread: nothing but the
            // bytes tells them apart, so all count as keys while the user is here. They must not once the user is
            // elsewhere: the mere size report of a program would take the size back.
            write: { data in
                guard !TerminalInput.isFocusReport(data) else { return }
                DispatchQueue.main.async { outlet.onInput?(outlet.hasKeyboard ? .keys(data) : .reply(data)) }
            },
            resize: { parserGrid.update(Grid(cols: Int($0.columns), rows: Int($0.rows))) }
        )
        outlet.view = terminal
        terminal.acceptsFileDrops = false
        terminal.delegate = self
        terminal.controller = controller
        terminal.configuration = TerminalSurfaceOptions(backend: .inMemory(session))
        let credit = credit
        session.setOutputBacklogHandler(highWater: 128 * 1024, lowWater: 32 * 1024) { credit.setBacklogged($0) }
        parserGrid.onChange = { [weak self] in self?.applyFit() }
    }

    private static func configuration(points: CGFloat) -> TerminalConfiguration {
        TerminalConfiguration(startingFrom: .default) { _ in }
            .fontFamily("SF Mono")
            .fontSize(Float(points))
            .background("121317")
            .foreground("E4E5EA")
            .windowPaddingX(0)
            .windowPaddingY(0)
            .custom("window-padding-balance", "false")
            // No ligatures: code must show the characters it holds.
            .custom("font-feature", "-calt")
            // By default Option is Meta on the US layouts.
            .custom("macos-option-as-alt", "false")
            // Ghostty's own shortcuts come before the menus: they take ⌘Q, ⌘W or Ctrl+Tab and do nothing with them.
            .custom("keybind", "clear")
            .custom("keybind", "alt+left=esc:b")
            .custom("keybind", "alt+right=esc:f")
            // By default a program may write the clipboard without asking.
            .custom("clipboard-read", "deny")
            .custom("clipboard-write", "deny")
            // Ghostty would ask before some pastes, and refuse them as Pavonis has no such question.
            .custom("clipboard-paste-protection", "false")
    }

    private static var theme: TerminalTheme {
        let colors = TerminalConfiguration().background("121317").foreground("E4E5EA")
        return TerminalTheme(light: colors, dark: colors)
    }

    func fit(_ grid: Grid, in size: CGSize) {
        target = (grid, size)
        isReady = false
        hasFont = false
        applyFit()
    }

    func grid(filling size: CGSize) -> Grid? {
        Self.normalCell.map {
            Grid(cols: Int(size.width * scale / $0.width), rows: Int(size.height * scale / $0.height))
        }
    }

    func needsRefit(in size: CGSize) -> Bool {
        guard isReady, let target, let cell = Self.normalCell else { return false }
        return TerminalStyle.fontSize(fitting: needed(for: target.grid, cell: cell), in: size) != proposal
    }

    private var scale: CGFloat { terminal.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2 }

    private func needed(for grid: Grid, cell: CGSize) -> CGSize {
        CGSize(width: cell.width * CGFloat(grid.cols) / scale, height: cell.height * CGFloat(grid.rows) / scale)
    }

    /// Called at once when the view's size or font changes what Ghostty measures.
    func terminalDidResize(_ size: TerminalGridMetrics) {
        guard size.cellWidthPixels > 0, size.cellHeightPixels > 0 else { return }
        cell = CGSize(width: Int(size.cellWidthPixels), height: Int(size.cellHeightPixels))
        if !isFitting { applyFit() }
    }

    /// Ghostty finds its grid from the view's size, so the view gets exactly the size of Core's grid.
    /// Runs again until the parser, on its own thread, has that grid too.
    private func applyFit() {
        guard !isReady, let target, let cell else { return }
        if !hasFont {
            if Self.normalCell == nil { Self.normalCell = cell }
            chooseFont(for: target.grid, in: target.size)
            hasFont = true
        }
        guard parserGrid.current == target.grid else { return }
        isReady = true
        let output = held
        held = []
        for (data, done) in output { parse(data, done: done) }
    }

    private func chooseFont(for grid: Grid, in size: CGSize) {
        guard let normalCell = Self.normalCell else { return }
        isFitting = true
        defer { isFitting = false }
        proposal = TerminalStyle.fontSize(fitting: needed(for: grid, cell: normalCell), in: size)
        use(proposal)
        // Cells are snapped to pixels, so the size found by proportion can be a step too big.
        while let cell, points > TerminalStyle.minFontSize {
            let needed = needed(for: grid, cell: cell)
            if needed.width <= size.width, needed.height <= size.height { break }
            use(points - 0.5)
        }
        guard let cell else { return }
        // Half a point more, so that rounding never loses the last column or row.
        let frame = needed(for: grid, cell: cell)
        terminal.setFrameSize(CGSize(width: frame.width + 0.5, height: frame.height + 0.5))
    }

    private func use(_ points: CGFloat) {
        guard points != self.points else { return }
        self.points = points
        controller.setTerminalConfiguration(TerminalConfiguration().fontSize(Float(points)))
        // Ghostty measures its cell again when the view changes size.
        terminal.setFrameSize(CGSize(width: terminal.frame.width + 1, height: terminal.frame.height))
    }

    func feed(_ data: Data, done: @escaping @Sendable (Int) -> Void) {
        if isReady { parse(data, done: done) } else { held.append((data, done)) }
    }

    private func parse(_ data: Data, done: @escaping @Sendable (Int) -> Void) {
        session.receive(data)
        credit.add(data.count, done: done)
    }

    func settle() { _ = session.waitForPendingOutput() }
}

/// Lets the session's callback, made before the engine, find where input goes.
@MainActor
private final class InputOutlet {
    var onInput: ((TerminalInput) -> Void)?
    weak var view: NSView?
    var hasKeyboard: Bool { view?.window?.isKeyWindow == true && view?.window?.firstResponder === view }
}

/// The grid Ghostty's parser works with. It follows the view a little later, on another thread.
private final class ParserGrid: Sendable {
    private let value = Mutex<Grid?>(nil)
    private let handler = Mutex<(@MainActor @Sendable () -> Void)?>(nil)

    var current: Grid? { value.withLock { $0 } }

    var onChange: (@MainActor @Sendable () -> Void)? {
        get { handler.withLock { $0 } }
        set { handler.withLock { $0 = newValue } }
    }

    func update(_ grid: Grid) {
        let changed = value.withLock { old -> Bool in
            defer { old = grid }
            return old != grid
        }
        if changed, let onChange { DispatchQueue.main.async { onChange() } }
    }
}

/// Ghostty parses on its own queue. While that queue is behind, Core gets no new credit.
private final class DeferredCredit: Sendable {
    private struct State {
        var backlogged = false
        var owed = 0
        var done: (@Sendable (Int) -> Void)?

        mutating func takeIfReady() -> Int {
            guard !backlogged else { return 0 }
            defer { owed = 0 }
            return owed
        }
    }
    private let state = Mutex(State())

    func add(_ bytes: Int, done: @escaping @Sendable (Int) -> Void) {
        let due = state.withLock { state -> Int in
            state.done = done
            state.owed += bytes
            return state.takeIfReady()
        }
        if due > 0 { done(due) }
    }

    func setBacklogged(_ backlogged: Bool) {
        let (due, done) = state.withLock { state in
            state.backlogged = backlogged
            return (state.takeIfReady(), state.done)
        }
        if due > 0 { done?(due) }
    }
}
