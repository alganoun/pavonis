// Reads a Herdr Core without changing anything: `swift run pavonis-probe [--session name] [terminal]`.
// With `--cloud`, it prints the cloud agents of the settings of that session, and connects to no core.
import Foundation
import HerdrCore

var arguments = Array(CommandLine.arguments.dropFirst())
var endpoint = Endpoint.current()
if let i = arguments.firstIndex(of: "--session"), arguments.indices.contains(i + 1) {
    endpoint = .named(arguments[i + 1])
    arguments.removeSubrange(i...(i + 1))
}

if arguments.contains("--cloud") { exit(await printCloudAgents(session: endpoint.session)) }

func milliseconds(_ duration: Duration) -> String { String(format: "%.2f ms", duration / .milliseconds(1)) }

do {
    let clock = ContinuousClock()
    let start = clock.now
    let (connection, hello) = try await CoreConnection.connect(to: endpoint)
    print("core \(hello.version ?? "?") session=\(endpoint.session), connected in \(milliseconds(clock.now - start))")

    let snapshot = try await connection.subscribe { _ in }
    let list = try await connection.spaces().list
    let records = SessionState(snapshot).terminals
    print("\(records.count) terminals, \(list.spaces.count) spaces, ready in \(milliseconds(clock.now - start))")
    for section in list.sections(of: records.values) {
        print("- \(section.space.map { "\($0.name)  id \($0.id)  \($0.folder)" } ?? "Hors espace")")
        for address in section.sessions {
            let record = records[address]
            print("    \(address) \(record?.status?.state ?? "-") \(record.map { "\($0.cols)x\($0.rows)" } ?? "gone")")
        }
    }

    if let terminal = arguments.first {
        let attachStart = clock.now
        let (first, done) = AsyncStream.makeStream(of: String.self)
        let stream = try await connection.observe(terminal) { event in
            switch event {
            case .resize(let grid): done.yield("grid \(grid.cols)x\(grid.rows)")
            case .output(let data): done.yield("first paint \(data.count) bytes"); done.finish()
            case .closed(let reason): done.yield("closed \(reason ?? "")"); done.finish()
            case .disconnected: done.yield("disconnected"); done.finish()
            }
        }
        for await line in first { print("\(terminal): \(line) after \(milliseconds(clock.now - attachStart))") }
        stream.close()
    }
    connection.disconnect()
} catch {
    FileHandle.standardError.write(Data("pavonis-probe: \(error.localizedDescription)\n".utf8))
    exit(1)
}
