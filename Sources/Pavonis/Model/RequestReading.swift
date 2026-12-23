import Foundation
import Git
import GitLab

/// What the page of a merge request shows. Without details nor a problem, it is being read.
struct RequestReading: Equatable {
    /// The last ones read, also when a newer reading failed.
    private(set) var details: MergeRequestDetails?
    /// Its files as git would say them. Nil when GitLab does not give them.
    private(set) var files: [ChangedFile]?
    /// All of them, one after the other.
    private(set) var diff: BranchReview.Diff?
    /// Those whose diff GitLab does not give, by their path.
    private(set) var leftOut: Set<String> = []
    var problem: GitLabProblem?

    init() {}

    /// Away from the main thread, as a diff can be long. The one of `old` stays while the files are the same.
    @concurrent init(_ details: MergeRequestDetails, after old: RequestReading) async {
        self = old
        problem = nil
        self.details = details
        guard details.files != old.details?.files else { return }
        files = details.files?.map(ChangedFile.init)
        leftOut = Set((details.files ?? []).filter(\.isLeftOut).map(\.newPath))
        diff = files.map {
            BranchReview.Diff(
                shown: .request(details.request.iid),
                text: DiffText($0, headers: true, leftOut: leftOut, others: "ouvre-les dans GitLab"))
        }
    }

    var isMoving: Bool { problem == nil && details?.isMoving == true }

    /// The merge request as GitLab just answered to a change, before the page is read again.
    mutating func take(_ request: MergeRequest) { details?.request = request }

    /// The lines that all the files gain and lose. Nil when one of them is not known.
    var counts: (added: Int, removed: Int)? {
        guard let files, !files.isEmpty, leftOut.isEmpty else { return nil }
        return (files.reduce(0) { $0 + ($1.added ?? 0) }, files.reduce(0) { $0 + ($1.removed ?? 0) })
    }

    /// The row of the diff where a file starts, or the last one, which says that the diff was cut before it.
    func row(of path: String) -> Int {
        guard let rows = diff?.text.rows else { return 0 }
        return rows.firstIndex { if case .file(let file) = $0.kind { file.path == path } else { false } }
            ?? max(rows.count - 1, 0)
    }
}

extension ChangedFile {
    init(_ file: RequestFile) {
        let status: FileStatuses.Status =
            if file.newFile { .added } else if file.deletedFile { .deleted } else if file.renamedFile { .renamed } else
            {
                .modified
            }
        let modes = file.modes.map { "old mode \($0.old)\nnew mode \($0.new)\n" } ?? ""
        self.init(
            path: file.newPath, oldPath: file.renamedFile ? file.oldPath : nil, status: status,
            patch: modes + file.diff)
    }
}

extension PipelineStatus {
    /// The jobs that say the most first, else in the order of the pipeline.
    static func sorted(_ jobs: [Job]) -> [Job] {
        allCases.flatMap { status in jobs.filter { $0.state == status } }
    }

    /// How many jobs there are of each kind that has some.
    static func counts(of jobs: [Job]) -> [(status: PipelineStatus, count: Int)] {
        allCases.compactMap { status in
            let count = jobs.count { $0.state == status }
            return count == 0 ? nil : (status, count)
        }
    }
}
