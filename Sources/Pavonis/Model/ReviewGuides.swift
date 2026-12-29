import Foundation
import Git
import HerdrCore
import Observation

/// The guides of the changes of each worktree, and those being written. It is their only owner, as `ReadingMarks` is
/// of what was read.
@MainActor
@Observable
final class ReviewGuides {
    private struct Saved: Codable {
        /// The worktree, which the name of the file does not tell.
        var folder: String
        var guides: [String: [ReviewGuide]]
    }

    /// One version of a file of a worktree.
    private struct Version: Hashable {
        let root: String
        let path: String
        let fingerprint: String
    }

    /// By the real path of a worktree, then by the path of a file: one for each version and language that has one.
    private var guides: [String: [String: [ReviewGuide]]] = [:]
    private var writing: [Version: AgentProgram] = [:]
    private var problems: [Version: GuideProblem] = [:]
    @ObservationIgnored private let store: FolderStore<Saved>

    init(folder: URL? = nil) {
        store = FolderStore(folder: folder)
    }

    static func folder(
        for endpoint: Endpoint, _ environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        FolderStore<Saved>.folder("Guides", for: endpoint, environment)
    }

    /// Reads what was kept of a worktree, once.
    func load(_ root: String) {
        guard guides[root] == nil else { return }
        guides[root] = store.read(root).flatMap { $0.folder == root ? $0.guides : nil } ?? [:]
    }

    /// The guide of this very version of the file, in the language of the app.
    func guide(of file: ChangedFile, in root: String) -> ReviewGuide? {
        guides[root]?[file.path]?.first { $0.version == file.fingerprint && $0.language == AppLanguage.current }
    }

    /// Whether another version of it has one, and this one has none, in any language.
    func hasOther(than file: ChangedFile, in root: String) -> Bool {
        let kept = guides[root]?[file.path] ?? []
        return !kept.isEmpty && !kept.contains { $0.version == file.fingerprint }
    }

    /// Who writes the guide of this version now.
    func writer(of file: ChangedFile, in root: String) -> AgentProgram? { writing[version(file, root)] }

    /// What stopped the last try on this version.
    func problem(of file: ChangedFile, in root: String) -> GuideProblem? { problems[version(file, root)] }

    /// Has the guide of a version written, in place of the one it had. It goes on when the page is left.
    func write(
        _ request: GuideRequest, with agent: AgentProgram, in root: String,
        environment: @escaping @Sendable () async -> [String: String]
    ) {
        let version = version(request.file, root)
        guard writing[version] == nil else { return }
        (writing[version], problems[version]) = (agent, nil)
        Task {
            do {
                keep(
                    try await GuideWriter.write(request, with: agent, environment: await environment()),
                    of: version)
            } catch {
                problems[version] = error as? GuideProblem ?? .refused(error.localizedDescription)
            }
            writing[version] = nil
        }
    }

    private func keep(_ guide: ReviewGuide, of version: Version) {
        load(version.root)
        var new = guides[version.root] ?? [:]
        new[version.path] =
            (new[version.path] ?? []).filter { $0.version != guide.version || $0.language != guide.language } + [guide]
        guides[version.root] = new
        store.write(Saved(folder: version.root, guides: new), of: version.root)
    }

    private func version(_ file: ChangedFile, _ root: String) -> Version {
        Version(root: root, path: file.path, fingerprint: file.fingerprint)
    }
}
