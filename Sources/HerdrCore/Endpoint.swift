import Foundation

/// Where a Herdr Core listens. The session name separates cores: `default` is the one Herdr uses.
public struct Endpoint: Equatable, Sendable {
    public var socketPath: String
    public var session: String

    /// The core of Pavonis, which it starts by itself.
    public static let ownSession = "pavonis"

    public init(socketPath: String, session: String) {
        self.socketPath = socketPath
        self.session = session
    }

    /// Follows `HOME` as Core does. `NSHomeDirectory` does not: it always gives the one of the account.
    public static func home(_ environment: [String: String]) -> String {
        environment["HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? NSHomeDirectory()
    }

    /// The core of Pavonis, unless `HC_SESSION` selects another one.
    public static func current(_ environment: [String: String] = ProcessInfo.processInfo.environment) -> Endpoint {
        named(environment["HC_SESSION"].flatMap { $0.isEmpty ? nil : $0 } ?? ownSession, environment)
    }

    public static func named(
        _ session: String, _ environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> Endpoint {
        let state =
            environment["XDG_STATE_HOME"].flatMap { $0.isEmpty ? nil : $0 }
            ?? home(environment) + "/.local/state"
        return Endpoint(socketPath: "\(state)/herdr-core/\(session)/\(session).sock", session: session)
    }
}
