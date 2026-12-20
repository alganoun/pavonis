import AppKit
import HerdrCore
import Testing

@testable import Pavonis
@testable import SwiftTerm

/// Selecting, copying and pasting in SwiftTerm, with a clipboard of its own: the user's is never touched.
@MainActor
@Suite final class ClipboardTests {
    private let engine = TerminalEngine(metal: false)
    private let view: TerminalView
    private let clipboard = NSPasteboard.withUniqueName()
    private var inputs: [TerminalInput] = []

    init() throws {
        view = try #require(engine.view as? TerminalView)
        view.selectionPasteboard = clipboard
        engine.fit(Grid(cols: 80, rows: 24), in: CGSize(width: 900, height: 600))
    }

    isolated deinit { clipboard.releaseGlobally() }

    private func startTyping() { engine.onInput = { [unowned self] in inputs.append($0) } }
    private func feed(_ text: String) { engine.feed(Data(text.utf8)) { _ in } }

    /// Columns count from the left edge of the first one: 2.5 is the middle of the third.
    private func drag(
        from start: (col: Double, row: Int), to end: (col: Double, row: Int), _ modifiers: NSEvent.ModifierFlags = [],
        clicks: Int = 1
    ) throws {
        func event(_ type: NSEvent.EventType, _ place: (col: Double, row: Int)) throws -> NSEvent {
            let size = try #require(view.cellDimension)
            let (x, y) = (place.col * size.width, (CGFloat(place.row) + 0.5) * size.height)
            return try #require(
                NSEvent.mouseEvent(
                    with: type, location: CGPoint(x: x, y: view.frame.height - y), modifierFlags: modifiers,
                    timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1))
        }
        view.mouseDown(with: try event(.leftMouseDown, start))
        view.mouseDragged(with: try event(.leftMouseDragged, end))
        view.mouseUp(with: try event(.leftMouseUp, end))
    }

    /// What decides whether Copy is on in the Edit menu.
    private var canCopy: Bool {
        view.validateUserInterfaceItem(NSMenuItem(title: "", action: #selector(NSText.copy(_:)), keyEquivalent: ""))
    }

    private func copied() -> String? {
        view.copy(self)
        return clipboard.string(forType: .string)
    }

    private func paste(_ text: String) -> [TerminalInput] {
        clipboard.clearContents()
        clipboard.setString(text, forType: .string)
        inputs = []
        view.paste(self)
        return inputs
    }

    @Test(arguments: [false, true]) func copiesWhatTheMouseSelects(isTyping: Bool) throws {
        if isTyping { startTyping() }
        feed("déjà vu {x}\r\nsecond line\r\n")
        #expect(!canCopy)
        try drag(from: (5, 0), to: (6, 1))
        #expect(canCopy && copied() == "vu {x}\nsecond")
        #expect(inputs == [])
    }

    @Test(arguments: [
        (2.2, 5.8, "cdef"), (2.2, 5.2, "cde"), (2.8, 5.8, "def"), (5.8, 2.2, "cdef"), (5.2, 2.8, "de"),
        (2.1, 2.9, "c"),
    ]) func aDragEndsAtTheNearestEdgeOfALetter(from start: Double, to end: Double, text: String) throws {
        feed("abcdefghij")
        try drag(from: (start, 0), to: (end, 0))
        #expect(copied() == text)
    }

    @Test func aWideCharacterIsCopiedWhole() throws {
        feed("a日b")
        try drag(from: (0, 0), to: (2.8, 0))
        #expect(copied() == "a日")
        try drag(from: (3.9, 0), to: (1.2, 0))
        #expect(copied() == "日b")
    }

    /// `full` takes the 80 columns, so the next text goes on in the row below, with or without a line end.
    @Test func aLineThatFillsTheWidthIsCopiedWhole() throws {
        let full = String(repeating: "abcdefghi ", count: 7) + "abcdefghiZ"
        feed("\(full)\r\n\(full)\(full)\r\nend\u{1b}[24;1H\(full)")
        let selections: [(from: (Double, Int), to: (Double, Int), text: String)] = [
            ((0, 0), (79.9, 0), full),
            ((70, 0), (79.9, 0), "abcdefghiZ"),
            ((0, 0), (79.9, 1), "\(full)\n\(full)"),
            ((0, 1), (79.9, 1), full),
            ((0, 1), (79.9, 2), full + full),
            ((79.9, 2), (0, 1), full + full),
            ((0, 2), (3, 3), "\(full)\nend"),
            ((0, 23), (79.9, 23), full),
            ((0, 0), (78, 0), String(full.prefix(78))),
        ]
        for (start, end, text) in selections {
            view.selectNone()
            try drag(from: start, to: end)
            #expect(copied() == text, "from \(start) to \(end)")
        }
        try drag(from: (75, 0), to: (75, 0), clicks: 2)
        #expect(copied() == "abcdefghiZ")
        try drag(from: (75, 1), to: (75, 1), clicks: 3)
        #expect(copied() == full + full)
        view.selectAll(nil)
        #expect(copied()?.hasSuffix(full) == true)
        try drag(from: (70, 0), to: (79.9, 1), .option)
        #expect(copied() == "abcdefghiZ\nabcdefghiZ")
    }

    @Test func aClickSelectsNothingAndADoubleClickItsWord() throws {
        feed("one two")
        try drag(from: (3.8, 0), to: (3.9, 0))
        #expect(!canCopy)
        try drag(from: (2.8, 0), to: (2.8, 0), clicks: 2)
        #expect(copied() == "one")
    }

    @Test func aSelectionFollowsItsTextAndEndsWithIt() throws {
        feed("\u{1b}[24;1Hkeep this")
        try drag(from: (0, 23), to: (9, 23))
        feed("\r\n" + String(repeating: "more\r\n", count: 100))
        #expect(copied() == "keep this")

        feed("\u{1b}[2J\u{1b}[1;1Hstep 1")
        try drag(from: (0, 0), to: (6, 0))
        #expect(copied() == "step 1")
        feed("\u{1b}[1;1Hstep 2")
        #expect(!canCopy, "what was selected is gone")
    }

    @Test func selectsInAProgramThatTakesTheMouse() throws {
        feed("\u{1b}[?1002h\u{1b}[?1006hhello world\r\nsecond line")
        try drag(from: (0, 0), to: (5, 0))
        #expect(copied() == "hello", "a watched program does not get the mouse")

        startTyping()
        view.selectNone()
        try drag(from: (0.8, 0), to: (5, 0))
        #expect(!canCopy)
        #expect(inputs == ["<0;1;1M", "<32;6;1M", "<0;6;1m"].map { .keys(Data("\u{1b}[\($0)".utf8)) })
        inputs = []
        try drag(from: (6, 0), to: (11, 0), .shift)
        #expect(copied() == "world")
        try drag(from: (0.2, 1), to: (5.8, 1), .shift)
        #expect(copied() == "second", "Shift starts a new selection")
        try drag(from: (8, 1), to: (8, 1), .shift)
        #expect(!canCopy, "a click with Shift ends it")
        try drag(from: (0, 0), to: (3, 1), .option)
        #expect(copied() == "hel\nsec")
        #expect(inputs == [])
    }

    @Test(arguments: [(takesMouse: false, isTyping: true), (takesMouse: true, isTyping: false)])
    func shiftExtendsTheSelectionWhenTheMouseSelects(takesMouse: Bool, isTyping: Bool) throws {
        if isTyping { startTyping() }
        feed((takesMouse ? "\u{1b}[?1002h" : "") + "hello world\r\nsecond line")
        try drag(from: (6, 0), to: (11, 0))
        try drag(from: (3.2, 1), to: (5.8, 1), .shift)
        #expect(copied() == "world\nsecond")
        #expect(inputs == [])
    }

    @Test func aPasteIsOneBlockOnlyIfTheProgramAsks() {
        startTyping()
        #expect(paste("one\ntwo\n") == [.keys(Data("one\rtwo\r".utf8))])
        feed("\u{1b}[?2004h")
        #expect(paste("one\ntwo\n") == [.keys(Data("\u{1b}[200~one\ntwo\n\u{1b}[201~".utf8))])
        #expect(paste("a\u{1b}[201~b\u{3}") == [.keys(Data("\u{1b}[200~a [201~b \u{1b}[201~".utf8))])
    }

    /// Both ways to ask: OSC 52, and OSC 5522 of kitty.
    @Test func noProgramReadsOrWritesTheClipboard() {
        startTyping()
        _ = paste("secret")
        inputs = []
        feed("\u{1b}]52;c;?\u{7}")
        #expect(inputs == [])
        feed("\u{1b}]5522;type=read;dGV4dC9wbGFpbg==\u{1b}\\")
        for input in inputs {
            guard case .reply(let data) = input else {
                Issue.record("not an answer: \(input)")
                continue
            }
            #expect(!String(decoding: data, as: UTF8.self).contains(Data("secret".utf8).base64EncodedString()))
        }
        feed("\u{1b}]52;c;\(Data("changed".utf8).base64EncodedString())\u{7}")
        feed("\u{1b}]5522;type=write\u{1b}\\")
        feed("\u{1b}]5522;type=wdata:mime=dGV4dC9wbGFpbg==;\(Data("changed".utf8).base64EncodedString())\u{1b}\\")
        feed("\u{1b}]5522;type=wdata\u{1b}\\")
        #expect(clipboard.string(forType: .string) == "secret")
    }
}
