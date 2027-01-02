import Foundation
import Synchronization
import Testing

@testable import HerdrCore

/// A Herdr Core of its own, started for one test and removed after it. The user's core is never used.
struct TestCore {
    static let hc: String? = {
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        return (path.split(separator: ":").map(String.init) + [NSHomeDirectory() + "/.local/bin"])
            .map { $0 + "/hc" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }()

    let endpoint: Endpoint

    static func with(
        started: Bool = true, isolation: isolated (any Actor)? = #isolation, _ body: (TestCore) async throws -> Void
    ) async throws {
        let core = TestCore(endpoint: .named("pavonis-test-\(UUID().uuidString.prefix(8).lowercased())"))
        if started { try await core.start() }
        let result: Result<Void, any Error>
        do { result = .success(try await body(core)) } catch { result = .failure(error) }
        try await core.stop()
        try? FileManager.default.removeItem(atPath: (core.endpoint.socketPath as NSString).deletingLastPathComponent)
        try result.get()
    }

    func start() async throws { try await hc("server", "start") }
    func stop() async throws { try await hc("server", "stop") }

    @discardableResult
    func hc(_ arguments: String...) async throws -> String { try await hc(arguments) }

    /// Waits for `hc` on a thread of its own: most tests run on the main actor, which it would block for all of them.
    private func hc(_ arguments: [String]) async throws -> String {
        let process = Process()
        process.executableURL = URL(filePath: try #require(Self.hc))
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("HC_") }
        environment["HC_SESSION"] = endpoint.session
        process.environment = environment
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        // `waitUntilExit` sometimes never returns, although the process has ended.
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        try process.run()
        let data = await withCheckedContinuation { finished in
            DispatchQueue.global().async {
                let data = output.fileHandleForReading.readDataToEndOfFile()
                exited.wait()
                finished.resume(returning: data)
            }
        }
        #expect(process.terminationStatus == 0, "hc \(arguments.joined(separator: " "))")
        return String(decoding: data, as: UTF8.self)
    }

    /// Starts a shell script in a terminal and returns its address. A kept one comes back when the core restarts.
    func run(_ script: String, kept: Bool = false) async throws -> String {
        struct Started: Decodable { var address: String }
        let json = try await hc(
            ["run", "--bg", "--json"] + (kept ? ["--keep"] : []) + ["--", "/bin/sh", "-c", script])
        return try JSONDecoder().decode(Started.self, from: Data(json.utf8)).address
    }

    /// The process of the core itself.
    func pid() async throws -> Int {
        struct Status: Decodable { var pid: Int }
        return try JSONDecoder().decode(Status.self, from: Data(try await hc("server", "status").utf8)).pid
    }

    /// What the core itself says of a terminal.
    func terminal(_ address: String) async throws -> TerminalRecord? {
        let (connection, _) = try await CoreConnection.connect(to: endpoint)
        defer { connection.disconnect() }
        return try await connection.listTerminals().first { $0.address == address }
    }

    /// Another one means another program, even at the same address.
    func pid(of address: String) async throws -> Int? { try await terminal(address)?.pid }

    /// Puts a terminal in a space, or outside any with nil.
    func place(_ address: String, in space: String?) async throws {
        try await hc("label", address, "\(SpaceList.label)=\(space ?? "")")
    }

    private struct Write<V: Encodable>: Encodable {
        var name: String
        var value: V
        var version: Int
    }
    private struct Written: Decodable {}

    /// Writes a document as another program of the user could.
    func writeDocument(_ name: String, _ value: some Encodable, version: Int = 0) async throws {
        let (connection, _) = try await CoreConnection.connect(to: endpoint)
        defer { connection.disconnect() }
        _ = try await connection.call("doc.set", Write(name: name, value: value, version: version), as: Written.self)
    }

    func documentVersion(_ name: String) async throws -> Int {
        struct Params: Encodable { var name: String }
        struct Document: Decodable { var version: Int }
        let (connection, _) = try await CoreConnection.connect(to: endpoint)
        defer { connection.disconnect() }
        return try await connection.call("doc.get", Params(name: name), as: Document.self).version
    }
}

/// Collects what a stream sends, and lets a test wait for it.
final class Recorder: Sendable {
    private let events = Mutex<[StreamEvent]>([])
    var onEvent: @Sendable (StreamEvent) -> Void { { event in self.events.withLock { $0.append(event) } } }

    var text: String { String(decoding: bytes, as: UTF8.self) }
    var grids: [Grid] { events.withLock { $0.compactMap { if case .resize(let grid) = $0 { grid } else { nil } } } }
    var isDisconnected: Bool { events.withLock { $0.contains { if case .disconnected = $0 { true } else { false } } } }
    var bytes: Data {
        events.withLock { $0.reduce(into: Data()) { if case .output(let data) = $1 { $0.append(data) } } }
    }
}

func eventually(
    _ what: Comment, isolation: isolated (any Actor)? = #isolation, sourceLocation: SourceLocation = #_sourceLocation,
    _ condition: () async throws -> Bool
) async throws {
    // This clock stops while the Mac sleeps: on waking, the others would be past the deadline in every test at once.
    let deadline = SuspendingClock.now + .seconds(30)
    while try await !condition() {
        guard SuspendingClock.now < deadline else {
            Issue.record(what, sourceLocation: sourceLocation)
            throw CancellationError()
        }
        try await Task.sleep(for: .milliseconds(2))
    }
}

/// Waits until something is right and stays so for a while. What is right may still change one moment later: macOS moves
/// a button that does not fit, or a program goes to its folder. So one look, or a fixed wait, does not tell.
func eventuallyStays(
    _ what: Comment, for duration: Duration = .milliseconds(100), isolation: isolated (any Actor)? = #isolation,
    sourceLocation: SourceLocation = #_sourceLocation, _ condition: () async throws -> Bool
) async throws {
    var rightSince: SuspendingClock.Instant?
    try await eventually(what, isolation: isolation, sourceLocation: sourceLocation) {
        guard try await condition() else {
            rightSince = nil
            return false
        }
        let now = SuspendingClock.now
        let since = rightSince ?? now
        rightSince = since
        return now - since >= duration
    }
}

/// Lets only a few tests of a suite run at once, the others wait before they start. Those of the app share the main
/// actor: with all of them at once, each turn of one took seconds, and the waits ran out.
struct AtOnce: SuiteTrait, TestTrait, TestScoping {
    private actor Places {
        private var free: Int
        private var waiting: [CheckedContinuation<Void, Never>] = []

        init(_ count: Int) { free = count }

        func take() async {
            guard free == 0 else { return free -= 1 }
            await withCheckedContinuation { waiting.append($0) }
        }

        /// A place goes straight to the test that waited the longest.
        func leave() { if waiting.isEmpty { free += 1 } else { waiting.removeFirst().resume() } }
    }

    private let places: Places
    /// Each test takes a place, not the suite.
    var isRecursive: Bool { true }

    init(_ count: Int) { places = Places(count) }

    func provideScope(
        for test: Test, testCase: Test.Case?, performing body: @concurrent @Sendable () async throws -> Void
    ) async throws {
        await places.take()
        let result: Result<Void, any Error>
        do { result = .success(try await body()) } catch { result = .failure(error) }
        await places.leave()
        try result.get()
    }
}

extension Trait where Self == AtOnce {
    static func atOnce(_ count: Int) -> Self { AtOnce(count) }
}

@Suite struct Requirements {
    /// Without `hc` the other tests are skipped. The pipeline must not take that for a success.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CI"] != nil, "only matters in the pipeline"))
    func thePipelineHasHerdrCore() { #expect(TestCore.hc != nil) }
}
