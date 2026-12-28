import AppKit
import SwiftTerm
import Synchronization

/// What the real window measures of itself, then prints as one line of JSON: `Pavonis --select t7 --measure rest`.
/// `scripts/performance.py` prepares the sessions, runs each scenario three times and writes the table.
@MainActor
struct PerformanceCheck {
    enum Scenario: String {
        /// Nothing happens for `seconds`.
        case rest
        /// The shown session writes for `seconds`, then `keyCount` keys are typed while it goes on.
        case output
        /// `keyCount` keys are typed in a session that only answers them.
        case typing
        /// `switchCount` clicks on the rows in sight.
        case navigation
        /// The app is hidden for `seconds`, then shown again.
        case background
    }

    static let switchCount = 100
    static let keyCount = 200

    let scenario: Scenario
    let model: AppModel
    let seconds: Double
    let image: String?
    private let frames = FrameLog()

    init(_ scenario: Scenario, model: AppModel, seconds: Double, image: String?) {
        (self.scenario, self.model, self.seconds, self.image) = (scenario, model, seconds, image)
    }

    func run() async -> Never {
        await wait("not live", seconds: 20) { model.host.phase == .live && model.host.container.window != nil }
        if scenario != .navigation {
            model.setAccess(.typing)
            await wait("cannot be typed in") { model.host.takesKeys }
        }
        believeActive()
        window.orderFrontRegardless()
        await wait("covered by another window") { isSeen }
        if scenario != .background { failWhenCovered() }
        TerminalView.onFramePresented = { [frames] in
            frames.add()
            Signposts.frameEnded()
        }
        // What the launch started has ended by then.
        try? await Task.sleep(for: .seconds(5))
        var figures =
            switch scenario {
            case .rest: await rest()
            case .output: await output()
            case .typing: await typing()
            case .navigation: await navigation()
            case .background: await background()
            }
        guard isSeen else { fail("covered by another window") }
        guard model.isOnline, model.host.phase == .live else { fail("the session was lost") }
        guard terminal.isUsingMetalRenderer else { fail("not drawn with Metal") }
        figures["refreshRate"] = refreshRate
        figures["sessions"] = Double(model.items.count)
        figures["cols"] = model.host.grid.map { Double($0.cols) }
        figures["rows"] = model.host.grid.map { Double($0.rows) }
        if let image {
            try? await Task.sleep(for: .milliseconds(700))
            guard WindowCapture.save(window, to: image) else { fail("no picture") }
        }
        guard let line = try? JSONEncoder().encode(figures) else { fail("a figure is not a number") }
        print(String(decoding: line, as: UTF8.self))
        exit(0)
    }

    // MARK: The scenarios

    private func rest() async -> [String: Double] { await use { try? await Task.sleep(for: .seconds(seconds)) } }

    private func output() async -> [String: Double] {
        let fed = terminal.diagnostics.batches
        var marks: [ContinuousClock.Instant] = []
        var figures = await use {
            let start = ContinuousClock.now
            try? await Task.sleep(for: .seconds(seconds))
            // With both ends, so that a stop there counts too.
            marks = [start] + frames.times(from: start) + [.now]
        }
        let writes = Double(terminal.diagnostics.batches - fed) / seconds
        guard writes >= refreshRate else {
            fail("only \(writes) writes a second: some frames have nothing new to show")
        }
        // A gap of two refreshes is one frame that did not come.
        let gaps = zip(marks.dropFirst(), marks).map { ($0 - $1) / .milliseconds(1) }
        let missed = gaps.map { max(0, ($0 * refreshRate / 1000).rounded() - 1) }
        figures["dropped"] = 100 * missed.reduce(0, +) / Double(gaps.count + Int(missed.reduce(0, +)))
        figures["gapP95"] = Self.part(95, of: gaps)
        figures["gapMax"] = gaps.max()
        figures["writes"] = writes
        return figures.merging(await typing()) { $1 }
    }

    private func typing() async -> [String: Double] {
        let (taken, drawn) = await typeKeys()
        return [
            "keyTakenP95": Self.part(95, of: taken), "keyMedian": Self.part(50, of: drawn),
            "keyP95": Self.part(95, of: drawn), "keyMax": drawn.max() ?? 0,
        ]
    }

    /// From a real key event to the terminal that has its echo, and to the frame that surely shows it. The program
    /// says on each line how many keys it got, as `keys=12`.
    private func typeKeys() async -> (taken: [Double], drawn: [Double]) {
        var (taken, drawn): ([Double], [Double]) = ([], [])
        // Nothing is said before the first key in a silent session.
        var count = keysSaid ?? 0
        for number in 0..<Self.keyCount {
            Signposts.pressed()
            let start = ContinuousClock.now
            pressKey()
            await wait("key \(number) did not come back, \(keyboard)", every: .microseconds(200)) {
                (keysSaid ?? 0) > count
            }
            let echoed = ContinuousClock.now
            count += 1
            guard keysSaid == count else { fail("\(keysSaid ?? 0) keys arrived, not \(count)") }
            let shown = await frame(showingWhatCameAt: echoed, "key \(number)")
            taken.append((echoed - start) / .milliseconds(1))
            drawn.append((shown - start) / .milliseconds(1))
            // Not a whole number of refreshes, so that keys fall anywhere between two of them.
            try? await Task.sleep(for: .milliseconds(Int.random(in: 40...60)))
        }
        return (taken, drawn)
    }

