import CryptoKit
import Foundation
import HerdrCore

/// Keeps one small file of this Mac for each worktree, by its real path.
struct FolderStore<Value: Codable> {
    /// Nil to save nothing.
    let folder: URL?

    /// One folder for each core, as for the last session shown. It follows `HOME`, as the core does.
    static func folder(
        _ name: String, for endpoint: Endpoint,
        _ environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        URL(filePath: Endpoint.home(environment))
            .appending(path: "Library/Application Support/Pavonis/\(name)/\(endpoint.session)")
    }

    /// Nil for a missing or unreadable file.
    func read(_ root: String) -> Value? {
        file(of: root)
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }

    /// A failure to save only costs the memory of it.
    func write(_ value: Value, of root: String) {
        guard let folder, let file = file(of: root) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        try? encoder.encode(value).write(to: file, options: .atomic)
    }

    private func file(of root: String) -> URL? {
        folder?.appending(path: "\(SHA256.hash(data: Data(root.utf8)).hex).json")
    }
}

extension SHA256Digest {
    var hex: String { map { String(format: "%02x", $0) }.joined() }
}
