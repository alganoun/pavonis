import Foundation
import Git
import HerdrCore

/// Who needs the user, who works and who is done, in every space. Made from what the sidebar lists each time it is
/// asked for, so that there is nothing to keep up to date.
struct Activity {
    struct Agent: Identifiable {
        let item: SessionItem
        /// Nil for "Hors espace".
        let space: Space?
        var id: String { item.id }
    }

    /// What the button of a row does.
    enum Action {
        case watch, examine, resume

        var words: String {
            switch self {
            case .watch: ActivityTexts.watch
            case .examine: ActivityTexts.examine
            case .resume: ActivityTexts.resume
            }
        }
    }

    /// One of the groups of those that wait for no answer.
    struct Kind {
        let status: SessionStatus?
        let action: Action

        var title: String {
            switch status {
            case .waiting: StatusTexts.waiting
            case .error: ActivityTexts.errors
            case .working: ActivityTexts.working
            case .done: ActivityTexts.done
            case .idle: ActivityTexts.idle
            case nil: ActivityTexts.withoutStatus
            case .ended: ActivityTexts.ended
            }
        }

        /// In the order of the page.
        static let all = [
            Kind(status: .error, action: .watch),
            Kind(status: .working, action: .watch),
            Kind(status: .done, action: .examine),
            Kind(status: .idle, action: .resume),
            Kind(status: nil, action: .watch),
            Kind(status: .ended, action: .watch),
        ]

        /// There is nothing to examine where no line count is known.
        func action(with count: LineCount?) -> Action { action == .examine && count == nil ? .watch : action }
    }

    struct Group: Identifiable {
        let kind: Kind
        let agents: [Agent]
        var status: SessionStatus? { kind.status }
        var id: String { kind.title }
    }

    /// The longest wait first, so that a new one moves none of the others.
    let waiting: [Agent]
    /// Without the empty ones. In each, the latest change first.
    let groups: [Group]

    var done: [Agent] { groups.first { $0.status == .done }?.agents ?? [] }

    @MainActor init(sections: [SpaceList.Section], items: [String: SessionItem]) {
        let agents = sections.flatMap { section in
            section.agents.compactMap { address in items[address].map { Agent(item: $0, space: section.space) } }
        }
        waiting = Self.sorted(agents.filter { $0.item.status == .waiting }, latestFirst: false)
        groups = Kind.all.compactMap { kind in
            let found = agents.filter { $0.item.status == kind.status }
            return found.isEmpty ? nil : Group(kind: kind, agents: Self.sorted(found, latestFirst: true))
        }
    }

    /// Those of an unknown time go last. Equal ones stay in the order of the sections.
    @MainActor private static func sorted(_ agents: [Agent], latestFirst: Bool) -> [Agent] {
        agents.enumerated().sorted { one, other in
            switch (one.element.item.since, other.element.item.since) {
            case (let a?, let b?) where a != b: latestFirst ? a > b : a < b
            case (_?, nil): true
            case (nil, _?): false
            default: one.offset < other.offset
            }
        }.map(\.element)
    }
}

/// The lines that a folder gains and loses since it left its base branch.
struct LineCount: Equatable {
    let added: Int
    let removed: Int

    init(added: Int, removed: Int) { (self.added, self.removed) = (added, removed) }

    /// Nil when nothing changes.
    init?(_ changes: BranchChanges) {
        guard !changes.files.isEmpty else { return nil }
        self.init(added: changes.added, removed: changes.removed)
    }
}

/// How long ago something changed. A time to come counts as now.
struct Elapsed {
    private let minutes: Int

    init(since date: Date, at now: Date) { minutes = max(0, Int(now.timeIntervalSince(date) / 60)) }

    /// « < 1 min », « 3 min », « 1 h », « 2 j ».
    var short: String { minutes < 1 ? "< 1 min" : amount }

    /// « à l’instant », « il y a 2 min ».
    var ago: String { minutes < 1 ? ActivityTexts.justNow : ActivityTexts.ago(amount) }

    private var amount: String {
        if minutes < 60 { return ActivityTexts.minutes(minutes) }
        return minutes < 24 * 60 ? ActivityTexts.hours(minutes / 60) : ActivityTexts.days(minutes / (24 * 60))
    }
}
