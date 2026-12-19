import AppKit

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
/// `Pavonis --select t7 --engine ghostty --image out.png` saves a picture of a session;
/// `Pavonis --select t7 --switch-with t8 --engine ghostty` measures 100 switches between two, then rest.
struct LaunchOptions {
    var select: String?
    var engine: EngineKind?
    var image: String?
    var switchWith: String?
    var isCheck: Bool { image != nil || switchWith != nil }

    init(_ arguments: [String] = CommandLine.arguments) {
        func value(_ name: String) -> String? {
            arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        }
        select = value("--select")
        engine = value("--engine").flatMap(EngineKind.init)
        image = value("--image")
        switchWith = value("--switch-with")
    }

    @MainActor
    func apply(to model: AppModel) async {
        guard let select else { return }
        let deadline = ContinuousClock.now + .seconds(10)
        func wait(_ condition: () -> Bool) async {
            while !condition(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(10)) }
        }
        await wait { model.items[select] != nil }
        model.selection = select
        if let switchWith { return await measureSwitches(model, select, switchWith) }
        guard let image else { return }
        await wait { model.host.phase == .live }
        // Leaves the window server the time to show the last frames.
        try? await Task.sleep(for: .milliseconds(700))
        let window = NSApplication.shared.windows.first { $0.isVisible && $0.contentView != nil }
        let saved = window.map { WindowCapture.save($0, to: image) } ?? false
        print("phase \(model.host.phase), opened in \(model.host.openingTime.map { "\($0)" } ?? "-"), image \(saved)")
        exit(saved ? 0 : 1)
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
                    "%@: switch %.1f ms median, %.1f p95, %.1f max | %.1f ms CPU each | idle %.2f %% | memory %.0f MB",
                model.engine.label, times[50], times[94], times[99], perSwitch, idle, Usage.footprint()))
        exit(0)
    }
}
