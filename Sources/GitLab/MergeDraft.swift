import Foundation

// What it takes to merge a merge request: what the user saw of it, what the project says, and what the user chose.

/// A merge request as a person sees it before merging it.
public struct MergeSight: Equatable, Sendable {
    public let request: MergeRequest
    public let pipeline: Pipeline?
    /// Whether this account may merge it. Nil when GitLab does not say.
    public let canMerge: Bool?

    /// GitLab says that it is ready, and its last commit is known, so that only this one can be merged.
    public var isMergeable: Bool { request.readiness == .ready && request.sha != nil && canMerge != false }
}

/// What the project says of how its merge requests are merged.
public struct MergeRules: Decodable, Equatable, Sendable {
    public enum Squash: Equatable, Sendable {
        case never, always
        /// The one who merges chooses.
        case free
    }

    var pathWithNamespace: String?
    var mergeMethod: String?
    var squashOption: String?
    var mergeCommitTemplate: String?
    var squashCommitTemplate: String?

    /// Only a fast-forward project makes none.
    public var makesMergeCommit: Bool { mergeMethod != "ff" }

    public var squash: Squash {
        switch squashOption {
        case "never": .never
        case "always": .always
        default: .free
        }
    }

    /// Whether GitLab writes the message from a model of the project. Pavonis does not fill such a model.
    public var hasMergeTemplate: Bool { mergeCommitTemplate?.isEmpty == false }
    public var hasSquashTemplate: Bool { squashCommitTemplate?.isEmpty == false }
}

/// What changed in a merge request that makes what the user saw of it wrong. A comment, the date of the last change and
/// how long the pipeline took do not count.
public enum MergeDifference: Equatable, Sendable {
    case state, commits, source, target, title, description, readiness, canMerge, pipeline

    public static func between(_ old: MergeSight, _ new: MergeSight) -> [MergeDifference] {
        let (one, other) = (old.request, new.request)
        let changes: [(MergeDifference, Bool)] = [
            (.state, one.state != other.state),
            (.commits, one.sha != other.sha),
            (.source, one.sourceBranch != other.sourceBranch),
            (.target, one.targetBranch != other.targetBranch),
            (.title, one.title != other.title),
            (.description, (one.description ?? "") != (other.description ?? "")),
            (.readiness, one.readiness != other.readiness || (one.draft == true) != (other.draft == true)),
            (.canMerge, old.canMerge != new.canMerge),
            (.pipeline, old.pipeline?.state != new.pipeline?.state),
        ]
        return changes.filter(\.1).map(\.0)
    }
}

/// A merge that the user prepares. Nothing of it is in GitLab before `GitLabWriter.merge`.
public struct MergeDraft: Equatable, Sendable {
    /// The merge request as the user sees it.
    public private(set) var base: MergeSight
    public let rules: MergeRules
    /// Of the merge commit. An empty one is written by GitLab.
    public var message: String
    /// Of the commit that holds all of them, when they are squashed.
    public var squashMessage: String
    private var choosesSquash: Bool
    public var removesSource: Bool

    /// The choice of the user, unless the project makes it.
    public var squashes: Bool {
        get {
            switch rules.squash {
            case .never: false
            case .always: true
            case .free: choosesSquash
            }
        }
        set { choosesSquash = newValue }
    }

    public init(_ sight: MergeSight, rules: MergeRules) {
        (base, self.rules) = (sight, rules)
        message = Self.message(of: sight.request, rules)
        squashMessage = rules.hasSquashTemplate ? "" : sight.request.title
        choosesSquash = sight.request.squashOnMerge ?? sight.request.squash ?? false
        removesSource =
            sight.request.shouldRemoveSourceBranch == true || sight.request.forceRemoveSourceBranch == true
    }

    /// What GitLab writes for a project without a model of its own.
    private static func message(of request: MergeRequest, _ rules: MergeRules) -> String {
        guard !rules.hasMergeTemplate else { return "" }
        let reference = "\(rules.pathWithNamespace ?? "")!\(request.iid)"
        return "Merge branch '\(request.sourceBranch)' into '\(request.targetBranch)'\n\n\(request.title)\n\n"
            + "See merge request \(reference)"
    }

    /// The same draft on the merge request as it is now. What the user did not touch follows it, the rest stays.
    public func rebased(on sight: MergeSight) -> MergeDraft {
        let untouched = MergeDraft(base, rules: rules)
        var draft = MergeDraft(sight, rules: rules)
        if message != untouched.message { draft.message = message }
        if squashMessage != untouched.squashMessage { draft.squashMessage = squashMessage }
        if choosesSquash != untouched.choosesSquash { draft.choosesSquash = choosesSquash }
        if removesSource != untouched.removesSource { draft.removesSource = removesSource }
        return draft
    }

    /// For a new reading without a difference: the choices stay as they show.
    public func seeing(_ sight: MergeSight) -> MergeDraft {
        var draft = self
        draft.base = sight
        return draft
    }

    struct Acceptance: Encodable {
        var sha: String
        var squash: Bool
        var shouldRemoveSourceBranch: Bool
        var mergeCommitMessage: String?
        var squashCommitMessage: String?
    }

    /// What is sent: the commit and the choices that the user saw. Nil while the last commit is not known.
    var acceptance: Acceptance? {
        guard let sha = base.request.sha else { return nil }
        func written(_ text: String) -> String? {
            text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
        }
        return Acceptance(
            sha: sha, squash: squashes, shouldRemoveSourceBranch: removesSource,
            mergeCommitMessage: rules.makesMergeCommit ? written(message) : nil,
            squashCommitMessage: squashes ? written(squashMessage) : nil)
    }
}
