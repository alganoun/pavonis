import Foundation
import Testing

@testable import HerdrCore

/// Installing and starting the core that comes with the app, with a script in place of the core and of the shell.
@Suite struct OwnCoreTests {
    /// A folder for one test, removed after it.
    static func withFolder(_ body: (URL) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try await body(folder)
    }

    static func script(_ text: String, at file: URL) throws {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\n\(text)\n".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
    }

    /// An app that brings this version of the core.
    static func core(_ version: String, in folder: URL, does: String = "", shell: String = "") throws -> OwnCore {
        let shipped = folder.appending(path: "app \(version)/Herdr Core.app")
        try script(does, at: shipped.appending(path: "Contents/MacOS/herdr-core"))
        try PropertyListEncoder().encode(["CFBundleShortVersionString": version])
            .write(to: shipped.appending(path: "Contents/Info.plist"))
        let shellFile = folder.appending(path: "shell")
        try script(shell, at: shellFile)
        return OwnCore(
            shipped: shipped, folder: folder.appending(path: "cores"), session: "demo",
            environment: ["PATH": "/usr/bin:/bin", "HC_SOCKET": "/another/core.sock"], shell: shellFile.path)
    }

    @Test func runsTheNewestCoreItHasAndKeepsTheOthers() async throws {
        try await Self.withFolder { folder in
            func installed(_ core: OwnCore) throws -> String? { OwnCore.version(of: try core.install()) }
            let old = try Self.core("0.1.9", in: folder)
            let new = try Self.core("0.1.10", in: folder)
            #expect(try installed(old) == "0.1.9")
            #expect(try installed(new) == "0.1.10")
            #expect(try installed(old) == "0.1.10")
            let versions = try FileManager.default.contentsOfDirectory(atPath: old.folder.path)
            #expect(versions.sorted() == ["0.1.10", "0.1.9"])
        }
    }

    @Test func onlyAnOlderCoreGivesWay() async throws {
        try await Self.withFolder { folder in
            let core = try Self.core("0.1.10", in: folder)
            #expect(core.replaces("0.1.9"))
            #expect(!core.replaces("0.1.10") && !core.replaces("0.2.0") && !core.replaces(nil))
        }
    }

    @Test func startsWithThePathOfTheUsersShell() async throws {
        try await Self.withFolder { folder in
            let seen = folder.appending(path: "seen")
            let core = try Self.core(
                "1.0.0", in: folder, does: #"echo "$@ $PATH $HC_SESSION ${HC_SOCKET-none}" > "\#(seen.path)""#,
                shell: "echo 'PATH=noise'; echo Welcome; PATH=/from/shell; export PATH; /usr/bin/env")
            try await core.start()
            let line = try String(contentsOf: seen, encoding: .utf8)
            #expect(line == "server status /from/shell demo none\n")
        }
    }

    @Test func startsWithoutAShellThatFails() async throws {
        try await Self.withFolder { folder in
            let seen = folder.appending(path: "seen")
            let core = try Self.core(
                "1.0.0", in: folder, does: #"echo "$PATH" > "\#(seen.path)""#, shell: "exit 1")
            try await core.start()
            #expect(try String(contentsOf: seen, encoding: .utf8) == "/usr/bin:/bin\n")
        }
    }

    @Test func saysWhatTheCoreSaysWhenItCannotStart() async throws {
        try await Self.withFolder { folder in
            let core = try Self.core(
                "1.0.0", in: folder, does: #"echo '{"error":{"kind":"usage","message":"too long"}}' >&2; exit 2"#)
            await #expect(throws: CoreError.cannotStart("too long")) { try await core.start() }
        }
    }
}
