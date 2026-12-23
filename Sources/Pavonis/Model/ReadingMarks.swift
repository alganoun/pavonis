import CryptoKit
import Foundation
import Git
import HerdrCore
import Observation

/// What the user has read of the changes of each worktree. It is its only owner, so that two sessions in the same
/// folder agree, and keeps it in one file of this Mac for each worktree.
@MainActor
@Observable
final class ReadingMarks {
    enum Reading: Equatable {
        case toRead, read
        /// Another version of it was read, not this one.
        case toReadAgain
    }

    private struct Saved: Codable {
        /// The worktree, which the name of the file does not tell.
        var folder: String
        var marks: [String: [String]]
    }

    /// By the real path of a worktree, then by the path of a file: the fingerprints of all the versions that were read,
    /// so that going back to one does not ask to read it again.
    private var marks: [String: [String: Set<String>]] = [:]
    /// Nil to save nothing.
    @ObservationIgnored private let folder: URL?

    init(folder: URL? = nil) {
        self.folder = folder
    }

    /// One folder for each core, as for the last session shown. It follows `HOME`, as the core does.
    static func folder(
        for endpoint: Endpoint, _ environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        URL(filePath: Endpoint.home(environment))
            .appending(path: "Library/Application Support/Pavonis/Reviews/\(endpoint.session)")
    }

    /// Reads what was kept of a worktree, once. A missing or unreadable file is nothing read.
    func load(_ root: String) {
        guard marks[root] == nil else { return }
        let saved = file(of: root)
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
        let kept = saved.flatMap { $0.folder == root ? $0.marks : nil } ?? [:]
        marks[root] = kept.mapValues(Set.init)
    }

    func reading(of file: ChangedFile, in root: String) -> Reading {
        guard let read = marks[root]?[file.path] else { return .toRead }
        return read.contains(file.fingerprint) ? .read : .toReadAgain
    }

    func mark(_ path: String, _ fingerprint: String, in root: String) {
        edit(root) { $0[path, default: []].insert(fingerprint) }
    }

    /// Forgets every version of the file that was read.
    func unmark(_ path: String, in root: String) {
        edit(root) { $0[path] = nil }
    }

    /// A failure to save only costs the memory of what was read.
    private func edit(_ root: String, _ change: (inout [String: Set<String>]) -> Void) {
        load(root)
        var new = marks[root] ?? [:]
        change(&new)
        guard new != marks[root] else { return }
        marks[root] = new
        guard let folder, let file = file(of: root) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        try? encoder.encode(Saved(folder: root, marks: new.mapValues { $0.sorted() }))
            .write(to: file, options: .atomic)
    }

    private func file(of root: String) -> URL? {
        let name = SHA256.hash(data: Data(root.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder?.appending(path: "\(name).json")
    }
}
