import Foundation

// What GitLab says of one merge request besides what a list of them holds.

/// Where a pipeline or one of its jobs is.
public enum PipelineStatus: Equatable, Sendable, CaseIterable {
    /// The most telling first: a job higher in this list matters more to someone who wants to merge.
    case failed
    /// It failed, and the pipeline goes on without it.
    case tolerated
    case running, waiting, passed
    /// It starts only when someone asks.
    case manual
    case skipped, canceled

    /// The words of GitLab. One that is not known yet is not an end.
    init(_ word: String, canFail: Bool = false) {
        self =
            switch word {
            case "success": .passed
            case "failed": canFail ? .tolerated : .failed
            case "running", "canceling": .running
            case "manual": .manual
            case "skipped": .skipped
            case "canceled": .canceled
            default: .waiting
            }
    }

    /// Whether it changes by itself.
    public var isMoving: Bool { self == .running || self == .waiting }
}

public struct Pipeline: Decodable, Equatable, Sendable, Identifiable {
    public let id: Int
    /// That of the fork, for a merge request that comes from one.
    let projectId: Int
    let status: String
    /// In seconds. Nil until it ends.
    public let duration: Double?
    public let startedAt: Date?
    public let webUrl: URL

    public var state: PipelineStatus { PipelineStatus(status) }
}

public struct Job: Decodable, Equatable, Sendable, Identifiable {
    public let id: Int
    public let name: String
    public let stage: String
    let status: String
    let allowFailure: Bool?
    /// In seconds. Nil for one that has not started.
    public let duration: Double?
    public let webUrl: URL?

    public var state: PipelineStatus { PipelineStatus(status, canFail: allowFailure == true) }
}

public struct Approvals: Decodable, Equatable, Sendable {
    struct Approval: Decodable, Equatable, Sendable { let user: Person }

    let approvalsLeft: Int?
    let approvedBy: [Approval]?

    /// How many are still needed. A free plan asks for none.
    public var left: Int { approvalsLeft ?? 0 }
    public var people: [Person] { (approvedBy ?? []).map(\.user) }
}

/// A file that a merge request changes.
public struct RequestFile: Decodable, Equatable, Sendable, Identifiable {
    public let oldPath: String
    public let newPath: String
    let aMode: String?
    let bMode: String?
    public let newFile: Bool
    public let renamedFile: Bool
    public let deletedFile: Bool
    /// From its first "@@". Empty when the content is the same, and when it is left out.
    public let diff: String
    let collapsed: Bool?
    let tooLarge: Bool?

    public var id: String { "\(oldPath)\n\(newPath)" }
    /// GitLab does not give the diff of a file that is too big. Before 18.4 it does not say so: only a new name or a new
    /// mode then explains that there is none.
    public var isLeftOut: Bool {
        guard diff.isEmpty else { return false }
        guard collapsed != nil || tooLarge != nil else { return !renamedFile && modes == nil }
        return collapsed == true || tooLarge == true
    }
    /// The mode before and after, when it changes.
    public var modes: (old: String, new: String)? {
        guard let aMode, let bMode, aMode != bMode, !newFile, !deletedFile else { return nil }
        return (aMode, bMode)
    }
}

public struct MergeRequestDetails: Equatable, Sendable {
    /// As it is now, which can be newer than the list.
    public var request: MergeRequest
    /// The one of its last commit. Nil without any, and when this account cannot see it.
    public let pipeline: Pipeline?
    /// In the order of the pipeline. Nil, here and below, for what the project does not have or does not show.
    public let jobs: [Job]?
    public let approvals: Approvals?
    public let files: [RequestFile]?
    /// What the files are the difference of.
    let versions: Versions?
    /// Whether this account may merge it. Nil when GitLab does not say.
    let canMerge: Bool?

    /// What of it counts to merge it.
    public var sight: MergeSight { MergeSight(request: request, pipeline: pipeline, canMerge: canMerge) }

    struct Versions: Decodable, Equatable, Sendable {
        let baseSha: String?
        let headSha: String?
        let startSha: String?
    }

    /// Whether GitLab is still at work on it, so that another reading will say something else.
    public var isMoving: Bool {
        request.state == "opened" && (pipeline?.state.isMoving == true || request.readiness == .checking)
    }
}

extension MergeRequest {
    /// Whether GitLab would merge it, or the first thing that it says is missing.
    public enum Readiness: Equatable, Sendable {
        case ready, draft
        /// GitLab does not know yet.
        case checking
        case approval, changesRequested, discussions
        case pipelineRunning, pipelineNeeded
        case conflict, rebase
        /// A rule of the project that Pavonis has no words for.
        case blocked
    }

    /// Nil once it is merged or closed, and when GitLab did not say.
    public var readiness: Readiness? {
        guard state == "opened", let detailedMergeStatus else { return nil }
        return switch detailedMergeStatus {
        case "mergeable": .ready
        case "draft_status": .draft
        case "unchecked", "checking", "preparing", "approvals_syncing": .checking
        case "not_approved": .approval
        case "requested_changes": .changesRequested
        case "discussions_not_resolved": .discussions
        case "ci_still_running": .pipelineRunning
        case "ci_must_pass": .pipelineNeeded
        case "conflict": .conflict
        case "need_rebase": .rebase
        default: .blocked
        }
    }
}
