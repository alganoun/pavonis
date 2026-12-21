import AppKit
import HerdrCore
import SwiftTerm
import Testing

@testable import Pavonis

/// A grid of 200 x 120 in a window of the default size.
@MainActor
@Suite struct TerminalScrollTests {
    private let container = TerminalContainer()
    private let engine = TerminalEngine(metal: false)
    private var seen: CGRect { container.scroll.contentView.bounds }
    private var cell: CGSize { engine.cursor.cell.size }

    init() {
        container.setFrameSize(CGSize(width: 916, height: 664))
        container.show(engine.view)
        fit(Grid(cols: 200, rows: 120))
    }

    private func fit(_ grid: Grid) { engine.fit(grid, in: container.contentSize) }

    private func feed(_ text: String) {
        engine.feed(Data(text.utf8)) { _ in }
        container.scroll.follow(engine.cursor)
    }

    /// Rows and columns count from 1, as in the terminal.
    private func shows(row: Int, col: Int = 1) -> Bool {
        let place = CGRect(
            x: CGFloat(col - 1) * cell.width, y: CGFloat(row - 1) * cell.height, width: cell.width, height: cell.height)
        return seen.insetBy(dx: -1, dy: -1).contains(place)
    }

    /// Points, as a trackpad gives them: up and left are positive.
    private func wheel(up: Int = 0, left: Int = 0, begins: Bool = false, isMomentum: Bool = false) throws {
        let event = try #require(
            CGEvent(
                scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: Int32(up), wheel2: Int32(left),
                wheel3: 0))
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: begins ? 1 : 0)
        event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: isMomentum ? 2 : 0)
        container.scroll.scrollWheel(with: try #require(NSEvent(cgEvent: event)))
    }

    @Test func theCursorStaysInViewWithTheLinesUnderIt() {
        feed("\u{1b}[1;1H")
        #expect(seen.origin == .zero)
        feed("\u{1b}[80;1H")
        #expect(shows(row: 80) && shows(row: 85) && !shows(row: 87))
        feed("\u{1b}[78;1H")
        #expect(shows(row: 85), "nothing moves while the cursor is in view")
        feed("\u{1b}[120;1H")
        #expect(shows(row: 120))
        feed("\u{1b}[2;1H")
        #expect(shows(row: 1))
    }

    @Test func aLongLineIsFollowedAndTheNextOneShowsItsStart() {
        feed("\u{1b}[10;200H")
        #expect(shows(row: 10, col: 200))
        feed("\u{1b}[11;150H")
        #expect(shows(row: 11, col: 150) && !shows(row: 11, col: 200))
        feed("\u{1b}[12;9H")
        #expect(shows(row: 12, col: 1))
    }

    @Test func whoScrollsAwayStaysThereUntilTheyComeBack() throws {
        feed("\u{1b}[100;1H")
        try wheel(up: 300)
        let place = seen.origin
        feed("\r\nmore")
        #expect(seen.origin == place)
        // One more line has come under the cursor.
        try wheel(up: -330)
        feed("\u{1b}[120;1H")
        #expect(shows(row: 120))
    }

    /// The first whole line in view.
    private var firstLine: String {
        let view = engine.view as? TerminalView
        let row = Int((seen.minY / cell.height).rounded(.up))
        return view?.terminalStateSnapshot().visibleRows[row].text.trimmingCharacters(in: .whitespaces) ?? ""
    }

    /// 20 lines go up inside the grid, 200 leave it by its top.
    @Test(arguments: [20, 200]) func theTextThatIsReadStaysWhileTheOutputGoesOn(lines: Int) throws {
        feed((1...300).map { "line \($0)\r\n" }.joined())
        try wheel(up: 300)
        let read = firstLine
        #expect(read.hasPrefix("line "))
        for piece in 0..<10 { feed((1...lines / 10).map { "more \(piece) \($0)\r\n" }.joined()) }
        #expect(firstLine == read)
        try wheel(up: -10_000)
        try wheel(up: -10_000)
        feed("end")
        #expect(shows(row: 120))
    }

    @Test func theEndOfLinesCanBeReadWhileTheOutputGoesOn() throws {
        feed("\u{1b}[100;1H")
        try wheel(left: -2000)
        #expect(shows(row: 100, col: 200))
        feed("\u{1b}[120;1H")
        #expect(shows(row: 120, col: 200))
    }

    @Test func theLinesAboveTheGridComeAfterItsTop() throws {
        let view = try #require(engine.view as? TerminalView)
        feed((1...300).map { "line \($0)\r\n" }.joined())
        try wheel(up: 10_000)
        #expect(seen.minY == 0 && view.scrollPosition == 1)
        try wheel(up: 200)
        #expect(seen.minY == 0 && view.scrollPosition < 1)
        try wheel(up: -10_000)
        #expect(seen.minY == 0 && view.scrollPosition == 1)
        try wheel(up: -10_000)
        #expect(shows(row: 120))
    }

    /// There the wheel becomes arrow keys.
    @Test func theRestOfAFlickIsNoKeyForTheProgram() throws {
        var inputs: [TerminalInput] = []
        engine.onInput = { inputs.append($0) }
        feed("\u{1b}[?1049h\u{1b}[?1007h\u{1b}[100;1H")
        try wheel(up: 100, begins: true)
        try wheel(up: 10_000, isMomentum: true)
        try wheel(up: 100, isMomentum: true)
        #expect(seen.minY == 0 && inputs.isEmpty)
        try wheel(up: 100, begins: true)
        #expect(!inputs.isEmpty, "a new gesture from the edge is for the program")
    }

    @Test func aSelectionGoesOnPastTheEdge() throws {
        let window = NSWindow(contentRect: container.frame, styleMask: [], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = container
        feed("\u{1b}[120;1H")
        let bottom = seen.minY
        func mouse(_ type: NSEvent.EventType, y: CGFloat) throws -> NSEvent {
            try #require(
                NSEvent.mouseEvent(
                    with: type, location: CGPoint(x: 300, y: y), modifierFlags: [], timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        engine.view.mouseDown(with: try mouse(.leftMouseDown, y: 300))
        engine.view.mouseDragged(with: try mouse(.leftMouseDragged, y: 400))
        #expect(seen.minY == bottom, "still inside")
        engine.view.mouseDragged(with: try mouse(.leftMouseDragged, y: 700))
        #expect(seen.minY < bottom - 40)
        let place = seen.origin
        feed("more")
        #expect(seen.origin == place, "the output does not take the selection away")
        engine.view.mouseUp(with: try mouse(.leftMouseUp, y: 700))
    }

    @Test func aGridThatFitsDoesNotScroll() throws {
        feed("\u{1b}[120;200H")
        fit(Grid(cols: 100, rows: 30))
        feed("\u{1b}[30;100H")
        #expect(!container.scroll.hidesSome && seen.origin == .zero)
    }
}
