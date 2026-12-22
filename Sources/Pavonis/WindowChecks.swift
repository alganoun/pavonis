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
/// `Pavonis --select t7 --echo 200` types 200 letters in a session that echoes them, and measures each echo.
struct LaunchOptions {
    var select: String?
    var image: String?
    var switchWith: String?
    var firstLaunch: String?
    var echo: Int?
    var isCheck: Bool { image != nil || switchWith != nil || firstLaunch != nil || echo != nil }

    init(_ arguments: [String] = CommandLine.arguments) {
        func value(_ name: String) -> String? {
            arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        }
        select = value("--select")
        image = value("--image")
        switchWith = value("--switch-with")
        firstLaunch = value("--first-launch")
        echo = value("--echo").flatMap(Int.init)
    }

    @MainActor
    func apply(to model: AppModel) async {
        if let firstLaunch { return await startFirstAgent(model, firstLaunch) }
        guard let select else { return }
        let deadline = ContinuousClock.now + .seconds(10)
        func wait(_ condition: () -> Bool) async {
            while !condition(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(10)) }
        }
        await wait { model.items[select] != nil }
        model.selection = select
        if let switchWith { return await measureSwitches(model, select, switchWith) }
        if let echo {
            // The tickets come after the session. A panel that is not there in time is said below.
            await wait {
                model.host.phase == .live
                    && (model.items[select]?.wantsTicketPanel != true || model.ticketBeside != nil)
            }
            return await measureEcho(model, echo)
        }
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
