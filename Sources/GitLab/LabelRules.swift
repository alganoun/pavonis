import Foundation

public enum TicketStatus: String, Codable, CaseIterable, Sendable { case backlog, inProgress, inReview, done }
public enum TicketPriority: String, Codable, CaseIterable, Sendable { case urgent, high, medium, low }
public enum TicketType: String, Codable, CaseIterable, Sendable { case bug, task }

/// What a label says of the tickets that have it.
public enum LabelMeaning: Hashable, Codable, Sendable {
    case status(TicketStatus), priority(TicketPriority), type(TicketType)
    /// The label names the part of the product that the ticket is about.
    case project
}

/// What the labels of one project mean, as its user said. A label without a meaning is a plain label.
public struct LabelRules: Equatable, Codable, Sendable {
    public var meanings: [String: LabelMeaning]

    public init(_ meanings: [String: LabelMeaning] = [:]) { self.meanings = meanings }

    /// A closed ticket is done and an open one without a status is in the backlog, whatever the project.
    /// Nil when its labels contradict each other.
    public func status(of issue: Issue) -> TicketStatus? {
        if issue.isClosed { return .done }
        let found = all(of: issue) { if case .status(let status) = $0 { status } else { nil } }
        return found.isEmpty ? .backlog : only(found)
    }

    /// Nil also when its labels contradict each other.
    public func priority(of issue: Issue) -> TicketPriority? {
        only(all(of: issue) { if case .priority(let priority) = $0 { priority } else { nil } })
    }

    /// Nil also when its labels contradict each other.
    public func type(of issue: Issue) -> TicketType? {
        only(all(of: issue) { if case .type(let type) = $0 { type } else { nil } })
    }

    /// The labels that name a project, without the scope that GitLab writes before `::`.
    public func projects(of issue: Issue) -> [String] {
        issue.labels.filter { meanings[$0] == .project }.map(Self.shortName)
    }

    /// Without the scope that GitLab writes before `::`.
    public static func shortName(_ label: String) -> String {
        label.range(of: "::", options: .backwards).map { String(label[$0.upperBound...]) } ?? label
    }

    private func all<V: Hashable>(of issue: Issue, _ value: (LabelMeaning) -> V?) -> Set<V> {
        Set(issue.labels.compactMap { meanings[$0].flatMap(value) })
    }

    private func only<V>(_ values: Set<V>) -> V? { values.count == 1 ? values.first : nil }
}

/// What the user set for the project of one space.
public struct ProjectSettings: Equatable, Codable, Sendable {
    public var project: GitLabProject
    public var labels: LabelRules
    /// The switch of the project. While it is off, there is no `GitLabWriter`.
    public var allowsWriting: Bool

    public init(project: GitLabProject, labels: LabelRules = LabelRules(), allowsWriting: Bool = false) {
        (self.project, self.labels, self.allowsWriting) = (project, labels, allowsWriting)
    }

    /// Projects kept before there was a switch must still be read, with the switch off.
    public init(from decoder: any Decoder) throws {
        let kept = try decoder.container(keyedBy: CodingKeys.self)
        project = try kept.decode(GitLabProject.self, forKey: .project)
        labels = try kept.decode(LabelRules.self, forKey: .labels)
        allowsWriting = try kept.decodeIfPresent(Bool.self, forKey: .allowsWriting) ?? false
    }
}
