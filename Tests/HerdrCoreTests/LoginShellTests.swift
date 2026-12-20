import Foundation
import Testing

@testable import HerdrCore

/// What a program started without a shell gets from the user's shell, with a script in place of the shell.
@Suite struct LoginShellTests {
    /// As `zsh -l -i -c <command>` does, after files that print and export what they like.
    static func shell(_ files: String, in folder: URL) throws -> String {
        let file = folder.appending(path: "shell")
        try OwnCoreTests.script(files + "\nexec /bin/sh -c \"$4\"", at: file)
        return file.path
    }

    @Test func givesWhatTheShellFilesSetAndNothingOfTheShellItself() async throws {
        try await OwnCoreTests.withFolder { folder in
            let shell = LoginShell(
                path: try Self.shell(
                    """
                    echo 'PATH=noise'; printf 'Welcome\\0'
                    export PATH=/from/zshrc API_KEY='two
                    lines' TERM_PROGRAM=Apple_Terminal
                    """, in: folder),
                from: ["HOME": folder.path])
            let variables = await shell.variables()
            #expect(variables["PATH"] == "/from/zshrc")
            #expect(variables["API_KEY"] == "two\nlines")
            #expect(variables["HOME"] == folder.path)
            for own in ["TERM_PROGRAM", "PWD", "SHLVL", "_"] { #expect(variables[own] == nil, "\(own)") }
        }
    }

    @Test func startsAsANewTerminalWindowWhateverOpenedTheApp() async throws {
        try await OwnCoreTests.withFolder { folder in
            let opener = [
                "HOME": folder.path, "LANG": "fr_FR.UTF-8", "CLAUDECODE": "1", "HC_TERMINAL_ID": "t4",
                "PATH": "/agent/bin:/usr/bin",
            ]
            let variables = await LoginShell(path: try Self.shell("", in: folder), from: opener).variables()
            #expect(variables["CLAUDECODE"] == nil && variables["HC_TERMINAL_ID"] == nil)
            #expect(variables["LANG"] == "fr_FR.UTF-8")
            #expect(variables["PATH"] == "/usr/bin:/bin:/usr/sbin:/sbin")
        }
    }

    @Test func givesNothingWhenTheShellFails() async throws {
        try await OwnCoreTests.withFolder { folder in
            let file = folder.appending(path: "shell")
            try OwnCoreTests.script("exit 1", at: file)
            #expect(await LoginShell(path: file.path, from: ["HOME": folder.path]).variables().isEmpty)
        }
    }
}