    /// When a frame that surely shows it ended. The first one that ends may have been started before, as a new terminal
    /// also draws once while it is empty. The one after it was not. When the first one had it all, a session that says
    /// nothing more has no other: a few refreshes are enough to know.
    private func frame(showingWhatCameAt start: ContinuousClock.Instant, _ what: String) async
        -> ContinuousClock.Instant
    {
        var shown = start
        await wait("\(what) was not drawn", every: .microseconds(200)) {
            let after = frames.times(from: start)
            guard let last = after.prefix(2).last else { return false }
            shown = last
            return after.count > 1 || ContinuousClock.now - last > .seconds(4 / refreshRate)
        }
        return shown
    }

    /// Who has the keys, to explain one that is lost.
    private var keyboard: String {
        "typed in: \(model.host.takesKeys), first responder: \(window.firstResponder.map { "\(type(of: $0))" } ?? "none"), "
            + "composing: \(terminal.hasMarkedText()), app active: \(NSApplication.shared.isActive)"
    }

    /// In the last lines, as the newest one may be incomplete.
    private var keysSaid: Int? {
        lastRows(3).compactMap { $0.split(separator: "keys=").dropFirst().first }
            .compactMap { Int($0.prefix { $0.isNumber }) }.max()
    }

    private func navigation() async -> [String: Double] {
        let rows = sessionRows(in: window.contentView)
        guard rows.count > 2 else { fail("\(rows.count) rows in sight") }
        var (opened, times, wrong): ([Double], [Double], Int) = ([], [], 0)
        guard var place = rows.firstIndex(where: { $0.address == model.selection }) else {
            fail("the shown row is hidden")
        }
        for turn in 0..<Self.switchCount {
            // Up and down the list, never the row already shown.
            place = (place + 1 + turn % (rows.count - 1)) % rows.count
            let row = rows[place]
            guard let wanted = model.items[row.address]?.title, !wanted.isEmpty else { fail("a row has no title") }
            let others = rows.compactMap { model.items[$0.address]?.title }.filter { $0 != wanted }
            Signposts.clicked()
            let start = ContinuousClock.now
            click(row)
            var isWrong = false
            await wait("click \(turn) on \(row.address): \(model.selection ?? "-")") {
                guard model.host.phase == .live else { return false }
                let text = firstRow
                isWrong = isWrong || model.selection != row.address || others.contains(where: text.contains)
                return text.contains(wanted)
            }
            let taken = ContinuousClock.now
            opened.append((taken - start) / .milliseconds(1))
            let shown = await frame(showingWhatCameAt: taken, "click \(turn)")
            times.append((shown - start) / .milliseconds(1))
            try? await Task.sleep(for: .milliseconds(100))
            if isWrong || model.selection != row.address { wrong += 1 }
        }
        return [
            "openedP95": Self.part(95, of: opened), "switchMedian": Self.part(50, of: times),
            "switchP95": Self.part(95, of: times),
            "switchMax": times.max() ?? 0, "wrong": Double(wrong), "rowsInSight": Double(rows.count),
            "memory": Usage.footprint(),
        ]
    }

    private func background() async -> [String: Double] {
        NSApplication.shared.hide(nil)
        await wait("not hidden") { !isSeen }
        // The last frame before it was hidden.
        try? await Task.sleep(for: .seconds(1))
        var figures = await use { try? await Task.sleep(for: .seconds(seconds)) }
        let (hidden, start) = (frames.times(from: .now - .seconds(seconds)).count, ContinuousClock.now)
        NSApplication.shared.unhideWithoutActivation()
        // Without it, the window can come back under those of the user.
        window.orderFrontRegardless()
        await wait("not shown again") { isSeen }
        figures["shownAgain"] = (ContinuousClock.now - start) / .milliseconds(1)
        try? await Task.sleep(for: .seconds(1))
        figures["framesHidden"] = Double(hidden)
        // None when nothing was written meanwhile.
        figures["firstFrame"] = frames.times(from: start).first.map { ($0 - start) / .milliseconds(1) }
        return figures
    }

    // MARK: The window

    private var window: NSWindow {
        guard let window = model.host.container.window else { fail("no window") }
        return window
    }

    private var terminal: TerminalView {
        guard let view = model.host.container.shownView as? TerminalView else { fail("no terminal") }
        return view
    }

