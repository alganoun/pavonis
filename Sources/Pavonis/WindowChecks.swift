import AppKit
import SwiftTerm

/// Saves a picture of one of our own windows, Metal content included. Needs no screen recording
/// permission, which only concerns other apps' windows. For checks, never used by the app itself.
@MainActor
enum WindowCapture {
    private typealias Create = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?

    @discardableResult
    static func save(_ window: NSWindow, to path: String) -> Bool {
        // Removed from the SDK, still in the system; ScreenCaptureKit would ask for the permission.
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else {
            return false
        }
        let create = unsafeBitCast(symbol, to: Create.self)
        let onlyThisWindow: UInt32 = 1 << 3, withoutShadow: UInt32 = 1 << 0
        guard
            let image = create(.null, onlyThisWindow, UInt32(window.windowNumber), withoutShadow)?.takeRetainedValue(),
            let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { return false }
        return (try? png.write(to: URL(filePath: path))) != nil
    }
}

/// Checks of the real window, which then quits:
/// `Pavonis --select t7 --image out.png` saves a picture of a session;
/// `Pavonis --first-launch folder` goes from no space to an agent with the keys of the user, and saves each screen;
/// `Pavonis --select t7 --switch-with t8` measures 100 switches between two, then rest;
/// `Pavonis --select t7 --echo 200` types 200 letters in a session that echoes them, and measures each echo;
/// `Pavonis --select t7 --search refund` opens the search, types a text and removes it, 20 times, and measures each answer.
/// With `--image out.png`, it also saves a picture of what the text finds;
/// `Pavonis --select t7 --measure rest --seconds 60` measures a scenario of `PerformanceCheck`;
/// `Pavonis --select t7 --losses out.png` says what the window shows each time the core is back. `scripts/losses.py` runs it;
/// `Pavonis --update folder` looks for an update, says what each window of it holds, saves it and presses its first button.
/// `scripts/updates.sh` runs it.
/// `-AppleLanguages "(en)"` or `"(fr)"` can be added to each: macOS then gives that language to this launch alone.
struct LaunchOptions {
    var select: String?
    var image: String?
    var switchWith: String?
    var firstLaunch: String?
    var echo: Int?
    var search: String?
    var losses: String?
    var update: String?
    var measure: PerformanceCheck.Scenario?
    var seconds: Double
    var isCheck: Bool {
        image != nil || switchWith != nil || firstLaunch != nil || echo != nil || search != nil || losses != nil
            || measure != nil || update != nil
    }

    init(_ arguments: [String] = CommandLine.arguments) {
        func value(_ name: String) -> String? {
            arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        }
        select = value("--select")
        image = value("--image")
        switchWith = value("--switch-with")
        firstLaunch = value("--first-launch")
        echo = value("--echo").flatMap(Int.init)
        search = value("--search")
        losses = value("--losses")
        update = value("--update")
        measure = value("--measure").flatMap(PerformanceCheck.Scenario.init)
        seconds = value("--seconds").flatMap(Double.init) ?? 60
    }

