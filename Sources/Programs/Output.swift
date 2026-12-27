import Foundation
import Synchronization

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
    let limit = end(process.processIdentifier, after: timeout)
    // Not in this task, whose cancellation would end the wait before the process.
    await Task { for await _ in ended.stream {} }.value
    limit.cancel()
    let said = String(decoding: try read(errors.url), as: UTF8.self)
    return (process.terminationStatus, try read(output.url), said)
}

/// Ends a program that takes too long. Cancel it once the program has ended.
private func end(
    _ pid: pid_t, after timeout: Duration, then: @escaping @Sendable () -> Void = {}
) -> Task<Void, any Error> {
    Task {
        try await Task.sleep(for: timeout)
        // First what lets it stop the programs it started. An interactive shell ignores it.
        kill(pid, SIGTERM)
        try await Task.sleep(for: .seconds(1))
        kill(pid, SIGKILL)
        then()
    }
}

/// Runs a program that answers line by line, such as a server on its standard input. Writes `input` and keeps it open,
/// as such a program can stop at its end without an answer, until a line of its output satisfies `isAnswer`. Then
/// closes it, waits for the program to end and returns that line. Nil when the program ends, or takes too long,
/// without one. `input` must be short: it is written before the program reads it.
package func answer(
    of program: String, _ arguments: [String], _ environment: [String: String], input: String, folder: String,
    timeout: Duration, where isAnswer: @escaping @Sendable (String) -> Bool
) async throws -> String? {
    let (given, said) = (Pipe(), Pipe())
    // A write to a program that has ended fails, instead of a signal that would end us.
    _ = fcntl(given.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
    let process = Process()
    process.executableURL = URL(filePath: program)
    process.arguments = arguments
    process.environment = environment
    process.currentDirectoryURL = URL(filePath: folder)
    process.standardInput = given
    process.standardOutput = said
    process.standardError = FileHandle.nullDevice
    let found = AsyncStream.makeStream(of: String.self)
    let rest = Mutex(Data())
    // Read to the end also after the answer, so that the program never waits for room to write.
    said.fileHandleForReading.readabilityHandler = { handle in
        let data = handle.availableData
        guard !data.isEmpty else {
            handle.readabilityHandler = nil
            found.continuation.finish()
            return
        }
        rest.withLock { rest in
            rest.append(data)
            while let end = rest.firstIndex(of: UInt8(ascii: "\n")) {
                let line = String(decoding: rest[..<end], as: UTF8.self)
                rest.removeSubrange(...end)
                if isAnswer(line) {
                    found.continuation.yield(line)
                    found.continuation.finish()
                }
            }
        }
    }
    defer { said.fileHandleForReading.readabilityHandler = nil }
    let ended = AsyncStream.makeStream(of: Never.self)
    process.terminationHandler = { _ in ended.continuation.finish() }
    try process.run()
    try? given.fileHandleForWriting.write(contentsOf: Data(input.utf8))
    // A program that it left behind can hold its output open: the limit also ends the wait.
    let limit = end(process.processIdentifier, after: timeout) { found.continuation.finish() }
    // Ends with the answer, without one, or when this task is cancelled.
    var answer: String?
    for await line in found.stream { answer = line }
    try? given.fileHandleForWriting.close()
    if Task.isCancelled { process.terminate() }
    // Not in this task, whose cancellation would end the wait before the process.
    await Task { for await _ in ended.stream {} }.value
    limit.cancel()
    try Task.checkCancellation()
    return answer
}
