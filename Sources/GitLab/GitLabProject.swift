import Foundation

/// A project on a GitLab server. One that exists has an address that can be asked.
public struct GitLabProject: Hashable, Sendable {
    /// With its port when it has one: `gitlab.com`, `gitlab.example:8443`.
    public let host: String
    /// With its groups: `group/subgroup/project`.
    public let path: String
    let api: URLComponents

    public enum Mistake: Error, Equatable {
        case host, path
        /// A token never travels without encryption, except to this Mac.
        case notEncrypted
    }

    /// Takes the host as people paste it, with `https://` or a last slash.
    public init(host: String, path: String) throws(Mistake) {
        var host = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let isPlain = host.hasPrefix("http://")
        for scheme in ["https://", "http://"] where host.hasPrefix(scheme) { host.removeFirst(scheme.count) }
        if host.hasSuffix("/") { host.removeLast() }
        guard var address = URLComponents(string: "https://" + host), let name = address.host, !name.isEmpty,
            address.path.isEmpty, address.user == nil, address.query == nil, address.fragment == nil
        else { throw .host }
        let isThisMac = ["localhost", "127.0.0.1"].contains(name)
        guard isThisMac || !isPlain else { throw .notEncrypted }
        if isThisMac { address.scheme = "http" }

        let path = path.trimmingCharacters(in: .whitespacesAndNewlines.union(["/"]))
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count > 1, !parts.contains(where: \.isEmpty), !path.contains(where: \.isWhitespace) else {
            throw .path
        }
        (self.host, self.path, api) = (host, path, address)
    }
}

extension GitLabProject: Codable {
    private enum CodingKeys: CodingKey { case host, path }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            host: container.decode(String.self, forKey: .host), path: container.decode(String.self, forKey: .path))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(host, forKey: .host)
        try container.encode(path, forKey: .path)
    }
}

/// The secret that opens a server, a GitLab or the one of Cursor. It cannot be encoded, and printing it shows no part of it.
public struct GitLabToken: Equatable, Sendable, CustomStringConvertible, CustomReflectable {
    let secret: String

    /// Nil for a text that cannot be a token.
    public init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.utf8.allSatisfy({ (0x21...0x7E).contains($0) }) else { return nil }
        secret = text
    }

    /// Puts it in a request for a server that is not GitLab.
    public func authorize(_ request: inout URLRequest) {
        request.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
    }

    public var description: String { "(token)" }
    public var customMirror: Mirror { Mirror(self, children: []) }
}
