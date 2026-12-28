import Foundation

/// How OpenCode is started so that Pavonis reads it: with a plugin of its terminal, for this launch only. Its settings
/// and its server stay as they are.
public enum OpenCodeLaunch {
    /// The documented variable with settings that are added to those of the user.
    public static let settingsVariable = "OPENCODE_CLI_CONFIG_CONTENT"

    /// Its folder is named in the settings, and has it as `tui.js`.
    public static var plugin: Data { Data(PackageResources.tui_js) }

    /// The commands of OpenCode, which show no conversation.
    private static let commands: Set<String> = [
        "acp", "api", "auth", "debug", "machine", "mcp", "mini", "models", "pair", "plugin", "reload", "run", "serve",
        "service", "session", "stats", "uninstall", "update", "upgrade",
    ]

    /// The settings that load `plugin`. Nil for another program, for another command of OpenCode than its terminal, and
    /// for a user who has plugins of their own there: a list takes the place of theirs, and theirs win.
    public static func settings(
        _ argv: [String], _ environment: [String: String], plugin: String
    ) -> String? {
        guard ConversationProgram(argv) == .openCode, environment[settingsVariable] == nil,
            !argv.dropFirst().contains(where: {
                commands.contains($0) || ["--help", "-h", "--version", "-v"].contains($0)
            }
            ), !hasPlugins(environment)
        else { return nil }
        return (try? JSONSerialization.data(withJSONObject: ["plugins": [plugin]], options: .withoutEscapingSlashes))
            .map { String(decoding: $0, as: UTF8.self) }
    }

    private static func hasPlugins(_ environment: [String: String]) -> Bool {
        let home = environment["HOME"] ?? NSHomeDirectory()
        let settings = environment["XDG_CONFIG_HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? home + "/.config"
        guard let data = FileManager.default.contents(atPath: settings + "/opencode/cli.json") else { return false }
        // Comments are allowed there. What cannot be read may have some.
        guard
            let read = try? JSONSerialization.jsonObject(with: data, options: .json5Allowed) as? [String: Any]
        else { return true }
        return (read["plugins"] as? [Any])?.isEmpty == false
    }
}
