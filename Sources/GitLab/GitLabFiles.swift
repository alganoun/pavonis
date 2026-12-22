import Foundation
import Synchronization

/// What Pavonis keeps of GitLab on this Mac: the project of each space, and the last tickets read. Never a token.
/// Only the user can open the folder, as the tickets of a private project are in it.
public struct GitLabFiles: Sendable {
    private static let settingsLock = Mutex(())
    private let folder: URL

    public init(folder: URL) { self.folder = folder }

    private var settingsFile: URL { folder.appending(path: "projects.json") }

    /// The id of a space comes from a document that other programs can write: it must not lead out of the folder.
    private func ticketsFile(of space: String) -> URL {
        let name = space.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(["-"])) ?? "space"
        return folder.appending(component: "tickets").appending(component: name + ".json")
    }

    /// By the id of the space. Empty when nothing was set, or when the file cannot be read.
    public func settings() -> [String: ProjectSettings] {
        (try? Data(contentsOf: settingsFile)).flatMap {
            try? JSONDecoder().decode([String: ProjectSettings].self, from: $0)
        } ?? [:]
    }

    /// Changes only one space. Nil removes it.
    public func save(_ settings: ProjectSettings?, of space: String) throws {
        try Self.settingsLock.withLock { _ in
            var all = self.settings()
            guard all[space] != settings else { return }
            all[space] = settings
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try write(encoder.encode(all), to: settingsFile)
        }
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

    private func write(_ data: Data, to file: URL) throws {
        let privately: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: privately)
        try data.write(to: file, options: .atomic)
    }
}
