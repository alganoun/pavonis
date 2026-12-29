import AppKit
import Carbon.HIToolbox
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
    /// The normal font. Another one is on screen at the next `fit`, or at once before the first.
    var font: TerminalFont {
        didSet { if grid == nil { terminal.font = Typeface.terminal(font.face, font.size) } }
    }
    private var grid: Grid?
    private var proposal: CGFloat
    /// What the whole grid takes with the normal font.
    private var normalSize = CGSize.zero
    private let delegate = KeysDelegate()

    init(metal: Bool, font: TerminalFont = TerminalFont()) {
        self.font = font
        proposal = font.size
        terminal = PavonisTerminalView(
            frame: CGRect(x: 0, y: 0, width: 800, height: 480),
            font: Typeface.terminal(font.face, font.size)
        )
        terminal.nativeBackgroundColor = TerminalStyle.background
        terminal.nativeForegroundColor = TerminalStyle.foreground
        terminal.terminalDelegate = delegate
        terminal.wantsMetal = metal
        // As Meta on every key, Option could not type `{`, `[`, `|` and `\` on a French layout, among others.
        terminal.optionAsMetaKey = false
        terminal.optionAsMetaKeyForFunctionalKeys = true
        terminal.allowMouseReporting = false
        terminal.shouldSendCommandKeyToTerminal = { [unowned terminal] in terminal.takesCommandNumber($0) }
    }

    /// Takes the grid Core announced and makes it fit in `size`, with a smaller font if needed, as long as it can be read.
    /// Another grid damages the screen: give one only when Core is about to paint again. Another size does not.
    func fit(_ grid: Grid, in size: CGSize) {
        // A program may have asked to be told of each size on the way. The right one is still reported in the end,
        // because Core's paint asks for it again.
        let onInput = terminal.onInput
        terminal.onInput = nil
        defer { terminal.onInput = onInput }
        self.grid = grid
        normalSize = frameSize(at: font.size)
        proposal = TerminalStyle.fontSize(font.size, fitting: normalSize, in: size)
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

    var cursor: TerminalCursor {
        // Its own `caretFrame` is the one of the last frame drawn. No row is copied.
        guard let now = terminal.terminalContentSnapshot(region: .rows(0..<0)) else { return TerminalCursor() }
        let whole = terminal.getOptimalFrameSize().size
        let cell = CGSize(
            width: whole.width / CGFloat(now.dimensions.cols), height: whole.height / CGFloat(now.dimensions.rows))
        // After a full line, the cursor waits past the last column.
        let col = min(now.cursorColumn, now.dimensions.cols - 1)
        return TerminalCursor(
            cell: CGRect(
                x: CGFloat(col) * cell.width, y: CGFloat(now.cursorRow - now.liveTopRow) * cell.height,
                width: cell.width, height: cell.height),
            linesGone: now.bufferKind == .normal ? now.liveTopRow : nil)
    }

    /// Whether nothing is typed in the field of Claude Code: its two lines, `❯` and the cursor right after it. What it
    /// proposes there is dim. False when there is no such field, or when it is not sure.
    var hasEmptyPrompt: Bool {
        guard let cursor = terminal.terminalContentSnapshot(region: .rows(0..<0)), cursor.cursorColumn == 2,
            let rows = terminal.terminalContentSnapshot(region: .rows(cursor.cursorRow - 1..<cursor.cursorRow + 2))?
                .rows,
            rows.count == 3, rows[1].cells.first?.text == "❯"
        else { return false }
        func isLine(_ row: TerminalContentRowSnapshot) -> Bool { row.text.hasPrefix("───") }
        return isLine(rows[0]) && isLine(rows[2])
            && rows[1].cells.dropFirst().allSatisfy {
                $0.isBlank || $0.text.allSatisfy(\.isWhitespace) || $0.attribute.style.contains(.dim)
            }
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
        grid != nil && TerminalStyle.fontSize(font.size, fitting: normalSize, in: size) != proposal
    }

    /// The rows where a line starts, up to the last line with text: a program draws under the cursor too, and the empty
    /// rows under it come and go with the size.
    private func lineStarts(in region: TerminalContentRegion) -> [Int] {
        guard let rows = terminal.terminalContentSnapshot(region: region)?.rows,
            let last = rows.lastIndex(where: { !$0.text.isEmpty })
        else { return [] }
        return rows[...last].filter { !$0.isWrapped }.map(\.absoluteRow)
    }

    /// How many lines start under the first row in view. Nil when the user reads no earlier output.
    private var linesUnderTop: Int? {
        guard terminal.canScroll, terminal.scrollPosition < 1,
            let top = terminal.terminalContentSnapshot(region: .viewport)?.capturedRange.lowerBound
        else { return nil }
        return lineStarts(in: .rows(top + 1..<Int.max)).count
    }

    /// Puts that line at the top again. The terminal keeps the number of its row, which another width gives to another
    /// line.
    private func scroll(toLinesUnderTop lines: Int) {
        guard let oldest = terminal.terminalContentSnapshot(region: .all)?.capturedRange.lowerBound else { return }
        let starts = lineStarts(in: .all)
        let row = starts.count > lines ? starts[starts.count - 1 - lines] : oldest
        terminal.scrollTo(row: row - oldest)
    }

    /// Sets the font and returns the frame that shows the whole grid with it.
    private func frameSize(at points: CGFloat) -> CGSize {
        let new = Typeface.terminal(font.face, points)
        if terminal.font != new {
            // With a frame, another font gives another grid, which would wrap the lines again.
            terminal.setFrameSize(.zero)
            terminal.font = new
        }
        // Changing the font keeps the frame and so changes the grid: put Core's back.
        let now = terminal.terminalDimensions
        if let grid, now.cols != grid.cols || now.rows != grid.rows {
            let lines = linesUnderTop
            terminal.resize(cols: grid.cols, rows: grid.rows)
            if let lines { scroll(toLinesUnderTop: lines) }
        }
        return terminal.getOptimalFrameSize().size
    }

    func prepare(_ event: NSEvent) -> NSEvent? { terminal.prepare(event) }
    func takesCommandNumber(_ event: NSEvent) -> Bool { terminal.takesCommandNumber(event) }

    /// Without waiting for the first refresh after the window has computed its layout.
    func drawNow() { terminal.drawMetalFrameNow() }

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

    private var pendingPress: NSEvent?
    private var selectsByLetter = false

    private var programTakesMouse: Bool {
        allowMouseReporting && terminalInputStateSnapshot().map { $0.mouseMode != .off } == true
    }

    override func mouseDown(with event: NSEvent) {
        // There, no drag without Shift can start a new selection, so Shift does not extend the one before.
        if event.modifierFlags.contains(.shift), programTakesMouse { selectNone() }
        selectsByLetter = event.clickCount == 1 && event.modifierFlags.contains(.shift) && selectionActive
        super.mouseDown(with: selectsByLetter ? towardsNearestEdge(event) : event)
        pendingPress = event.clickCount == 1 && !selectionActive ? event : nil
    }

    override func mouseDragged(with event: NSEvent) {
        // Past the edge of what is in view, to select more than that.
        let pointer = CGRect(origin: convert(event.locationInWindow, from: nil), size: CGSize(width: 1, height: 1))
        if scrollToVisible(pointer) { (enclosingScrollView as? TerminalScroll)?.userScrolled() }
        super.mouseDragged(with: selectsByLetter ? towardsNearestEdge(event) : event)
        if let press = pendingPress, selectionActive { restartSelection(from: press, to: event) }
    }

    private func restartSelection(from press: NSEvent, to event: NSEvent) {
        pendingPress = nil
        selectsByLetter = true
        super.mouseDown(with: towardsNearestEdge(press))
        super.mouseDragged(with: towardsNearestEdge(event))
    }

    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: selectsByLetter ? towardsNearestEdge(event) : event)
        pendingPress = nil
        selectsByLetter = false
    }

    /// SwiftTerm selects from the left edge of the pressed cell to the left edge of the released one, leaving out
    /// the last letter.
    private func towardsNearestEdge(_ event: NSEvent) -> NSEvent {
        var place = event.locationInWindow
        place.x += getOptimalFrameSize().width / CGFloat(terminalDimensions.cols) / 2
        return NSEvent.mouseEvent(
            with: event.type, location: place, modifierFlags: event.modifierFlags, timestamp: event.timestamp,
            windowNumber: event.windowNumber, context: nil, eventNumber: event.eventNumber,
            clickCount: event.clickCount, pressure: event.pressure) ?? event
    }

    /// SwiftTerm keeps it to itself. If a new version renames it, the copy is one letter short again and a test fails.
    private lazy var selected =
        Mirror(reflecting: self).superclassMirror?.descendant("selection") as? SelectionService

    /// SwiftTerm highlights the last column when a selection ends there, but copies it only with whole rows.
    override func copy(_ sender: Any) {
        guard let selected, !selected.isBlock, selected.highlightsLastColumn(of: terminalDimensions.cols) else {
            return super.copy(sender)
        }
        let mode = selected.selectionMode
        selected.selectionMode = .row
        super.copy(sender)
        selected.selectionMode = mode
    }

    /// ⌘1 to ⌘9 choose a terminal, unless the user types in a program that asked for every key.
    func takesCommandNumber(_ event: NSEvent) -> Bool {
        onInput != nil && event.commandNumber != nil
            && terminalInputStateSnapshot()?.keyboardEnhancementFlags.contains(.reportAllKeys) == true
    }

    /// SwiftTerm's `keyDown` is not open, so keys are rewritten before it.
    func prepare(_ event: NSEvent) -> NSEvent? {
        let modifiers = event.modifierFlags.intersection([.shift, .option, .control, .command])
        if hasMarkedText() { return event }
        if modifiers.contains(.control) { return withLatinLetter(event) }
        return modifiers.isEmpty ? withoutNumberPad(event) : event
    }

    /// SwiftTerm sends keypad codes once a program asks for them, but a Mac has no Num Lock: the pad always types.
    private func withoutNumberPad(_ event: NSEvent) -> NSEvent? {
        switch Int(event.keyCode) {
        case kVK_ANSI_KeypadEnter:
            return event.replacing(characters: "\r", ignoringModifiers: "\r", keyCode: kVK_Return)
        case kVK_ANSI_KeypadClear:
            return event
        case kVK_ANSI_KeypadDecimal...kVK_ANSI_Keypad9:
            interpretKeyEvents([event])
            return nil
        default:
            return event
        }
    }

    /// With Control, SwiftTerm goes by the character of the key, which is no Latin letter on some layouts.
    private func withLatinLetter(_ event: NSEvent) -> NSEvent {
        let typed = (event.charactersIgnoringModifiers ?? "").unicodeScalars
        let isSign =
            typed.count == 1 && typed.allSatisfy { $0.isASCII && $0.value > 0x20 && !$0.properties.isAlphabetic }
        guard typed.count != 1 || isSign else { return event }
        let control = event.characters?.unicodeScalars.first?.value ?? 0
        let given = (1...26).contains(control) ? UnicodeScalar(control + 0x60).map(String.init) : nil
        guard let letter = given ?? (isSign ? nil : Self.usLetters[Int(event.keyCode)]), let byte = letter.utf8.first
        else { return event }
        return event.replacing(
            characters: String(UnicodeScalar(byte & 0x1f)), ignoringModifiers: letter, keyCode: Int(event.keyCode))
    }

    private static let usLetters = [
        kVK_ANSI_A: "a", kVK_ANSI_B: "b", kVK_ANSI_C: "c", kVK_ANSI_D: "d", kVK_ANSI_E: "e", kVK_ANSI_F: "f",
        kVK_ANSI_G: "g", kVK_ANSI_H: "h", kVK_ANSI_I: "i", kVK_ANSI_J: "j", kVK_ANSI_K: "k", kVK_ANSI_L: "l",
        kVK_ANSI_M: "m", kVK_ANSI_N: "n", kVK_ANSI_O: "o", kVK_ANSI_P: "p", kVK_ANSI_Q: "q", kVK_ANSI_R: "r",
        kVK_ANSI_S: "s", kVK_ANSI_T: "t", kVK_ANSI_U: "u", kVK_ANSI_V: "v", kVK_ANSI_W: "w", kVK_ANSI_X: "x",
        kVK_ANSI_Y: "y", kVK_ANSI_Z: "z",
    ]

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

extension SelectionService {
    /// Whether it ends in the last column. Dragged to the left on one row, it starts there and leaves it out.
    fileprivate func highlightsLastColumn(of cols: Int) -> Bool {
        let last = start.row > end.row ? start : end
        return last.col == cols - 1 && start != end
    }
}

extension NSEvent {
    private static let numberKeys = [
        kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9,
    ]

    /// 1 to 9 for ⌘1 to ⌘9, by the place of the key: on an AZERTY keyboard it types `&` without Shift.
    var commandNumber: Int? {
        guard modifierFlags.intersection([.shift, .option, .control, .command]) == .command else { return nil }
        return Self.numberKeys.firstIndex(of: Int(keyCode)).map { $0 + 1 }
    }

    fileprivate func replacing(characters: String, ignoringModifiers: String, keyCode: Int) -> NSEvent {
        NSEvent.keyEvent(
            with: type, location: locationInWindow, modifierFlags: modifierFlags.subtracting(.numericPad),
            timestamp: timestamp, windowNumber: windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: ignoringModifiers, isARepeat: isARepeat, keyCode: UInt16(keyCode)) ?? self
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
