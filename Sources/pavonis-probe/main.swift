// Reads a Herdr Core without changing anything: `swift run pavonis-probe [--session name] [terminal]`.
import Foundation
import HerdrCore

var arguments = Array(CommandLine.arguments.dropFirst())
var endpoint = Endpoint.current()
if let i = arguments.firstIndex(of: "--session"), arguments.indices.contains(i + 1) {
    endpoint = .named(arguments[i + 1])
    arguments.removeSubrange(i...(i + 1))
}

func milliseconds(_ duration: Duration) -> String { String(format: "%.2f ms", duration / .milliseconds(1)) }

do {
    let clock = ContinuousClock()
    let start = clock.now
    let (connection, hello) = try await CoreConnection.connect(to: endpoint)
    print("core \(hello.version ?? "?") session=\(endpoint.session), connected in \(milliseconds(clock.now - start))")

    let snapshot = try await connection.subscribe { _ in }
    let layout = try await connection.spaceLayout()
    let records = SessionState(snapshot).terminals
    print("\(records.count) terminals, \(layout.spaces.count) spaces, ready in \(milliseconds(clock.now - start))")
    for space in layout.spaces {
        print("- \(space.name.isEmpty ? "~" : space.name)")
        for address in space.terminals {
            let record = records[address]
            print("    \(address) \(record?.status?.state ?? "-") \(record.map { "\($0.cols)x\($0.rows)" } ?? "gone")")
        }
    }
    let orphans = layout.orphans(among: records.keys.sorted())
    if !orphans.isEmpty { print("outside spaces: \(orphans.joined(separator: " "))") }

    if let terminal = arguments.first {
        let attachStart = clock.now
        let (first, done) = AsyncStream.makeStream(of: String.self)
        let stream = try await connection.observe(terminal) { event in
            switch event {
            case .resize(let grid): done.yield("grid \(grid.cols)x\(grid.rows)")
            case .output(let data): done.yield("first paint \(data.count) bytes"); done.finish()
            case .closed(let reason): done.yield("closed \(reason ?? "")"); done.finish()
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
