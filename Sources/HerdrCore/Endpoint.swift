import Foundation

/// Where a Herdr Core listens. The session name separates cores: `default` is the user's own.
public struct Endpoint: Equatable, Sendable {
    public var socketPath: String
    public var session: String

    public init(socketPath: String, session: String) {
        self.socketPath = socketPath
        self.session = session
    }

    /// Follows `HC_SESSION`, like the `hc` command.
    public static func current(_ environment: [String: String] = ProcessInfo.processInfo.environment) -> Endpoint {
        named(environment["HC_SESSION"].flatMap { $0.isEmpty ? nil : $0 } ?? "default", environment)
    }

    public static func named(
        _ session: String, _ environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> Endpoint {
        let state =
            environment["XDG_STATE_HOME"].flatMap { $0.isEmpty ? nil : $0 }
            ?? NSHomeDirectory() + "/.local/state"
        return Endpoint(socketPath: "\(state)/herdr-core/\(session)/\(session).sock", session: session)
    }
}
