import Foundation

/// Runs a program to its end. Each output goes through a file: a program left behind by the command could keep a pipe
/// open for ever.
package func output(
    of program: String, _ arguments: [String], _ environment: [String: String], input: String? = nil, folder: String,
    timeout: Duration
) async throws -> (status: Int32, output: String, errors: String) {
    let answer = try await bytes(
        of: program, arguments, environment, input: input, folder: folder, timeout: timeout)
    return (answer.status, String(decoding: answer.output, as: UTF8.self), answer.errors)
}

/// The same, with what the program says as it said it, mapped from its file and not copied: it can be long.
package func bytes(
    of program: String, _ arguments: [String], _ environment: [String: String], input: String? = nil, folder: String,
    timeout: Duration
) async throws -> (status: Int32, output: Data, errors: String) {
    func temporary(_ text: String = "") throws -> (url: URL, handle: FileHandle) {
        let url = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString)")
        try Data(text.utf8).write(to: url)
        return (url, try FileHandle(forWritingTo: url))
    }
    // The mapping stays good after the file is removed.
    func read(_ url: URL) throws -> Data { try Data(contentsOf: url, options: .alwaysMapped) }
    let (output, errors) = (try temporary(), try temporary())
    defer {
        for file in [output.url, errors.url] { try? FileManager.default.removeItem(at: file) }
    }
    // Removed once it is open: the program reads it to the end all the same.
    var given = FileHandle.nullDevice
    if let input {
        let file = try temporary(input)
        defer { try? FileManager.default.removeItem(at: file.url) }
        given = try FileHandle(forReadingFrom: file.url)
    }
    let process = Process()
    process.executableURL = URL(filePath: program)
    process.arguments = arguments
    process.environment = environment
    process.currentDirectoryURL = URL(filePath: folder)
    process.standardInput = given
    process.standardOutput = output.handle
    process.standardError = errors.handle
    let ended = AsyncStream.makeStream(of: Never.self)
    process.terminationHandler = { _ in ended.continuation.finish() }
    try process.run()
    let pid = process.processIdentifier
    let limit = Task {
        try await Task.sleep(for: timeout)
        // First what lets it stop the programs it started. An interactive shell ignores it.
        kill(pid, SIGTERM)
        try await Task.sleep(for: .seconds(1))
        kill(pid, SIGKILL)
    }
    // Not in this task, whose cancellation would end the wait before the process.
    await Task { for await _ in ended.stream {} }.value
    limit.cancel()
    let said = String(decoding: try read(errors.url), as: UTF8.self)
    return (process.terminationStatus, try read(output.url), said)
}
