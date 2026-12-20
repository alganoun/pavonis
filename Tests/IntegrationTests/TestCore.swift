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
        if started { try core.start() }
        let result: Result<Void, any Error>
        do { result = .success(try await body(core)) } catch { result = .failure(error) }
        try core.stop()
        try? FileManager.default.removeItem(atPath: (core.endpoint.socketPath as NSString).deletingLastPathComponent)
        try result.get()
    }

    func start() throws { try hc("server", "start") }
    func stop() throws { try hc("server", "stop") }

    @discardableResult
    func hc(_ arguments: String...) throws -> String { try hc(arguments) }

    private func hc(_ arguments: [String]) throws -> String {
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

    /// Starts a shell script in a terminal and returns its address. A kept one comes back when the core restarts.
    func run(_ script: String, kept: Bool = false) throws -> String {
        struct Started: Decodable { var address: String }
        let json = try hc(["run", "--bg", "--json"] + (kept ? ["--keep"] : []) + ["--", "/bin/sh", "-c", script])
        return try JSONDecoder().decode(Started.self, from: Data(json.utf8)).address
    }

    /// The process of the core itself.
    func pid() throws -> Int {
        struct Status: Decodable { var pid: Int }
        return try JSONDecoder().decode(Status.self, from: Data(try hc("server", "status").utf8)).pid
    }

    /// Another one means another program, even at the same address.
    func pid(of address: String) async throws -> Int? {
        let (connection, _) = try await CoreConnection.connect(to: endpoint)
        defer { connection.disconnect() }
        return try await connection.listTerminals().first { $0.address == address }?.pid
    }

    /// Writes the spaces as Herdr does: one space per name, with its terminals side by side.
    func writeSpaces(_ spaces: [(name: String, terminals: [String])], version: Int = 0) async throws {
        struct Params: Encodable {
            struct Value: Encodable { var spaces: [Space] }
            struct Space: Encodable { var id: String, name: String, tabs: [Tab] }
            struct Tab: Encodable { var id: String, root: Node }
            struct Node: Encodable { var type: String, children: [Node]?, content: [String: String]? }
            var name = SpaceLayout.documentName
            var value: Value
            var version: Int
        }
        struct Written: Decodable {}
        let value = Params.Value(
            spaces: spaces.map { space in
                let blocks = space.terminals.map {
                    Params.Node(type: "block", children: nil, content: ["terminal": $0])
                }
                let root = Params.Node(type: "row", children: blocks, content: nil)
                return Params.Space(id: space.name, name: space.name, tabs: [Params.Tab(id: "tab", root: root)])
            })
        let (connection, _) = try await CoreConnection.connect(to: endpoint)
        defer { connection.disconnect() }
        _ = try await connection.call("doc.set", Params(value: value, version: version), as: Written.self)
    }
}

/// Collects what a stream sends, and lets a test wait for it.
final class Recorder: Sendable {
    private let events = Mutex<[StreamEvent]>([])
    var onEvent: @Sendable (StreamEvent) -> Void { { event in self.events.withLock { $0.append(event) } } }

    var text: String { String(decoding: bytes, as: UTF8.self) }
    var grids: [Grid] { events.withLock { $0.compactMap { if case .resize(let grid) = $0 { grid } else { nil } } } }
    var isClosed: Bool { events.withLock { $0.contains { if case .closed = $0 { true } else { false } } } }
    var bytes: Data {
        events.withLock { $0.reduce(into: Data()) { if case .output(let data) = $1 { $0.append(data) } } }
    }
}

func eventually(
    _ what: Comment, isolation: isolated (any Actor)? = #isolation, sourceLocation: SourceLocation = #_sourceLocation,
    _ condition: () async throws -> Bool
) async throws {
    let deadline = ContinuousClock.now + .seconds(30)
    while try await !condition() {
        guard ContinuousClock.now < deadline else {
            Issue.record(what, sourceLocation: sourceLocation)
            throw CancellationError()
        }
        try await Task.sleep(for: .milliseconds(2))
    }
}

@Suite struct Requirements {
    /// Without `hc` the other tests are skipped. The pipeline must not take that for a success.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CI"] != nil, "only matters in the pipeline"))
    func thePipelineHasHerdrCore() { #expect(TestCore.hc != nil) }
}
