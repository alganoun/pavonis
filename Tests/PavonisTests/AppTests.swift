import AppKit
import Carbon.HIToolbox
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

    @Test func saysSinceWhenItsStatusIsThisOne() {
        var agent = record(foreground: "claude")
        #expect(SessionItem(agent).since == nil, "the core does not say")
        agent.status_ms = 1_500
        #expect(SessionItem(agent).since == Date(timeIntervalSince1970: 1.5))
    }

    @Test func keepsTheQuestionOnlyWhileItWaits() {
        var agent = record(foreground: "claude")
        let item = SessionItem(agent)
        func question(_ state: String?, _ msg: String?, records: [String: ProgramStatus]? = nil) -> String? {
            agent.status = state.map { ProgramStatus(state: $0, msg: msg) }
            agent.records = records
            item.update(agent)
            return item.question
        }
        #expect(question("blocked", "  Garder les frais ?\n") == "Garder les frais ?")
        #expect(question("blocked", " \n") == nil)
        #expect(question("blocked", nil) == nil)
        #expect(question("working", "Lecture des tests") == nil, "not a question")

        let records = [
            "a": ProgramStatus(state: "working", msg: "Lecture"), "b": ProgramStatus(state: "blocked", msg: ""),
            "c": ProgramStatus(state: "blocked", msg: "Faire confiance à ce dossier ?"),
        ]
        #expect(question(nil, nil, records: records) == "Faire confiance à ce dossier ?")
        #expect(question("blocked", nil, records: records) == nil, "with a status, its own words only")
        #expect(question("working", nil, records: records) == nil)

        agent.state = "finished"
        #expect(question("blocked", "Trop tard ?") == nil, "nobody is there to answer")
    }

    @Test func voiceOverReadsTheTitleTheProgramAndTheStatus() {
        var agent = record(title: "Build", foreground: "claude")
        #expect(SessionItem(agent).spoken == "Build, Claude Code")
        agent.status = ProgramStatus(state: "blocked")
        #expect(SessionItem(agent).spoken == "Build, Claude Code, Réponse attendue")
        #expect(SessionItem(record(title: "Build", foreground: "vim")).spoken == "Build, vim", "an unknown program")
        #expect(SessionItem(record()).spoken == "zsh", "the program gives the title: said once")
    }

    /// Agents animate their title many times a second.
    @Test func aTurningSpinnerRedrawsNothing() {
        let item = SessionItem(record(title: "⠋ Work"))
        let redraws = Mutex(0)
        withObservationTracking {
            _ = (item.title, item.folder, item.program, item.agent, item.status, item.isLive)
        } onChange: {
            redraws.withLock { $0 += 1 }
        }
        item.update(record(title: "⠙ Work"))
        #expect(redraws.withLock { $0 } == 0)
        item.update(record(title: "⠙ Rest"))
        #expect(redraws.withLock { $0 } == 1)
    }
}

@MainActor
@Suite struct AgentProgramTests {
    private func program(
        app: String? = nil, foreground: String? = nil, argv: [String] = ["/bin/zsh"]
    ) -> AgentProgram? {
        var agent = record(argv: argv, foreground: foreground)
        agent.status = app.map { ProgramStatus(state: "idle", app: $0) }
        return AgentProgram(agent)
    }

    @Test(arguments: [
        ("claude-code", "claude", AgentProgram.claudeCode), ("codex", "codex", .codex),
        ("opencode", "opencode", .openCode), ("copilot", "copilot", .copilot),
    ])
    func knowsEachProgramByWhatItSaysByItsNameAndByHowItWasStarted(
        app: String, command: String, expected: AgentProgram
    ) {
        #expect(program(app: app, foreground: "node") == expected, "what its status says comes first")
        #expect(program(app: "other", foreground: command) == expected, "the program that runs")
        #expect(program(argv: ["/usr/local/bin/\(command)", "--resume"]) == expected, "how it was started")
        #expect(program(foreground: command) == expected, "an agent run in a shell")
    }

    @Test func theProgramThatRunsComesBeforeTheOneThatWasStarted() {
        #expect(program(foreground: "codex", argv: ["/bin/zsh"]) == .codex)
    }

    @Test func doesNotKnowOtherPrograms() {
        #expect(program(app: "aider", foreground: "python", argv: ["/bin/zsh"]) == nil)
        #expect(program() == nil)
    }

