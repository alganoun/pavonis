import Foundation

/// How Codex is started so that Pavonis reads it: on a server of its own, that ends with its terminal.
public enum CodexLaunch {
    /// The variable that names the socket of the server.
    public static let socketVariable = "PAVONIS_CODEX"

    public static var script: Data { Data(PackageResources.codex) }

    /// What does not work on another server, or is not read there: the command then stays as the user wrote it.
    private static let others: Set<String> = [
        "--add-dir", "--cloud", "--env", "--help", "--local-provider", "--oss", "--profile", "--remote",
        "--strict-config", "--version", "--worktree", "-V", "-h", "-p",
    ]

    /// The commands of Codex that open no conversation, as they can come after options.
    private static let commands: Set<String> = [
        "agents", "app", "app-server", "archive", "completion", "debug", "delete", "doctor", "e", "exec",
        "exec-server", "features", "help", "login", "logout", "mcp", "migrate-nfs-db", "migrate-rollouts", "plugin",
        "queue", "remote-control", "review", "sandbox", "unarchive", "update",
    ]

    /// `argv` run by `script`. Nil for another program, for another command of Codex than its conversation, and for
    /// options that need another server.
    public static func arguments(_ argv: [String], script: String) -> [String]? {
        guard ConversationProgram(argv) == .codex else { return nil }
        let options = argv.dropFirst().prefix { $0 != "--" }
        guard !options.contains(where: { others.contains(String($0.prefix { $0 != "=" })) || commands.contains($0) })
        else { return nil }
        // Alone, a first word that has no space is a command that is newer than this list.
        if let first = options.first, !first.hasPrefix("-"), !first.contains(" "), !["resume", "fork"].contains(first) {
            return nil
        }
        // This server is private already, which is what it asks for.
        let kept = argv.enumerated().filter { $1 != "--no-daemon" || $0 > options.count }.map(\.element)
        return [script] + kept
    }

    /// The command without the script, as one that is started again has it.
    public static func original(_ argv: [String], script: String) -> [String] {
        argv.first == script ? Array(argv.dropFirst()) : argv
    }
}
