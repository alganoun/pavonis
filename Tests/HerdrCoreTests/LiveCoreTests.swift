import Foundation
import Synchronization
import Testing
@testable import HerdrCore

/// A Herdr Core of its own, started for one test and removed after it. The user's core is never used.
private struct TestCore {
    static let hc: String? = {
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        return (path.split(separator: ":").map(String.init) + [NSHomeDirectory() + "/.local/bin"])
            .map { $0 + "/hc" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }()

    let endpoint: Endpoint

    static func with(_ body: (TestCore) async throws -> Void) async throws {
        let core = TestCore(endpoint: .named("pavonis-test-\(UUID().uuidString.prefix(8).lowercased())"))
        try core.hc("server", "start")
        let result: Result<Void, any Error>
        do { result = .success(try await body(core)) } catch { result = .failure(error) }
        try core.hc("server", "stop")
        try? FileManager.default.removeItem(atPath: (core.endpoint.socketPath as NSString).deletingLastPathComponent)
        try result.get()
    }

    @discardableResult
    func hc(_ arguments: String...) throws -> String {
        let process = Process()
        process.executableURL = URL(filePath: try #require(Self.hc))
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("HC_") }
        environment["HC_SESSION"] = endpoint.session
        process.environment = environment
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0, "hc \(arguments.joined(separator: " "))")
        return String(decoding: data, as: UTF8.self)
    }

    /// Starts a shell script in a terminal and returns its address.
    func run(_ script: String) throws -> String {
        struct Started: Decodable { var address: String }
        let json = try hc("run", "--bg", "--json", "--", "/bin/sh", "-c", script)
        return try JSONDecoder().decode(Started.self, from: Data(json.utf8)).address
    }
}

/// Collects what a stream sends, and lets a test wait for it.
private final class Recorder: Sendable {
    private let events = Mutex<[StreamEvent]>([])
    var onEvent: @Sendable (StreamEvent) -> Void { { event in self.events.withLock { $0.append(event) } } }

    var text: String { String(decoding: bytes, as: UTF8.self) }
    var grids: [Grid] { events.withLock { $0.compactMap { if case .resize(let grid) = $0 { grid } else { nil } } } }
    var isClosed: Bool { events.withLock { $0.contains { if case .closed = $0 { true } else { false } } } }
    var bytes: Data {
        events.withLock { $0.reduce(into: Data()) { if case .output(let data) = $1 { $0.append(data) } } }
    }
}

private func eventually(_ what: Comment, _ condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(30)
    while !condition() {
        guard ContinuousClock.now < deadline else { Issue.record(what); throw CancellationError() }
        try await Task.sleep(for: .milliseconds(2))
    }
}