    @Test func showsTheNameOfTheProgramAndKeepsTheRawNameAsTitle() {
        let item = SessionItem(record(foreground: "claude"))
        #expect(item.agent == .claudeCode && item.program == "Claude Code")
        #expect(SessionItem.title(of: record(foreground: "claude")) == "claude")
        let other = SessionItem(record(foreground: "vim"))
        #expect(other.agent == nil && other.program == "vim")
    }

    private func drawing(of program: AgentProgram) throws -> NSBitmapImageRep {
        let rep = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 24, pixelsHigh: 24, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        try #require(program.logo).draw(in: CGRect(x: 0, y: 0, width: 24, height: 24))
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    /// The system stops in the middle of a path that it misreads, which leaves a part of the logo out.
    @Test(arguments: [
        (AgentProgram.claudeCode, 0...23, 0...23), (.codex, 0...23, 0...23), (.openCode, 4...19, 2...21),
        (.copilot, 0...23, 2...21),
    ])
    func everyLogoIsWhole(program: AgentProgram, columns: ClosedRange<Int>, rows: ClosedRange<Int>) throws {
        let drawing = try drawing(of: program)
        let inked = (0..<576).filter { (drawing.colorAt(x: $0 % 24, y: $0 / 24)?.alphaComponent ?? 0) > 0.05 }
        let (x, y) = (inked.map { $0 % 24 }, inked.map { $0 / 24 })
        #expect(x.min() == columns.lowerBound && x.max() == columns.upperBound)
        #expect(y.min() == rows.lowerBound && y.max() == rows.upperBound)
    }

    /// An app made to be shared has no file there, and shows the robot.
    @Test func aLogoWithoutItsFileIsNil() {
        #expect(AgentProgram.logos(in: nil).isEmpty)
        #expect(AgentProgram.logos(in: FileManager.default.temporaryDirectory.appending(path: "no-logos")).isEmpty)
    }

    /// The lower half of its inner square is 40 % opaque, and must not vanish.
    @Test func openCodeKeepsItsFainterHalf() throws {
        let rep = try drawing(of: .openCode)
        // Row 0 is the top. A frame from 4 to 20 holds a square from 8 to 16, whose lower half is the fainter one.
        func alpha(_ x: Int, _ y: Int) throws -> CGFloat { try #require(rep.colorAt(x: x, y: y)).alphaComponent }
        #expect(try alpha(5, 12) > 0.9, "the frame")
        #expect(try alpha(12, 8) < 0.1 && alpha(2, 12) < 0.1, "the empty upper half, and outside")
        let lower = try alpha(12, 15)
        #expect(lower > 0.3 && lower < 0.5, "the fainter lower half")
    }
}

@Suite struct WaitingOutOfSightTests {
    private let rows = ["a", "b", "c", "d", "e", "f"]

    private func hidden(visible: Set<String>, waiting: Set<String>) -> WaitingOutOfSight {
        WaitingOutOfSight(sessions: rows, visible: visible, waiting: waiting)
    }

    @Test func listsTheNearestFirst() {
        let found = hidden(visible: ["c", "d"], waiting: ["a", "b", "e", "f"])
        #expect(found.above == ["b", "a"] && found.below == ["e", "f"])
    }

    @Test func tellsAboveAndBelowApart() {
        let above = hidden(visible: ["c", "d"], waiting: ["a"])
        #expect(above.above == ["a"] && above.below.isEmpty)
        let below = hidden(visible: ["c", "d"], waiting: ["f"])
        #expect(below.above.isEmpty && below.below == ["f"])
    }

    @Test func aRowInSightIsNotOutOfSight() {
        let found = hidden(visible: ["b", "c"], waiting: ["b", "c", "e"])
        #expect(found.above.isEmpty && found.below == ["e"])
    }

    @Test func nothingIsOutOfSightBeforeAnyRowIsKnownToBeInSight() {
        let found = hidden(visible: [], waiting: ["a", "f"])
        #expect(found.above.isEmpty && found.below.isEmpty)
    }

    @Test func aHintCountsTheAnswersThatItCovers() {
        let below = WaitingOutOfSight(
            sessions: rows, visible: ["b", "c", "d"], covered: ["b", "d"], waiting: ["d", "f"])
        #expect(below.above.isEmpty && below.below == ["d", "f"])
        let above = WaitingOutOfSight(
            sessions: rows, visible: ["c", "d", "e"], covered: ["c", "e"], waiting: ["a", "c"])
        #expect(above.above == ["c", "a"] && above.below.isEmpty)
        let none = WaitingOutOfSight(sessions: rows, visible: ["b", "c"], covered: ["b", "c"], waiting: ["b", "c"])
        #expect(none.above.isEmpty && none.below.isEmpty, "no hint, so nothing is covered")
    }

    @Test func ignoresRowsOfOtherSections() {
        let found = hidden(visible: ["z"], waiting: ["a"])
        #expect(found.above.isEmpty && found.below.isEmpty)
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
            (CGSize(width: 1200, height: 500), 10.5), (CGSize(width: 1000, height: 600), 10.5),
            (CGSize(width: 1010, height: 500), 12.5), (CGSize(width: 2000, height: 500), 10), (CGSize.zero, 13),
        ] as [(CGSize, CGFloat)])
    func findsTheLargestFontThatFits(needed: CGSize, points: CGFloat) {
        #expect(TerminalStyle.fontSize(13, fitting: needed, in: Self.room) == points)
    }
}

@MainActor
@Suite struct TerminalViewTests {
    @Test(arguments: [Grid(cols: 80, rows: 24), Grid(cols: 130, rows: 30), Grid(cols: 100, rows: 40)])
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

