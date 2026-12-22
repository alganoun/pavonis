import Foundation
import Programs

/// The Herdr Core that comes with the app: installs it, starts it and brings it up to date.
///
/// It runs from a copy outside the app. Programs outlive the app, and a core cannot start new ones once the
/// file it was started from has moved, as when the app is dragged to another folder.
public struct OwnCore: Sendable {
    /// `Herdr Core.app` inside the app. Only read.
    let shipped: URL
    /// Where the copies that run are, one folder for each version.
    let folder: URL
    let environment: [String: String]
    let shell: String

    public init(
        shipped: URL, folder: URL, endpoint: Endpoint,
        environment: [String: String] = ProcessInfo.processInfo.environment, shell: String = LoginShell.userShell
    ) {
        self.shipped = shipped
        self.folder = folder
        self.environment = Self.environment(for: endpoint, from: environment)
        self.shell = shell
    }

    /// Nil when the app comes without a core (`swift run`), or when `HC_SESSION` selects a core that is not ours
    /// to start or restart.
    public init?(in app: Bundle = .main, for endpoint: Endpoint) {
        let shipped = app.bundleURL.appending(path: "Contents/Helpers/Herdr Core.app")
        guard endpoint.session == Endpoint.ownSession, Self.version(of: shipped) != nil else { return nil }
        self.init(
            shipped: shipped,
            folder: URL(
                filePath: Endpoint.home(ProcessInfo.processInfo.environment)
                    + "/Library/Application Support/Pavonis/Herdr Core"),
            endpoint: endpoint)
    }

    /// Makes Core listen where we look for it, whatever the app was opened from.
    static func environment(for endpoint: Endpoint, from environment: [String: String]) -> [String: String] {
        var result = environment.filter { name, _ in
            // HC_: a terminal of another core. SSH_: Core would then live and die with the app.
            !name.hasPrefix("HC_") && name != "XDG_RUNTIME_DIR"
                && !["SSH_CONNECTION", "SSH_CLIENT", "SSH_TTY"].contains(name)
        }
        result["HC_SESSION"] = endpoint.session
        // A `socket` in Core's settings is for every session: ours would reach the core of Herdr. Only then, as
        // programs inherit this variable, and `HC_SESSION` no longer selects a core where it is set.
        let settings =
            environment["XDG_CONFIG_HOME"].flatMap { $0.isEmpty ? nil : $0 }
            ?? Endpoint.home(environment) + "/.config"
        let text = (try? String(contentsOfFile: settings + "/herdr-core/config.toml", encoding: .utf8)) ?? ""
        if text.split(whereSeparator: \.isNewline).contains(where: { line in
            line.split(separator: "=").first?.trimmingCharacters(in: .whitespaces) == "socket"
        }) {
            result["HC_SOCKET"] = endpoint.socketPath
        }
        return result
    }

    // MARK: Starting

    /// Starts the core if it is stopped. It then runs by itself, whatever happens to the app.
    public func start() async throws {
        let core = try install()
        var environment = environment
        // Core takes the environment of the login shell by itself. Many people set PATH for interactive shells
        // only (`.zshrc`), which Core does not read: it adds the folders it finds in ours.
        if let path = await shellPath() { environment["PATH"] = path }
        // Not `server start`, which would keep the poor environment of an app opened from the Finder.
        try await run(core, ["server", "status"], environment)
    }

    /// Whether a running core should give way to the one that comes with the app. A newer one stays.
    public func replaces(_ running: String?) -> Bool {
        guard let running, let shipped = Self.version(of: shipped) else { return false }
        return Self.isOlder(running, than: shipped)
    }

    /// Replaces the running core. Its programs keep running: other processes hold them.
    public func restart() async throws {
        try await run(try install(), ["server", "restart"], environment)
    }

    private func run(_ core: URL, _ arguments: [String], _ environment: [String: String]) async throws {
        let program = core.appending(path: "Contents/MacOS/herdr-core").path
        let result: (status: Int32, output: String, errors: String)
        do {
            // Longer than Core waits by itself for a login shell, then for the new core.
            result = try await output(
                of: program, arguments, environment, folder: Endpoint.home(environment), timeout: .seconds(40))
        } catch { throw CoreError.cannotStart(error.localizedDescription) }
        guard result.status != 0 else { return }
        struct Failure: Decodable {
            struct Info: Decodable { var message: String }
            var error: Info
        }
        // Core writes its refusals to the errors.
        let said = result.output + result.errors
        let message = try? JSONDecoder().decode(Failure.self, from: Data(said.utf8)).error.message
        throw CoreError.cannotStart(message ?? "exit code \(result.status) \(said.suffix(300))")
    }

    /// PATH as in a new terminal window. Nil when the shell fails or takes too long: Core still has its own way.
    private func shellPath() async -> String? {
        let result = try? await output(
            of: shell, ["-l", "-i", "-c", "/usr/bin/env"], environment, folder: Endpoint.home(environment),
            timeout: .seconds(5))
        // The last one: the user's files may print anything before.
        return result?.output.split(separator: "\n").last { $0.hasPrefix("PATH=") }.map { String($0.dropFirst(5)) }
    }

    // MARK: Installing

    /// Copies the shipped core unless it is there, and returns the newest one: what a newer core saved may not suit
    /// an older one. Nothing is replaced or removed, as a running core may still need its file.
    func install() throws -> URL {
        guard let version = Self.version(of: shipped) else {
            throw CoreError.cannotStart("\(shipped.path) is missing")
        }
        func app(_ version: String) -> URL { folder.appending(path: "\(version)/Herdr Core.app") }
        let files = FileManager.default
        do {
            if Self.version(of: app(version)) == nil {
                try files.createDirectory(at: folder, withIntermediateDirectories: true)
                // Moved in one step, so that a copy that stops halfway is never taken for a core.
                let copy = folder.appending(path: "copy-\(UUID().uuidString)")
                defer { try? files.removeItem(at: copy) }
                try files.createDirectory(at: copy, withIntermediateDirectories: false)
                try files.copyItem(at: shipped, to: copy.appending(path: "Herdr Core.app"))
                do {
                    try files.moveItem(at: copy, to: folder.appending(path: version))
                } catch  where Self.version(of: app(version)) != nil {
                    // Another Pavonis was faster.
                }
            }
            let usable = try files.contentsOfDirectory(atPath: folder.path).filter { Self.version(of: app($0)) == $0 }
            return app(usable.max { Self.isOlder($0, than: $1) } ?? version)
        } catch { throw CoreError.cannotStart(error.localizedDescription) }
    }

    /// Read from the file each time: `Bundle` remembers what it read first.
    static func version(of app: URL) -> String? {
        struct Info: Decodable { var CFBundleShortVersionString: String }
        guard let data = try? Data(contentsOf: app.appending(path: "Contents/Info.plist")) else { return nil }
        return try? PropertyListDecoder().decode(Info.self, from: data).CFBundleShortVersionString
    }

    static func isOlder(_ one: String, than other: String) -> Bool {
        one.compare(other, options: .numeric) == .orderedAscending
    }
}
