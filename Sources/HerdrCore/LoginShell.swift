import Foundation
import Programs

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
        let result = try? await output(
            of: path, ["-l", "-i", "-c", command], start, folder: Endpoint.home(start), timeout: .seconds(5))
        guard let result, result.status == 0, let found = result.output.range(of: mark, options: .backwards)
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