    /// Whether ⌘ and a key is taken by the program, or left to the menu.
    private func goesToProgram(
        _ mode: String, typing: Bool = true, key: Int = kVK_ANSI_1, characters: String = "1",
        modifiers: NSEvent.ModifierFlags = .command
    ) throws -> Bool {
        let engine = TerminalEngine(metal: false)
        engine.fit(Grid(cols: 80, rows: 24), in: CGSize(width: 900, height: 600))
        let window = HiddenWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = engine.view
        var inputs: [TerminalInput] = []
        if typing { engine.onInput = { inputs.append($0) } }
        engine.feed(Data(mode.utf8)) { _ in }
        window.makeFirstResponder(engine.view)
        window.isKey = true
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0,
                context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false,
                keyCode: UInt16(key)))
        let taken = engine.view.performKeyEquivalent(with: event)
        #expect(taken == !inputs.isEmpty, "the key is taken exactly when the program gets it")
        return taken
    }

    @Test(arguments: [("\u{1b}[>8u", true), ("\u{1b}[>5u", false), ("\u{1b}[>1u", false), ("", false)])
    func commandNumberGoesToAProgramThatAskedForEveryKey(mode: String, goes: Bool) throws {
        #expect(try goesToProgram(mode) == goes)
    }

    @Test func commandNumberGoesByThePlaceOfTheKey() throws {
        #expect(try goesToProgram("\u{1b}[>8u", key: kVK_ANSI_1, characters: "&"), "AZERTY")
        #expect(try goesToProgram("\u{1b}[>8u", key: kVK_ANSI_9, characters: "9"))
        #expect(try !goesToProgram("\u{1b}[>8u", key: kVK_ANSI_0, characters: "0"))
    }

    @Test func commandNumberStaysWithTheMenuInOtherCases() throws {
        #expect(try !goesToProgram("\u{1b}[>8u", typing: false), "a session that is only watched")
        #expect(try !goesToProgram("\u{1b}[>8u", modifiers: [.command, .shift]))
        #expect(try !goesToProgram("\u{1b}[>8u", key: kVK_ANSI_A, characters: "a"))
    }

    @Test func theContainerKeepsAMarginAndOneView() {
        let container = TerminalContainer()
        var resizes = 0
        container.onResize = { resizes += 1 }
        container.setFrameSize(CGSize(width: 220, height: 120))
        container.setFrameSize(CGSize(width: 220, height: 120))
        #expect(resizes == 1)
        // The text starts 21 from the edge and 20 under the line, with 10 left under it.
        #expect(container.contentSize == CGSize(width: 220 - 42, height: 120 - 30))

        let (one, two) = (NSView(), NSView())
        container.show(one)
        container.show(two)
        #expect(container.shownView === two && one.superview == nil)
        #expect(two.convert(two.bounds, to: container).origin == CGPoint(x: 21, y: 20))
        container.show(nil)
        #expect(container.shownView == nil && two.superview == nil)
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
        let measure = LaunchOptions(["Pavonis", "--select", "t7", "--measure", "rest", "--seconds", "5"])
        #expect(measure.measure == .rest && measure.seconds == 5 && measure.isCheck)
    }

    @Test func ignoresWhatItDoesNotKnow() {
        let options = LaunchOptions(["Pavonis", "--invented", "--select"])
        #expect(options.select == nil)
    }
}
