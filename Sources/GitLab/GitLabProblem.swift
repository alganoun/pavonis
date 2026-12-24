import Foundation

/// Why the tickets could not be read.
public enum GitLabProblem: Error, Equatable, Sendable {
    case noToken
    case tokenRefused
    /// The token is known, but may not read this.
    case notAllowed
    /// GitLab says the same of a project that this user may not see.
    case projectNotFound
    /// The server sends to another address, which never gets the token.
    case moved
    case noNetwork
    case unreachable
    /// The server cannot prove that it is the right one.
    case notTrusted
    /// Until when to wait, if the server says it.
    case tooManyRequests(until: Date?)
    case serverFailed(status: Int)
    /// Not what a GitLab answers.
    case notUnderstood
    /// The macOS error of the Keychain.
    case keychain(Int32)

    public init(_ error: URLError) {
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
            self = .noNetwork
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
            .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot, .clientCertificateRequired,
            .clientCertificateRejected, .appTransportSecurityRequiresSecureConnection:
            self = .notTrusted
        default: self = .unreachable
        }
    }

    /// Nil for an answer to read.
    public init?(_ response: HTTPURLResponse, now: Date) {
        switch response.statusCode {
        case 200..<300: return nil
        case 300..<400: self = .moved
        case 401: self = .tokenRefused
        case 403: self = .notAllowed
        case 404: self = .projectNotFound
        case 429:
            let wait = response.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
            let reset = response.value(forHTTPHeaderField: "RateLimit-Reset").flatMap(TimeInterval.init)
            self = .tooManyRequests(
                until: wait.map(now.addingTimeInterval) ?? reset.map(Date.init(timeIntervalSince1970:)))
        default: self = .serverFailed(status: response.statusCode)
        }
    }
}