    @MainActor
    func apply(to model: AppModel, _ sidebar: SidebarState) async {
        if let firstLaunch { return await startFirstAgent(model, firstLaunch) }
        if let update { return await followUpdate(model, update) }
        guard let select else { return }
        let deadline = ContinuousClock.now + .seconds(10)
        func wait(_ condition: () -> Bool) async {
            while !condition(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(10)) }
        }
        await wait { model.items[select] != nil }
        model.selection = select
        if let measure {
            await PerformanceCheck(measure, model: model, seconds: seconds, image: image).run()
        }
        if let switchWith { return await measureSwitches(model, select, switchWith) }
        if let echo {
            // The tickets come after the session. A panel that is not there in time is said below.
            await wait {
                model.host.phase == .live
                    && (model.items[select]?.wantsTicketPanel != true || model.ticketBeside != nil)
            }
            return await measureEcho(model, echo)
        }
        if let search {
            await wait { model.host.phase == .live }
            return await measureSearch(model, sidebar.selector, search)
        }
        if let losses { return await followLosses(model, losses) }
        guard let image else { return }
        await wait { model.host.phase == .live }
        // Leaves the window server the time to show the last frames.
        try? await Task.sleep(for: .milliseconds(700))
        let window = NSApplication.shared.windows.first { $0.isVisible && $0.contentView != nil }
        let saved = window.map { WindowCapture.save($0, to: image) } ?? false
        let grid = model.host.grid.map { "\($0.cols) x \($0.rows)" } ?? "-"
        let time = model.host.openingTime.map { "\($0)" } ?? "-"
        print("phase \(model.host.phase), grid \(grid), opened in \(time), image \(saved)")
        exit(saved ? 0 : 1)
    }

    /// Two keys: Return creates the space, Return starts the agent. They go to our own window, not through macOS.
    @MainActor
    private func startFirstAgent(_ model: AppModel, _ folder: String) async {
        @MainActor func step(_ name: String, until isThere: () -> Bool) async -> NSWindow {
            let deadline = ContinuousClock.now + .seconds(15)
            while !isThere() {
                guard ContinuousClock.now < deadline else {
                    print("\(name) did not come: \(model.link), \(model.spaces.count) spaces, \(model.host.phase)")
                    exit(1)
                }
                try? await Task.sleep(for: .milliseconds(10))
            }
            // Leaves the window server the time to show the last frames.
            try? await Task.sleep(for: .milliseconds(700))
            guard let window = NSApplication.shared.windows.first(where: { $0.isVisible && $0.contentView != nil }),
                WindowCapture.save(window, to: "\(folder)/\(name).png")
            else { print("no picture of \(name)"); exit(1) }
            return window
        }
        @MainActor func pressReturn(in window: NSWindow) {
            let key = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
                isARepeat: false, keyCode: 36)
            if let key, !window.performKeyEquivalent(with: key) { window.sendEvent(key) }
        }
        pressReturn(in: await step("first-space") { model.isOnline && model.spaces.isEmpty })
        pressReturn(in: await step("empty-space") { !model.spaces.isEmpty && model.installedAgents != nil })
        print("agents found: \((model.installedAgents ?? []).map(\.command))")
        _ = await step("first-agent") {
            model.selection.flatMap { model.items[$0] }?.isAgent == true && model.host.phase == .live
        }
        print("agent \(model.selection ?? "-") \(model.host.access)")
        exit(0)
    }

    /// Types `a` each time the session is back, and `x` each time the core is lost. Goes on until it is ended, or for a
    /// minute without a loss.
    @MainActor
    private func followLosses(_ model: AppModel, _ image: String) async {
        struct Shown: Encodable {
            var access: String
            var selection: String?
            var rows: [String: [String]]
            var ended: [String]
            var memory: Double
        }
        func fail(_ what: String) -> Never { print("losses: \(what)"); exit(1) }
        @MainActor func wait(_ what: String, _ condition: () -> Bool) async {
            let deadline = ContinuousClock.now + .seconds(60)
            while !condition() {
                guard ContinuousClock.now < deadline else { fail("\(what): \(model.link), \(model.host.phase)") }
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
        @MainActor func press(_ letter: String) {
            guard let window = model.host.container.window,
                window.firstResponder === model.host.container.shownView,
                let key = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                    characters: letter, charactersIgnoringModifiers: letter, isARepeat: false, keyCode: 0)
            else { fail("\(letter) cannot be typed") }
            window.sendEvent(key)
        }
        while true {
            await wait("not back") { model.isOnline && model.host.phase == .live }
            let access = "\(model.host.access)"
            model.setAccess(.typing)
            await wait("no typing") { model.host.takesKeys }
            press("a")
            // The window draws, and what the last connection left is freed.
            try? await Task.sleep(for: .seconds(1))
            let shown = Shown(
                access: access, selection: model.selection,
                rows: Dictionary(uniqueKeysWithValues: model.sections.map { ($0.id, model.listed($0).sessions) }),
                ended: model.items.values.filter { !$0.isLive }.map(\.address).sorted(), memory: Usage.footprint())
            guard let window = model.host.container.window, WindowCapture.save(window, to: image),
                let line = try? JSONEncoder().encode(shown)
            else { fail("no picture") }
            FileHandle.standardOutput.write(line + Data("\n".utf8))
            await wait("no loss") { !model.isOnline }
            press("x")
        }
    }

    /// First as the check of the day does, then as the user who asks. Ends with the app when it is replaced, or once
    /// nothing is left to press.
    @MainActor
    private func followUpdate(_ model: AppModel, _ folder: String) async {
        @Sendable func fail(_ what: String) -> Never { print("update: \(what)"); exit(1) }
        @Sendable func say(_ what: String) { FileHandle.standardOutput.write(Data((what + "\n").utf8)) }
        @MainActor func wait(_ seconds: Int, _ condition: () -> Bool) async -> Bool {
            let deadline = ContinuousClock.now + .seconds(seconds)
            while !condition() {
                guard ContinuousClock.now < deadline else { return false }
                try? await Task.sleep(for: .milliseconds(20))
            }
            return true
        }
        @MainActor func save(_ window: NSWindow?, _ name: String) async {
            // Leaves the window server the time to show the last frames.
            try? await Task.sleep(for: .milliseconds(700))
            guard let window, WindowCapture.save(window, to: "\(folder)/\(name).png") else {
                fail("no picture: \(name)")
            }
        }
        guard await wait(40, { model.isOnline }) else { fail("no core: \(model.link)") }
        guard let updates = model.updates else { fail("no address for the updates") }
        let app = NSApplication.shared
        let before = app.windows.filter(\.isVisible)
        About.show(link: model.link, session: model.endpoint.session)
        let about = app.windows.first { $0.isVisible && !before.contains($0) }
        await save(about, "about")
        about?.close()

        updates.start()
        if await wait(10, { updates.found != nil }), let found = updates.found {
            await save(before.first, "found")
            guard app.windows.allSatisfy({ !$0.isVisible || before.contains($0) }) else {
                fail("a window opened by itself")
            }
            say("found \(found)")
            model.openSettings(.appearance)
            await save(before.first, "settings")
        }
        guard await wait(10, { updates.canCheck }) else { fail("cannot check") }
        updates.check()
        // A timer, as an error of Sparkle is a modal alert: it stops the main queue, and every task with it.
        var (pressed, seen, last) = (0, nil as NSButtonCell?, ContinuousClock.now)
        let timer = Timer(timeInterval: 0.7, repeats: true) { _ in
            MainActor.assumeIsolated {
                guard let next = Self.button(besides: before) else {
                    if ContinuousClock.now - last > .seconds(pressed == 0 ? 30 : 5) { exit(pressed == 0 ? 1 : 0) }
                    return
                }
                guard seen === next.button else { return seen = next.button }
                // macOS 27 draws an alert in another window than the one that has its buttons.
                let windows = [next.window] + app.windows.filter { $0.isVisible && !before.contains($0) }
                guard windows.contains(where: { WindowCapture.save($0, to: "\(folder)/update-\(pressed + 1).png") })
                else { return }
                (pressed, seen, last) = (pressed + 1, nil, .now)
                say("window \(pressed): \((next.window.contentView.map(Self.texts) ?? []).joined(separator: " | "))")
                next.button.performClick(nil)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    @MainActor
    private static func texts(in view: NSView) -> [String] {
        guard !view.isHidden else { return [] }
        let own = (view as? NSButton)?.title ?? (view as? NSTextField)?.stringValue ?? (view as? NSTextView)?.string
        return (own.map { [$0] } ?? []).filter { !$0.isEmpty } + view.subviews.flatMap(texts)
    }

    /// The button that Return presses in a window that is not one of these.
    @MainActor
    private static func button(besides known: [NSWindow]) -> (window: NSWindow, button: NSButtonCell)? {
        for window in NSApplication.shared.windows where window.isVisible && !known.contains(window) {
            if let button = window.defaultButtonCell, button.isEnabled { return (window, button) }
        }
        return nil
    }

    /// From a real key event to the moment when the terminal has the letter that came back, not until the pixels show it.
    @MainActor
    private func measureEcho(_ model: AppModel, _ count: Int) async {
        func fail(_ what: String) -> Never { print("echo: \(what)"); exit(1) }
        model.setAccess(.typing)
        let deadline = ContinuousClock.now + .seconds(5)
        while !model.host.takesKeys || model.host.container.window == nil {
            guard ContinuousClock.now < deadline else { fail("the session cannot be typed in") }
            try? await Task.sleep(for: .milliseconds(10))
        }
        // The panel and the size of the session settle first.
        try? await Task.sleep(for: .seconds(1))
        guard let window = model.host.container.window, let view = model.host.container.shownView as? TerminalView
        else { fail("no terminal") }
        // The cursor does not move after a letter in the last column, so the text of its row counts too.
        func written() -> String {
            guard let now = view.terminalContentSnapshot(region: .rows(0..<0)) else { return "" }
            let row = view.terminalContentSnapshot(region: .rows(now.cursorRow..<now.cursorRow + 1))?.rows.first?.text
            return "\(now.cursorRow) \(now.cursorColumn) \(row ?? "")"
        }
        var times: [Double] = []
        for number in 0..<count {
            guard
                let key = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                    characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 12)
            else { fail("no key") }
            let (before, start) = (written(), ContinuousClock.now)
            window.sendEvent(key)
            while written() == before {
                guard ContinuousClock.now < start + .seconds(3) else { fail("letter \(number) did not come back") }
                try? await Task.sleep(for: .microseconds(100))
            }
            times.append((ContinuousClock.now - start) / .milliseconds(1))
            try? await Task.sleep(for: .milliseconds(20))
        }
        times.sort()
        let reading = model.currentSpace.flatMap { model.tickets.entries[$0.id]?.reading }
        print(
            String(
                format: "echo %.2f ms median, %.2f p95, %.2f max of %d", times[count / 2], times[count * 95 / 100],
                times[count - 1], count),
            "| panel \(model.ticketBeside.map { "#\($0.issue.iid)" } ?? "hidden")",
            "| GitLab \(reading.map { "\($0)" } ?? "none")")
        exit(0)
    }

    /// From a real key event to the moment when the window has drawn what the new text finds, not until the pixels show it.
    @MainActor
    private func measureSearch(_ model: AppModel, _ selector: SpaceSelector, _ text: String) async {
        func fail(_ what: String) -> Never { print("search: \(what)"); exit(1) }
        @MainActor func open() async -> (Search, NSWindow) {
            if selector.isOpen { selector.close() }
            try? await Task.sleep(for: .milliseconds(100))
            selector.toggleSearch()
            // The files and the kept tickets are read by then.
            try? await Task.sleep(for: .milliseconds(500))
            guard let search = selector.search, let window = model.host.container.window,
                window.firstResponder is NSTextView
            else { fail("the field does not have the keys") }
            return (search, window)
        }
        var (search, window) = await open()
        func press(_ characters: String, _ code: UInt16) async -> Double {
            guard
                let key = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                    characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
            else { fail("no key") }
            let (before, start) = (search.text, ContinuousClock.now)
            window.sendEvent(key)
            while search.text == before || search.answered != search.text {
                guard ContinuousClock.now < start + .seconds(3) else { fail("no answer to « \(search.text) »") }
                try? await Task.sleep(for: .microseconds(100))
            }
            window.layoutIfNeeded()
            window.displayIfNeeded()
            let time = (ContinuousClock.now - start) / .milliseconds(1)
            try? await Task.sleep(for: .milliseconds(20))
            return time
        }
        var (first, others): ([Double], [Double]) = ([], [])
        for round in 0..<20 {
            // The first one is open already, so that the very first letter comes in the first panel, as for the user.
            if round > 0 { (search, window) = await open() }
            for (place, letter) in text.enumerated() {
                let time = await press(String(letter), 0)
                if place == 0 { first.append(time) } else { others.append(time) }
            }
            for _ in text { others.append(await press("\u{7f}", 51)) }
        }
        func summary(_ times: [Double]) -> String {
            let (times, count) = (times.sorted(), times.count)
            return String(
                format: "%.1f ms median, %.1f p95, %.1f max of %d", times[count / 2], times[count * 95 / 100],
                times[count - 1], count)
        }
        let tickets = model.tickets.entries.values.reduce(0) { $0 + ($1.list?.rows.count ?? 0) }
        print("very first letter: \(String(format: "%.1f", first.removeFirst())) ms")
        print("first letter of the next openings: \(summary(first))")
        print("other letters: \(summary(others))")
        print(
            "\(model.items.count) sessions, \(model.sections.count) spaces, \(tickets) tickets, \(search.fileCount) files"
        )
        if let image {
            (search, window) = await open()
            for letter in text { _ = await press(String(letter), 0) }
            try? await Task.sleep(for: .milliseconds(700))
            guard WindowCapture.save(window, to: image) else { fail("no picture") }
        }
        exit(0)
    }

    @MainActor
    private func measureSwitches(_ model: AppModel, _ one: String, _ two: String) async {
        var times: [Double] = []
        let cpu = Usage.cpuTime()
        for turn in 0..<100 {
            model.selection = turn.isMultiple(of: 2) ? two : one
            let deadline = ContinuousClock.now + .seconds(3)
            while model.host.phase != .live {
                guard ContinuousClock.now < deadline else { print("switch \(turn): \(model.host.phase)"); exit(1) }
                try? await Task.sleep(for: .milliseconds(1))
            }
            if let time = model.host.openingTime { times.append(time / .milliseconds(1)) }
            // Lets the window draw, as it does between two clicks.
            try? await Task.sleep(for: .milliseconds(40))
        }
        let perSwitch = (Usage.cpuTime() - cpu) / 100 * 1000
        try? await Task.sleep(for: .seconds(1))
        let rest = Usage.cpuTime()
        try? await Task.sleep(for: .seconds(5))
        let idle = (Usage.cpuTime() - rest) / 5 * 100
        times.sort()
        print(
            String(
                format:
                    "switch %.1f ms median, %.1f p95, %.1f max | %.1f ms CPU each | idle %.2f %% | memory %.0f MB",
                times[50], times[94], times[99], perSwitch, idle, Usage.footprint()))
        exit(0)
    }
}
