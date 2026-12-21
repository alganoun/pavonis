import Foundation
import HerdrCore

/// What was on screen last, kept in a file of this Mac. The spaces themselves are in the core, for every window.
struct LastShown: Codable, Equatable {
    struct Session: Codable, Equatable {
        var address: String
        /// Another one means another session: a core whose files were deleted counts from `t1` again.
        var created: Int?

        init(_ record: TerminalRecord) { (address, created) = (record.address, record.created_ms) }
    }

    /// The id of a section, like the keys of `sessions`.
    var section: String?
    var sessions: [String: Session] = [:]

    /// One file for each core. It follows `HOME`, as the core does.
    static func file(
        for endpoint: Endpoint, _ environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        URL(filePath: Endpoint.home(environment))
            .appending(path: "Library/Application Support/Pavonis/Last shown/\(endpoint.session).json")
    }

    /// Nothing is remembered when the file is missing or cannot be read.
    init(file: URL?) {
        guard let file, let data = try? Data(contentsOf: file),
            let saved = try? JSONDecoder().decode(Self.self, from: data)
        else { return }
        self = saved
    }

    /// A failure only costs the memory of the last session.
    func save(to file: URL) {
        let folder = file.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(self).write(to: file, options: .atomic)
    }
}
