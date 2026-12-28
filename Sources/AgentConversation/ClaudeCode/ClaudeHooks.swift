import Foundation

/// The hooks that have Claude Code write what it does in a journal, and what they change in its launch. They are
/// documented, add to those of the user, and change no file of theirs.
public enum ClaudeHooks {
    /// The variable that names the journal. Without it the hooks do nothing.
    public static let journalVariable = "PAVONIS_JOURNAL"

    /// One write for each line, so that hooks that run side by side never mix. It never fails, as a hook that does
    /// shows in the terminal.
    static let script =
        #"[[ -n $PAVONIS_JOURNAL ]] && { zmodload zsh/datetime zsh/system; at=$EPOCHREALTIME; said=$(</dev/stdin); syswrite "$at $said"$'\n' >> $PAVONIS_JOURNAL } 2>/dev/null; exit 0"#

    /// Takes a question to the page and waits for its answer, which it prints for Claude Code. The terminal shows the
    /// question meanwhile. Without Pavonis nothing listens, so it ends at once, and it ends with Pavonis too.
    static let holdScript =
        #"[[ -n $PAVONIS_JOURNAL ]] && { zmodload zsh/datetime zsh/system zsh/net/socket; at=$EPOCHREALTIME; said=$(</dev/stdin); zsocket ${PAVONIS_JOURNAL:h}/\#(QuestionDesk.socketName) && print -r -u $REPLY -- "$at ${PAVONIS_JOURNAL:t:r} $said" && while sysread -i $REPLY -o 1; do :; done } 2>/dev/null; exit 0"#

    /// How long a question can wait for the page, in seconds. After a day it is only in the terminal.
    static let longestHold = 86_400

    /// Not PreCompact nor PostCompact: theirs show in the terminal.
    static let events = [
        "SessionStart", "SessionEnd", "UserPromptSubmit", "MessageDisplay", "PreToolUse", "PostToolUse",
        "PostToolUseFailure", "PermissionRequest", "PermissionDenied", "SubagentStop", "Stop", "StopFailure",
        "Interrupt",
    ]

    /// What `--settings` reads.
    public static var settings: Data {
        var hooks: [String: Any] = [:]
        for event in events {
            var hook: [String: Any] = [
                "type": "command", "command": "/bin/zsh", "args": ["-fc", script], "timeout": 5,
            ]
            // The agent does not wait. It does at the end, so that it is written before the next session starts.
            if event != "SessionEnd" { hook["async"] = true }
            var all = [hook]
            if event == "PermissionRequest" {
                all.append([
                    "type": "command", "command": "/bin/zsh", "args": ["-fc", holdScript], "timeout": longestHold,
                ])
            }
            hooks[event] = [["hooks": all]]
        }
        // It cannot fail: only strings, numbers and booleans.
        return (try? JSONSerialization.data(withJSONObject: ["hooks": hooks], options: .sortedKeys)) ?? Data()
    }

    public static func runs(_ argv: [String]) -> Bool {
        argv.first.map { ["claude", "claude-code"].contains(($0 as NSString).lastPathComponent) } == true
    }

    /// `argv` with these settings. Nil for another program, and for one with settings of the user: only the last
    /// `--settings` counts, and theirs win.
    public static func arguments(_ argv: [String], settings path: String) -> [String]? {
        var argv = argv
        // One that is started again still has ours. What follows `--` is a message.
        let options = argv.prefix { $0 != "--" }
        if let ours = options.indices.dropLast().first(where: { argv[$0] == "--settings" && argv[$0 + 1] == path }) {
            argv.removeSubrange(ours...(ours + 1))
        }
        guard runs(argv),
            !argv.prefix(while: { $0 != "--" }).contains(where: { $0 == "--settings" || $0.hasPrefix("--settings=") })
        else { return nil }
        argv.insert(contentsOf: ["--settings", path], at: 1)
        return argv
    }
}
