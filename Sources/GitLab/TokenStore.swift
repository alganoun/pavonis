import Foundation
import Security

/// Where the tokens are, one for each host.
public protocol TokenStore: Sendable {
    func token(for host: String) throws(GitLabProblem) -> GitLabToken?
    /// Without reading the token, so that macOS asks nothing.
    func hasToken(for host: String) -> Bool
    func save(_ token: GitLabToken, for host: String) throws(GitLabProblem)
    func remove(for host: String) throws(GitLabProblem)
}

/// The login Keychain of this Mac, never synchronized. A call can wait for the user, as macOS may ask them: never make
/// one on the main thread.
public struct KeychainTokens: TokenStore {
    private let service: String
    /// How the Keychain app shows its items.
    private let name: String

    public init(service: String = "dev.pavonis.gitlab", name: String = "GitLab") {
        (self.service, self.name) = (service, name)
    }

    private func item(_ host: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: host]
    }

    public func token(for host: String) throws(GitLabProblem) -> GitLabToken? {
        var query = item(host)
        query[kSecReturnData] = true
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        if status == errSecItemNotFound { return nil }
        try check(status)
        return (found as? Data).flatMap { GitLabToken(String(decoding: $0, as: UTF8.self)) }
    }

    public func hasToken(for host: String) -> Bool {
        SecItemCopyMatching(item(host) as CFDictionary, nil) == errSecSuccess
    }

    /// Changes the item rather than replace it: macOS lets another build of Pavonis change it, but not delete it.
    public func save(_ token: GitLabToken, for host: String) throws(GitLabProblem) {
        let secret = [kSecValueData: Data(token.secret.utf8)] as [CFString: Any]
        var status = SecItemUpdate(item(host) as CFDictionary, secret as CFDictionary)
        if status == errSecItemNotFound {
            let new = item(host).merging(secret) { $1 }.merging([kSecAttrLabel: "Pavonis · \(name) · \(host)"]) { $1 }
            status = SecItemAdd(new as CFDictionary, nil)
        }
        try check(status)
    }

    public func remove(for host: String) throws(GitLabProblem) {
        let status = SecItemDelete(item(host) as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    private func check(_ status: OSStatus) throws(GitLabProblem) {
        if status != errSecSuccess { throw .keychain(status) }
    }
}
