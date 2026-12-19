import AppKit
import HerdrCore

/// Measures one engine in a real window: `Pavonis --bench ghostty [--image out.png]`.
@MainActor
struct Bench {
    private let kind: EngineKind
    private let image: String?

    init?(_ arguments: [String]) {
        guard let i = arguments.firstIndex(of: "--bench"), arguments.indices.contains(i + 1),
            let kind = EngineKind(rawValue: arguments[i + 1])
        else { return nil }
        self.kind = kind
        image = arguments.firstIndex(of: "--image").flatMap {
            arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil
        }
    }

    func run() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task {
            await measure()
            exit(0)
        }
        app.run()
    }

    private func measure() async {
        let before = Usage.footprint()
        let grid = Grid(cols: 160, rows: 48)
        let window = NSWindow(
            contentRect: CGRect(x: 80, y: 80, width: 1320, height: 840), styleMask: [.titled],
            backing: .buffered, defer: false)
        let container = TerminalContainer()
        window.contentView = container

        var creation: [Double] = []
        var engine = kind.make()
        for _ in 0..<12 {
            let start = ContinuousClock.now
            engine = kind.make()
            container.show(engine.view)
            engine.fit(grid, in: container.contentSize)
            engine.feed(Data("ready".utf8)) { _ in }
            creation.append((ContinuousClock.now - start) / .milliseconds(1))
            if !window.isVisible { window.orderFrontRegardless() }
            try? await Task.sleep(for: .milliseconds(60))
        }
        let resting = Usage.footprint()

        // Throughput, with the main thread returning to AppKit between pieces as in the app.
        let piece = Self.sample(bytes: 256 * 1024)
        let cpu = Usage.cpuTime()
        let start = ContinuousClock.now
        var longest = 0.0
        for _ in 0..<160 {
            let turn = ContinuousClock.now
            engine.feed(piece) { _ in }
            engine.settle()
            longest = max(longest, (ContinuousClock.now - turn) / .milliseconds(1))
            await Task.yield()
        }
        let seconds = (ContinuousClock.now - start) / .seconds(1)
        let used = Usage.cpuTime() - cpu
        let megabytes = Double(piece.count * 160) / 1_048_576

        // An agent at work: small writes, 60 times a second.
        try? await Task.sleep(for: .seconds(1))
        let busyCPU = Usage.cpuTime()
        for i in 0..<300 {
            engine.feed(Data("\u{1b}[H\u{1b}[2K\u{1b}[3\(i % 8)mworking \(i)\u{1b}[0m".utf8)) { _ in }
            try? await Task.sleep(for: .milliseconds(16))
        }
        let busy = (Usage.cpuTime() - busyCPU) / 5 * 100

        engine.feed(Self.card) { _ in }
        engine.settle()
        try? await Task.sleep(for: .milliseconds(500))
        let idleCPU = Usage.cpuTime()
        try? await Task.sleep(for: .seconds(5))
        let idle = (Usage.cpuTime() - idleCPU) / 5 * 100

        creation.sort()
        print(
            String(
                format:
                    "%@: new view %.1f ms median, %.1f max | %.0f MB/s, %.2f s CPU for %.0f MB, longest 256 KB %.1f ms | 60 writes/s %.1f %% CPU | idle %.2f %% | memory %.0f MB at rest, %.0f MB after (start %.0f)",
                kind.label, creation[creation.count / 2], creation[creation.count - 1], megabytes / seconds, used,
                megabytes, longest,
                busy, idle, resting, Usage.footprint(), before))
        if let image { print("image \(WindowCapture.save(window, to: image))") }
    }

    /// Colored lines of mixed text, close to what agents and builds print.
    private static func sample(bytes: Int) -> Data {
        var out = Data()
        var i = 0
        while out.count < bytes {
            let line =
                "\u{1b}[38;5;\(i % 256)m\(i)\u{1b}[0m src/module\(i % 97)/file.swift:\(i % 400) \u{1b}[1mwarning\u{1b}[0m déjà vu → 日本 value \(i * 7919)\r\n"
            out.append(Data(line.utf8))
            i += 1
        }
        return out
    }

    /// A screen with what goes wrong first: accents, wide characters, emoji, boxes, colors, styles.
    private static let card: Data = {
        var text = "\u{1b}[2J\u{1b}[H┌──────────── Pavonis ────────────┐\r\n"
        text += "│ accents : éàùçœ ÉÀ « guillemets » │\r\n└─────────────────────────────────┘\r\n"
        text += "wide: 日本語 한국어 | emoji: 🦚 👩‍💻 ✅ 🇫🇷 | powerline: \u{e0b0}\r\n"
        let styles = [(1, "bold"), (3, "italic"), (4, "underline"), (9, "strike"), (7, "inverse"), (2, "dim")]
        for (code, name) in styles { text += "\u{1b}[\(code)m\(name)\u{1b}[0m " }
        text += "\r\n"
        for color in 0..<16 { text += "\u{1b}[48;5;\(color)m  " }
        text += "\u{1b}[0m\r\n"
        for step in 0..<60 { text += "\u{1b}[48;2;\(step * 4);80;\(255 - step * 4)m " }
        text += "\u{1b}[0m\r\n\u{1b}[48;160Hx\u{1b}[48;1Hlast row, last column ends with x"
        return Data(text.utf8)
    }()
}
