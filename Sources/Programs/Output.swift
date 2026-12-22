import Foundation

/// Runs a program to its end. Each output goes through a file: a program left behind by the command could keep a pipe
/// open for ever.
package func output(
    of program: String, _ arguments: [String], _ environment: [String: String], folder: String, timeout: Duration
) async throws -> (status: Int32, output: String, errors: String) {
    func temporary() throws -> (url: URL, handle: FileHandle) {
        let url = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString)")
        try Data().write(to: url)
        return (url, try FileHandle(forWritingTo: url))
    }
    func read(_ url: URL) throws -> String { String(decoding: try Data(contentsOf: url), as: UTF8.self) }
    let (output, errors) = (try temporary(), try temporary())
    defer {
        for file in [output.url, errors.url] { try? FileManager.default.removeItem(at: file) }
    }
    let process = Process()
    process.executableURL = URL(filePath: program)
    process.arguments = arguments
    process.environment = environment
    process.currentDirectoryURL = URL(filePath: folder)
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = output.handle
    process.standardError = errors.handle
    let ended = AsyncStream.makeStream(of: Never.self)
    process.terminationHandler = { _ in ended.continuation.finish() }
    try process.run()
    let pid = process.processIdentifier
    let limit = Task {
        try await Task.sleep(for: timeout)
        // An interactive shell ignores SIGTERM.
        kill(pid, SIGKILL)
    }
    // Not in this task, whose cancellation would end the wait before the process.
    await Task { for await _ in ended.stream {} }.value
    limit.cancel()
    return (process.terminationStatus, try read(output.url), try read(errors.url))
}
