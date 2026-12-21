import AppKit
import Observation
import Synchronization
import Testing

@testable import HerdrCore
@testable import Pavonis

private func record(
    title: String? = nil, name: String? = nil, argv: [String] = ["/bin/zsh"], foreground: String? = nil,
    state: String = "live"
) -> TerminalRecord {
    var record = TerminalRecord(
        address: "t1", argv: argv, cwd: NSHomeDirectory() + "/code", state: state, cols: 80, rows: 24, labels: [:])
    record.title = title
    record.name = name
    record.foreground = foreground.map { Foreground(pid: 1, name: $0, argv: [$0], cwd: "/tmp") }
    return record
}

@MainActor
@Suite struct SessionItemTests {
    @Test func takesTheBestTitleItHas() {
        #expect(SessionItem.title(of: record(title: "Build", name: "n", foreground: "vim")) == "Build")
        #expect(SessionItem.title(of: record(name: "n", foreground: "vim")) == "n")
        #expect(SessionItem.title(of: record(name: "", foreground: "vim")) == "vim")
        #expect(SessionItem.title(of: record()) == "zsh")
        #expect(SessionItem.title(of: record(argv: [])) == "t1")
    }

    @Test func theNameGivenInPavonisComesFirst() {
        var given = record(title: "Build", foreground: "vim")
        given.labels[SessionItem.titleLabel] = "Serveur"
        #expect(SessionItem.title(of: given) == "Serveur")
        given.labels[SessionItem.titleLabel] = ""
        #expect(SessionItem.title(of: given) == "Build")
    }

    @Test func onlyAnIdleShellOrAQuietProgramCanEndWithoutAsking() {
        func busy(_ foreground: String?, pid: Int? = 1, status: String? = nil, state: String = "live") -> Bool {
            var shell = record(foreground: foreground, state: state)
            shell.pid = pid
            shell.status = status.map { ProgramStatus(state: $0) }
            return SessionItem.isBusy(shell)
        }
        #expect(!busy("zsh"))
        #expect(busy("zsh", pid: 2), "a program runs in the shell")
        #expect(busy("top"), "a program that says nothing")
        #expect(busy(nil), "nothing known")
        #expect(busy("claude", status: "working"))
        #expect(!busy("claude", status: "blocked") && !busy("claude", status: "idle"))
        #expect(!busy("top", state: "finished"))
    }

    @Test(arguments: [
        ("✳ Fix the tests", "Fix the tests"), ("⠋ Élan", "Élan"), ("~/code", "~/code"), ("[2/3] build", "[2/3] build"),
        ("✳ ", "zsh"),
    ])
    func dropsTheSpinner(title: String, shown: String) {
        #expect(SessionItem.title(of: record(title: title)) == shown)
    }

    @Test func showsWhereTheProgramIs() {
        let item = SessionItem(record())
        #expect(item.folder == "~/code" && item.isLive)
        item.update(record(foreground: "vim", state: "finished"))
        #expect(item.folder == "/tmp" && !item.isLive)
    }

    @Test func voiceOverReadsTheTitleTheProgramAndTheStatus() {
        var agent = record(title: "Build", foreground: "claude")
        #expect(SessionItem(agent).spoken == "Build, claude")
        agent.status = ProgramStatus(state: "blocked")
        #expect(SessionItem(agent).spoken == "Build, claude, Réponse attendue")
        #expect(SessionItem(record()).spoken == "zsh", "the program gives the title: said once")
    }

    /// Agents animate their title many times a second.
    @Test func aTurningSpinnerRedrawsNothing() {
        let item = SessionItem(record(title: "⠋ Work"))
        let redraws = Mutex(0)
        withObservationTracking {
            _ = (item.title, item.folder, item.program, item.status, item.isLive)
        } onChange: {
            redraws.withLock { $0 += 1 }
        }
        item.update(record(title: "⠙ Work"))
        #expect(redraws.withLock { $0 } == 0)
        item.update(record(title: "⠙ Rest"))
        #expect(redraws.withLock { $0 } == 1)
    }
}

