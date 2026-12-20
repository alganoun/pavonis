import Foundation

/// The user's shell, asked for what a new terminal window of theirs holds.
public struct LoginShell: Sendable {
    public let path: String
    /// What the shell starts from, as macOS gives it to a terminal window: nothing of the terminal or the app that
    /// opened Pavonis, such as a parent agent's variables.
    let start: [String: String]

    public init(path: String = Self.userShell, from environment: [String: String] = ProcessInfo.processInfo.environment)
    {
        self.path = path
        let kept = ["HOME", "USER", "LOGNAME", "SHELL", "TMPDIR", "LANG", "SSH_AUTH_SOCK", "__CF_USER_TEXT_ENCODING"]
        start =
            environment.filter { name, _ in kept.contains(name) || name.hasPrefix("LC_") }
            .merging(["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]) { $1 }
    }

    /// The shell of the user's account.
    public static var userShell: String {
        getpwuid(getuid()).flatMap { $0.pointee.pw_shell }.map { String(cString: $0) } ?? "/bin/zsh"
    }

    /// What the shell sets for itself and for its own terminal. Core gives a program its own.
    static let shellsOwn: Set = [
        "PWD", "OLDPWD", "SHLVL", "_", "TERM", "TERM_PROGRAM", "TERM_PROGRAM_VERSION", "COLORTERM",
    ]

    /// The variables of a login and interactive shell, `.zshrc` included, for a program started without a shell.
    /// Empty when the shell fails or takes too long.
    public func variables() async -> [String: String] {
        // The user's files may print anything before: what we want comes after the mark.
        let mark = "\u{0}pavonis-environment\u{0}"
        let command = #"printf '\0pavonis-environment\0'; exec /usr/bin/env -0"#
        guard let result = try? await output(of: path, ["-l", "-i", "-c", command], start, timeout: .seconds(5)),
            result.status == 0, let found = result.output.range(of: mark, options: .backwards)
        else { return [:] }
        var variables: [String: String] = [:]
        for entry in result.output[found.upperBound...].split(separator: "\u{0}") {
            guard let equal = entry.firstIndex(of: "="), equal != entry.startIndex else { continue }
            let name = String(entry[..<equal])
            if !Self.shellsOwn.contains(name) { variables[name] = String(entry[entry.index(after: equal)...]) }
        }
        return variables
    }
}

/// The output goes through a file: a program left behind by the command could keep a pipe open for ever.
func output(
    of program: String, _ arguments: [String], _ environment: [String: String], timeout: Duration
) async throws -> (status: Int32, output: String) {
    let file = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString)")
    try Data().write(to: file)
    defer { try? FileManager.default.removeItem(at: file) }
    let output = try FileHandle(forWritingTo: file)
    let process = Process()
    process.executableURL = URL(filePath: program)
    process.arguments = arguments
    process.environment = environment
    process.currentDirectoryURL = URL(filePath: Endpoint.home(environment))
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = output
    process.standardError = output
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
    return (process.terminationStatus, String(decoding: try Data(contentsOf: file), as: UTF8.self))
}