    /// The window works as when the user is in it: the cursor blinks and clicks count. Nothing takes the focus from them.
    private func believeActive() {
        let yes: @convention(block) (AnyObject) -> Bool = { _ in true }
        guard let method = class_getInstanceMethod(NSWindow.self, #selector(getter: NSWindow.isKeyWindow)) else {
            fail("the window cannot look active")
        }
        method_setImplementation(method, imp_implementationWithBlock(yes))
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
    }

    /// macOS stops drawing a window that nobody can see, even for a moment.
    private func failWhenCovered() {
        NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
        ) { _ in
            MainActor.assumeIsolated { if !isSeen { fail("covered by another window") } }
        }
    }

    private var isSeen: Bool { window.occlusionState.contains(.visible) }

    private var refreshRate: Double { Double(window.screen?.maximumFramesPerSecond ?? 60) }

    private func lastRows(_ count: Int) -> [String] {
        guard let view = model.host.container.shownView as? TerminalView,
            let cursor = view.terminalContentSnapshot(region: .rows(0..<0))?.cursorRow
        else { return [] }
        return view.terminalContentSnapshot(region: .rows(max(0, cursor + 1 - count)..<cursor + 1))?.rows.map(\.text)
            ?? []
    }

    /// Where a silent session wrote its name.
    private var firstRow: String {
        let view = model.host.container.shownView as? TerminalView
        return view?.terminalContentSnapshot(region: .rows(0..<1))?.rows.first?.text ?? ""
    }

    private func sessionRows(in view: NSView?) -> [RowVisibility.Probe] {
        guard let view else { return [] }
        let mine = (view as? RowVisibility.Probe).map { $0.isInSight ? [$0] : [] } ?? []
        return (mine + view.subviews.flatMap(sessionRows)).sorted {
            $0.convert($0.bounds, to: nil).midY > $1.convert($1.bounds, to: nil).midY
        }
    }

    /// Goes straight to the view under it: the window of an app that is not active keeps a click for itself.
    private func pressKey() {
        let key = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: "a", charactersIgnoringModifiers: "a",
            isARepeat: false, keyCode: 12)
        guard let key else { fail("no key") }
        window.sendEvent(key)
    }

    /// The button is already up when the list looks for it, or the list would hold the main thread.
    private func click(_ row: NSView) {
        let place = row.convert(CGPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil)
        func event(_ type: NSEvent.EventType) -> NSEvent? {
            NSEvent.mouseEvent(
                with: type, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        }
        guard let down = event(.leftMouseDown), let up = event(.leftMouseUp) else { fail("no click") }
        NSApplication.shared.postEvent(up, atStart: false)
        window.contentView?.superview?.hitTest(place)?.mouseDown(with: down)
    }

    // MARK: The figures

    /// What the app uses while `work` goes on.
    private func use(_ work: () async -> Void) async -> [String: Double] {
        let (before, start) = (Usage.sample(), ContinuousClock.now)
        await work()
        let (after, end) = (Usage.sample(), ContinuousClock.now)
        // The terminal has been drawn by then.
        guard after.gpu > 0, after.wakeUps > 0 else { fail("macOS does not say what the app uses") }
        let time = (end - start) / .seconds(1)
        return [
            "cpu": (after.cpu - before.cpu) / time * 100, "gpu": (after.gpu - before.gpu) / time * 100,
            "wakeUps": (after.wakeUps - before.wakeUps) / time, "memory": Usage.footprint(),
            "frames": Double(frames.times(from: start, to: end).count) / time,
        ]
    }

    private static func part(_ percent: Int, of times: [Double]) -> Double {
        let sorted = times.sorted()
        return sorted[min(sorted.count - 1, sorted.count * percent / 100)]
    }

    private func wait(
        _ what: @autoclosure () -> String, seconds: Double = 5, every pause: Duration = .milliseconds(1),
        _ condition: () -> Bool
    ) async {
        let deadline = ContinuousClock.now + .seconds(seconds)
        while !condition() {
            guard ContinuousClock.now < deadline else { fail(what()) }
            try? await Task.sleep(for: pause)
        }
    }

    private func fail(_ what: String) -> Never { print("measure: \(scenario) \(what)"); exit(1) }
}

/// When the graphics card finished each frame of the terminal. The display shows it at its next refresh.
private final class FrameLog: Sendable {
    private let all = Mutex<[ContinuousClock.Instant]>([])

    func add() { all.withLock { $0.append(.now) } }

    func times(from start: ContinuousClock.Instant, to end: ContinuousClock.Instant = .now)
        -> [ContinuousClock.Instant]
    {
        all.withLock { all in
            all[(all.lastIndex { $0 < start }.map { $0 + 1 } ?? 0)...].prefix { $0 <= end }.map { $0 }
        }
    }
}
