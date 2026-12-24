import Foundation
import Synchronization

/// What Pavonis keeps of GitLab on this Mac: the project of each space, what the user chose to see in it, and the last
/// tickets read. Never a token.
/// Only the user can open the folder, as the tickets of a private project are in it.
public struct GitLabFiles: Sendable {
    private static let lock = Mutex(())
    private let folder: URL

    public init(folder: URL) { self.folder = folder }

    private var settingsFile: URL { folder.appending(path: "projects.json") }

    private var viewsFile: URL { folder.appending(path: "views.json") }

    private var marksFile: URL { folder.appending(path: "inbox.json") }

    /// The id of a space comes from a document that other programs can write: it must not lead out of the folder.
    private func ticketsFile(of space: String) -> URL {
        let name = space.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(["-"])) ?? "space"
        return folder.appending(component: "tickets").appending(component: name + ".json")
    }

    /// By the id of the space. Empty when nothing was set, or when the file cannot be read.
    public func settings() -> [String: ProjectSettings] { bySpace(settingsFile) }

    /// Changes only one space. Nil removes it.
    public func save(_ settings: ProjectSettings?, of space: String) throws {
        try change(space, to: settings, in: settingsFile)
    }

    /// By the id of the space, as `settings`.
    public func views() -> [String: TicketView] { bySpace(viewsFile) }

    public func save(view: TicketView?, of space: String) throws { try change(space, to: view, in: viewsFile) }

    /// By the id of the space, then of an entry of its inbox: whether the user read it.
    public func inboxMarks() -> [String: [String: Bool]] { bySpace(marksFile) }

    public func save(inboxMarks: [String: Bool]?, of space: String) throws {
        try change(space, to: inboxMarks, in: marksFile)
    }

    /// Nil when they were never read, or are those of another project.
    public func tickets(of space: String, in project: GitLabProject) -> Tickets? {
        guard let data = try? Data(contentsOf: ticketsFile(of: space)),
            let tickets = try? GitLabJSON.decoder().decode(Tickets.self, from: data), tickets.project == project
        else { return nil }
        return tickets
    }

    public func save(_ tickets: Tickets, of space: String) throws {
        try write(GitLabJSON.encoder().encode(tickets), to: ticketsFile(of: space))
    }

    public func removeTickets(of space: String) { try? FileManager.default.removeItem(at: ticketsFile(of: space)) }

    private func bySpace<V: Decodable>(_ file: URL) -> [String: V] {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: V].self, from: $0) } ?? [:]
    }

    private func change<V: Codable & Equatable>(_ space: String, to value: V?, in file: URL) throws {
        try Self.lock.withLock { _ in
            var all: [String: V] = bySpace(file)
            guard all[space] != value else { return }
            all[space] = value
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try write(encoder.encode(all), to: file)
        }
    }

    private func write(_ data: Data, to file: URL) throws {
        let privately: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: privately)
        try data.write(to: file, options: .atomic)
    }
}
