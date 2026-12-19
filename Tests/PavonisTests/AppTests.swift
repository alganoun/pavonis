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

    @Test(arguments: [
        ("✳ Fix the tests", "Fix the tests"), ("⠋ Élan", "Élan"), ("~/code", "~/code"), ("[2/3] build", "[2/3] build"),
        ("✳ ", "zsh"),
    ])
    func dropsTheSpinner(title: String, shown: String) {
        #expect(SessionItem.title(of: record(title: title)) == shown)
    }

    @Test func showsWhereTheProgramIs() {
        let item = SessionItem(record())
        #expect(item.folder == "~/code" && item.isLive && item.state == nil)
        var changed = record(foreground: "vim", state: "finished")
        changed.status = ProgramStatus(state: "done")
        item.update(changed)
        #expect(item.folder == "/tmp" && !item.isLive && item.state == "done")
    }

    /// Agents animate their title many times a second.
    @Test func aTurningSpinnerRedrawsNothing() {
        let item = SessionItem(record(title: "⠋ Work"))
        let redraws = Mutex(0)
        withObservationTracking {
            _ = (item.title, item.folder, item.state, item.isLive)
        } onChange: {
            redraws.withLock { $0 += 1 }
        }
        item.update(record(title: "⠙ Work"))
        #expect(redraws.withLock { $0 } == 0)
        item.update(record(title: "⠙ Rest"))
        #expect(redraws.withLock { $0 } == 1)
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
        let engine = SwiftTermEngine(metal: false)
        let room = CGSize(width: 900, height: 600)
        engine.fit(grid, in: room)
        // Half a point more is kept for rounding.
        #expect(engine.view.frame.width <= room.width + 0.5 && engine.view.frame.height <= room.height + 0.5)
        #expect(!engine.needsRefit(in: room))
        #expect(engine.needsRefit(in: CGSize(width: 300, height: 200)))
    }

    @Test func returnsCreditForEveryByte() {
        let engine = SwiftTermEngine(metal: false)
        let taken = Mutex(0)
        engine.feed(Data("déjà".utf8)) { bytes in taken.withLock { $0 += bytes } }
        #expect(taken.withLock { $0 } == 6)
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

@Suite struct LaunchOptionsTests {
    @Test func aNormalLaunchHasNone() {
        let options = LaunchOptions(["Pavonis"])
        #expect(options.select == nil && options.engine == nil && !options.isCheck)
    }

    @Test func readsTheChecks() {
        let options = LaunchOptions(["Pavonis", "--select", "t7", "--engine", "ghostty", "--image", "out.png"])
        #expect(options.select == "t7" && options.engine == .ghostty && options.image == "out.png" && options.isCheck)
        #expect(LaunchOptions(["Pavonis", "--switch-with", "t8"]).isCheck)
    }

    @Test func ignoresWhatItDoesNotKnow() {
        let options = LaunchOptions(["Pavonis", "--engine", "invented", "--select"])
        #expect(options.engine == nil && options.select == nil)
    }
}