@Suite(.enabled(if: TestCore.hc != nil, "needs the hc command")) struct LiveCoreTests {
    @Test func showsTheScreenThenLiveOutput() async throws {
        try await TestCore.with { core in
            let address = try core.run("printf 'first screen'; read line; printf \"got $line\"; sleep 60")
            let (connection, hello) = try await CoreConnection.connect(to: core.endpoint)
            #expect(hello.framed)
            let recorder = Recorder()
            let stream = try await connection.observe(address, handler: recorder.onEvent)
            try await eventually("first paint") { recorder.text.contains("first screen") }
            #expect(recorder.grids.first == Grid(cols: stream.terminal.cols, rows: stream.terminal.rows))
            try core.hc("send", address, "hello")
            try await eventually("live output") { recorder.text.contains("got hello") }
            connection.disconnect()
        }
    }

    @Test func watchingNeverChangesTheSize() async throws {
        try await TestCore.with { core in
            let address = try core.run("sleep 60")
            let (connection, _) = try await CoreConnection.connect(to: core.endpoint)
            let before = try #require(try await connection.listTerminals().first)
            let recorder = Recorder()
            let stream = try await connection.observe(address, handler: recorder.onEvent)
            try await eventually("grid") { !recorder.grids.isEmpty }
            stream.close()
            let after = try #require(try await connection.listTerminals().first)
            #expect(before.cols == after.cols && before.rows == after.rows)
            #expect(before.cols != 80, "the size sent by observe must differ for this test to prove anything")
            connection.disconnect()
        }
    }

    /// Core stops at 256 KiB without credit, so going past it proves that credit is returned.
    @Test func longOutputKeepsFlowing() async throws {
        try await TestCore.with { core in
            let address = try core.run("read line; head -c 3000000 /dev/zero | tr '\\0' 'x'; printf END; sleep 60")
            let (connection, _) = try await CoreConnection.connect(to: core.endpoint)
            let recorder = Recorder()
            let holder = Mutex<ObservedStream?>(nil)
            let stream = try await connection.observe(address) { event in
                recorder.onEvent(event)
                if case .output(let data) = event { holder.withLock { $0 }?.consumed(data.count) }
            }
            holder.withLock { $0 = stream }
            try core.hc("send", address, "go")
            try await eventually("end of a long output") { recorder.text.contains("END") }
            #expect(recorder.bytes.count > 1_000_000)
            connection.disconnect()
        }
    }

    @Test func closedStreamsStaySilentAndOthersGoOn() async throws {
        try await TestCore.with { core in
            let loop = "i=0; while :; do i=$((i+1)); printf \"%s-$i \" NAME; sleep 0.01; done"
            let one = try core.run(loop.replacingOccurrences(of: "NAME", with: "one"))
            let two = try core.run(loop.replacingOccurrences(of: "NAME", with: "two"))
            let (connection, _) = try await CoreConnection.connect(to: core.endpoint)
            for turn in 0..<100 {
                let recorder = Recorder()
                let (address, mine, other) = turn.isMultiple(of: 2) ? (one, "one-", "two-") : (two, "two-", "one-")
                let stream = try await connection.observe(address, handler: recorder.onEvent)
                try await eventually("output of \(address)") { recorder.text.contains(mine) }
                stream.close()
                let count = recorder.bytes.count
                #expect(!recorder.text.contains(other))
                if turn == 99 {
                    try await Task.sleep(for: .milliseconds(100))
                    #expect(recorder.bytes.count - count < 64, "a closed stream went on")
                }
            }
            connection.disconnect()
        }
    }

    @Test func followsSessionsAndDocuments() async throws {
        try await TestCore.with { core in
            let (connection, _) = try await CoreConnection.connect(to: core.endpoint)
            let state = Mutex(SessionState())
            let snapshot = try await connection.subscribe { event in state.withLock { $0.apply(event) } }
            #expect(snapshot.terminals.isEmpty)
            #expect(try await connection.spaceLayout() == SpaceLayout())
            let address = try core.run("printf '\\033]0;My title\\007'; read line")
            try await eventually("title") { state.withLock { $0.terminals[address]?.title == "My title" } }
            try core.hc("send", address, "bye")
            try await eventually("end") { state.withLock { $0.terminals[address]?.isLive != true } }
            connection.disconnect()
        }
    }

    /// The event channel has the same 256 KiB limit as a terminal.
    @Test func manyEventsKeepFlowing() async throws {
        try await TestCore.with { core in
            let (connection, _) = try await CoreConnection.connect(to: core.endpoint)
            let state = Mutex(SessionState())
            let received = Mutex(0)
            _ = try await connection.subscribe { event in
                state.withLock { $0.apply(event) }
                if case .change(_, _, .title(let title)) = event { received.withLock { $0 += title.utf8.count } }
            }
            let padding = String(repeating: "x", count: 2000)
            let address = try core.run(
                "i=0; while [ $i -lt 450 ]; do i=$((i+1)); printf \"\\033]0;\(padding) $i\\007\"; sleep 0.001; done; printf '\\033]0;last\\007'; sleep 60")
            try await eventually("last title") { state.withLock { $0.terminals[address]?.title == "last" } }
            #expect(received.withLock { $0 } > 256 * 1024, "too few events to prove anything")
            connection.disconnect()
        }
    }

    @Test func reportsErrorsAndDisconnection() async throws {
        try await TestCore.with { core in
            let (connection, _) = try await CoreConnection.connect(to: core.endpoint)
            let error = await #expect(throws: CoreError.self) { _ = try await connection.observe("t99") { _ in } }
            guard case .remote("not_found", _) = error else { Issue.record("got \(String(describing: error))"); return }

            let address = try core.run("sleep 60")
            let recorder = Recorder()
            _ = try await connection.observe(address, handler: recorder.onEvent)
            let gone = Mutex(false)
            connection.onDisconnect { gone.withLock { $0 = true } }
            connection.disconnect()
            try await eventually("disconnection") { gone.withLock { $0 } }
            #expect(recorder.isClosed)
            await #expect(throws: CoreError.disconnected) { _ = try await connection.listTerminals() }
        }
        await #expect(throws: CoreError.self) { _ = try await CoreConnection.connect(to: .named("pavonis-missing")) }
    }
}