@Suite struct SessionStatusTests {
    private func status(_ state: String?, beside records: [String]? = nil, live: Bool = true) -> SessionStatus? {
        var agent = record(foreground: "claude", state: live ? "live" : "finished")
        agent.status = state.map { ProgramStatus(state: $0) }
        agent.records = records.map { Dictionary(uniqueKeysWithValues: $0.map { ($0, ProgramStatus(state: $0)) }) }
        return SessionStatus(agent)
    }

    @Test(arguments: [
        ("blocked", "Réponse attendue"), ("working", "Actif"), ("done", "Terminé"), ("error", "Erreur"),
        ("idle", "Inactif"),
    ])
    func eachWordOfTheProgramHasItsOwn(state: String, label: String) {
        #expect(status(state)?.label == label)
    }

    @Test func silenceIsNotAStatus() {
        #expect(status(nil) == nil)
        #expect(status("thinking") == nil, "a word we do not know")
    }

    @Test func aProgramThatHasEndedIsNotOneThatHasFinishedItsTurn() {
        for state in ["done", "blocked", "working", nil] {
            #expect(status(state, live: false)?.label == "Session terminée")
        }
        #expect(status(nil, beside: ["blocked"], live: false) == .ended)
    }

    /// Codex asks whether to trust a folder this way.
    @Test func aQuestionAskedBesideTheStatusIsWaiting() {
        #expect(status(nil, beside: ["blocked"]) == .waiting)
        #expect(status(nil, beside: ["working"]) == nil)
        #expect(status("working", beside: ["blocked"]) == .working, "its own status comes first")
    }

    @Test func noTwoStatusesHaveTheSameWords() {
        #expect(Set(SessionStatus.allCases.map(\.label)).count == SessionStatus.allCases.count)
    }
}

@Suite struct TerminalStyleTests {
    private static let room = CGSize(width: 1000, height: 500)

    @Test(
        arguments: [
            (CGSize(width: 1000, height: 500), 13), (CGSize(width: 100, height: 50), 13),
            (CGSize(width: 2000, height: 500), 6.5), (CGSize(width: 1000, height: 1000), 6.5),
            (CGSize(width: 1010, height: 500), 12.5), (CGSize(width: 100_000, height: 500), 3), (CGSize.zero, 13),
        ] as [(CGSize, CGFloat)])
    func findsTheLargestFontThatFits(needed: CGSize, points: CGFloat) {
        #expect(TerminalStyle.fontSize(fitting: needed, in: Self.room) == points)
    }
}

@MainActor
@Suite struct TerminalViewTests {
    @Test(arguments: [Grid(cols: 80, rows: 24), Grid(cols: 300, rows: 50), Grid(cols: 120, rows: 120)])
    func theWholeGridFits(grid: Grid) throws {
        let engine = TerminalEngine(metal: false)
        let room = CGSize(width: 900, height: 600)
        engine.fit(grid, in: room)
        // Half a point more is kept for rounding.
        #expect(engine.view.frame.width <= room.width + 0.5 && engine.view.frame.height <= room.height + 0.5)
        #expect(!engine.needsRefit(in: room))
        #expect(engine.needsRefit(in: CGSize(width: 300, height: 200)))
    }

    /// The font may be a smaller one at that time, for the grid of another viewer.
    @Test(arguments: [nil, Grid(cols: 300, rows: 90)])
    func findsTheGridThatFillsTheRoom(shown: Grid?) throws {
        let engine = TerminalEngine(metal: false)
        let room = CGSize(width: 901, height: 603)
        if let shown { engine.fit(shown, in: room) }
        let grid = try #require(engine.grid(filling: room))
        for (cols, rows, fits) in [(0, 0, true), (1, 0, false), (0, 1, false)] {
            engine.fit(Grid(cols: grid.cols + cols, rows: grid.rows + rows), in: CGSize(width: 9999, height: 9999))
            #expect(!engine.needsRefit(in: room) == fits, "\(cols) more columns and \(rows) more rows")
        }
    }

    @Test func returnsCreditForEveryByte() {
        let engine = TerminalEngine(metal: false)
        let taken = Mutex(0)
        engine.feed(Data("déjà".utf8)) { bytes in taken.withLock { $0 += bytes } }
        #expect(taken.withLock { $0 } == 6)
    }

