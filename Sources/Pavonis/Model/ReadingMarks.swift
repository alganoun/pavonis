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
    @ObservationIgnored private let store: FolderStore<Saved>

    init(folder: URL? = nil) {
        store = FolderStore(folder: folder)
    }

    static func folder(
        for endpoint: Endpoint, _ environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        FolderStore<Saved>.folder("Reviews", for: endpoint, environment)
    }

    /// Reads what was kept of a worktree, once. A missing or unreadable file is nothing read.
    func load(_ root: String) {
        guard marks[root] == nil else { return }
        let kept = store.read(root).flatMap { $0.folder == root ? $0.marks : nil } ?? [:]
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

    private func edit(_ root: String, _ change: (inout [String: Set<String>]) -> Void) {
        load(root)
        var new = marks[root] ?? [:]
        change(&new)
        guard new != marks[root] else { return }
        marks[root] = new
        store.write(Saved(folder: root, marks: new.mapValues { $0.sorted() }), of: root)
    }
}
