import Foundation

// Which ticket a session is on. It says none rather than the wrong one.

/// What the user chose for one session. It is kept in a label of its terminal.
public enum TicketChoice: Equatable, Sendable {
    /// The branch of its folder says it.
    case byBranch
    /// The user removed it.
    case none
    /// The user chose it, in this project.
    case ticket(Int, in: GitLabProject)

    /// Nil and empty follow the branch. A text that cannot be read is a choice too: nothing is guessed in its place.
    public init(label: String?) {
        guard let label, !label.isEmpty else {
            self = .byBranch
            return
        }
        guard let match = label.wholeMatch(of: /([^\/]+)\/(.+)#([1-9][0-9]*)/), let number = Int(match.3),
            let project = try? GitLabProject(host: String(match.1), path: String(match.2))
        else {
            self = .none
            return
        }
        self = .ticket(number, in: project)
    }

    public var label: String {
        switch self {
        case .byBranch: ""
        case .none: "none"
        case .ticket(let number, let project): "\(project.host)/\(project.path)#\(number)"
        }
    }

    /// The number of the ticket of a session whose folder is on this branch, in the project of its space. A chosen one
    /// counts only in its own project, and the branch only when the repository comes from the project.
    public func number(branch: String?, origin: String?, project: GitLabProject) -> Int? {
        switch self {
        case .byBranch:
            guard let branch, let origin, project.isAt(remote: origin) else { return nil }
            return Self.number(inBranch: branch)
        case .none: return nil
        case .ticket(let number, let chosen): return chosen == project ? number : nil
        }
    }

    /// The number that a branch names, as in `feat/1842-refund` or `ticket/18`. Nil for what only looks like one, such
    /// as a date, a version or a release.
    public static func number(inBranch branch: String) -> Int? {
        var folders = branch.lowercased().split(separator: "/")
        guard let name = folders.popLast(), !folders.contains(where: { $0.hasPrefix("release") }),
            let match = name.wholeMatch(of: /([1-9][0-9]*)(-\p{L}.*)?/)
        else { return nil }
        // A number alone says little, unless its folder says what it is.
        let isNamed = ["ticket", "tickets", "issue", "issues"].contains(folders.last ?? "")
        return match.2 != nil || isNamed ? Int(match.1) : nil
    }
}

extension GitLabProject {
    /// Whether the address of a git remote leads to this project, by the web or by SSH.
    public func isAt(remote: String) -> Bool {
        let path: String
        if remote.contains("://") {
            guard let address = URLComponents(string: remote), address.host?.lowercased() == api.host else {
                return false
            }
            switch address.scheme?.lowercased() {
            case "https", "http": guard Self.port(of: address) == Self.port(of: api) else { return false }
            // Its port is that of another service.
            case "ssh": break
            default: return false
            }
            path = address.path
        } else {
            // `git@host:group/project.git`. A slash before the colon would make it a folder of this Mac.
            guard let match = remote.wholeMatch(of: /(?:[^@\/:]+@)?([^@\/:]+):(.+)/), match.1.lowercased() == api.host
            else { return false }
            path = String(match.2)
        }
        var name = path.trimmingCharacters(in: ["/"])
        if name.lowercased().hasSuffix(".git") { name.removeLast(4) }
        return name.trimmingCharacters(in: ["/"]).caseInsensitiveCompare(self.path) == .orderedSame
    }

    /// Nil for the one that the scheme has anyway.
    private static func port(of address: URLComponents) -> Int? {
        address.port == (address.scheme?.lowercased() == "http" ? 80 : 443) ? nil : address.port
    }
}