    /// What the user does and what the terminal answers leave SwiftTerm by two ways, which do not match the two kinds.
    @Test func tellsWhatTheUserDoesFromAnswers() throws {
        let engine = TerminalEngine(metal: false)
        engine.fit(Grid(cols: 80, rows: 24), in: CGSize(width: 900, height: 600))
        var inputs: [TerminalInput] = []
        engine.onInput = { inputs.append($0) }

        engine.feed(Data("\u{1b}[?6n".utf8)) { _ in }
        #expect(inputs == [.reply(Data("\u{1b}[?1;1;1R".utf8))])

        inputs = []
        engine.view.keyDown(
            with: try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                    characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0)))
        #expect(inputs == [.keys(Data("a".utf8))])

        inputs = []
        engine.feed(Data("\u{1b}[?1000h\u{1b}[?1006h".utf8)) { _ in }
        engine.view.mouseDown(
            with: try #require(
                NSEvent.mouseEvent(
                    with: .leftMouseDown, location: CGPoint(x: 1, y: 1), modifierFlags: [], timestamp: 0,
                    windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        #expect(inputs == [.keys(Data("\u{1b}[<0;1;24M".utf8))])
    }

    /// Core does it, and the program must not get it twice.
    @Test func keepsTheFocusForItself() {
        let engine = TerminalEngine(metal: false)
        let window = HiddenWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = engine.view
        var inputs: [TerminalInput] = []
        engine.onInput = { inputs.append($0) }
        engine.feed(Data("\u{1b}[?1004h".utf8)) { _ in }
        window.makeFirstResponder(engine.view)
        window.isKey = true
        window.isKey = false
        #expect(inputs == [])
    }

    @Test func theContainerKeepsAMarginAndOneView() {
        let container = TerminalContainer()
        var resizes = 0
        container.onResize = { resizes += 1 }
        container.setFrameSize(CGSize(width: 220, height: 120))
        container.setFrameSize(CGSize(width: 220, height: 120))
        #expect(resizes == 1)
        #expect(container.contentSize == CGSize(width: 200, height: 100))

        let (one, two) = (NSView(), NSView())
        container.show(one)
        container.show(two)
        #expect(container.subviews == [two] && two.frame.origin == CGPoint(x: 10, y: 10))
        container.show(nil)
        #expect(container.subviews.isEmpty)
    }
}

/// A window that can be the key one without being shown, which would take the focus from the user.
private final class HiddenWindow: NSWindow {
    var isKey = false {
        didSet {
            let name = isKey ? NSWindow.didBecomeKeyNotification : NSWindow.didResignKeyNotification
            NotificationCenter.default.post(name: name, object: self)
        }
    }
    override var isKeyWindow: Bool { isKey }
}

@MainActor
@Suite struct FocusTests {
    private final class Field: NSView { override var acceptsFirstResponder: Bool { true } }

    @Test func followsTheViewAndItsWindow() {
        let window = HiddenWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let (container, view, other) = (TerminalContainer(), Field(), Field())
        var changes: [Bool] = []
        container.onFocus = { changes.append($0) }
        window.contentView = NSView()
        window.contentView?.addSubview(container)
        window.contentView?.addSubview(other)
        container.show(view)

        window.makeFirstResponder(view)
        #expect(changes == [], "another window has the keyboard")
        window.isKey = true
        #expect(changes == [true])
        window.makeFirstResponder(other)
        #expect(changes == [true, false])
        window.makeFirstResponder(view)
        window.isKey = false
        #expect(changes == [true, false, true, false])
        window.isKey = true
        container.show(nil)
        #expect(changes == [true, false, true, false, true, false])
    }
}

@Suite struct LaunchOptionsTests {
    @Test func aNormalLaunchHasNone() {
        let options = LaunchOptions(["Pavonis"])
        #expect(options.select == nil && !options.isCheck)
    }

    @Test func readsTheChecks() {
        let options = LaunchOptions(["Pavonis", "--select", "t7", "--image", "out.png"])
        #expect(options.select == "t7" && options.image == "out.png" && options.isCheck)
        #expect(LaunchOptions(["Pavonis", "--switch-with", "t8"]).isCheck)
    }

    @Test func ignoresWhatItDoesNotKnow() {
        let options = LaunchOptions(["Pavonis", "--invented", "--select"])
        #expect(options.select == nil)
    }
}
