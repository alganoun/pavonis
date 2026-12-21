import Foundation
import HerdrCore

/// What a space is doing, counted from its sessions. An agent is a program that reports a status.
struct SpaceActivity: Equatable {
    private(set) var working = 0
    private(set) var waiting = 0
    private(set) var hasAgent = false
    private(set) var hasSession = false

    @MainActor
    init(_ items: some Sequence<SessionItem>) {
        for item in items {
            hasSession = true
            guard let state = item.state else { continue }
            hasAgent = true
            // What an ended program last said no longer holds.
            guard item.isLive else { continue }
            if state == "working" { working += 1 }
            if state == "blocked" { waiting += 1 }
        }
    }

    var text: String {
        if !hasSession { return "Aucune session" }
        if working > 0 { return working == 1 ? "1 agent actif" : "\(working) agents actifs" }
        return hasAgent ? "Aucun agent actif" : "Terminal seul"
    }

    /// Nil when no answer is expected.
    var waitingText: String? { waiting > 0 ? "\(waiting) en attente" : nil }
}

/// What the person typed in the selector and which space it points at, kept apart from the views.
/// The sections come from the caller each time: another window can change them while the selector is open.
struct SpaceSearch: Equatable {
    private(set) var query = ""
    /// The id of the space that Enter takes, kept by id and not by position, so that it survives a change.
    private(set) var pointed: String?
    /// The id of the space on screen, which an empty query points.
    var current: String?

    init(current: String?) {
        self.current = current
        pointed = current
    }

    static func name(of section: SpaceList.Section) -> String { section.space?.name ?? "Hors espace" }

    /// Every section when nothing is typed. The case and the accents do not count.
    func results(in sections: [SpaceList.Section]) -> [SpaceList.Section] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? sections : sections.filter { Self.name(of: $0).localizedStandardContains(text) }
    }

    /// Nil when nothing matches. The first result when the pointed one is gone.
    func target(in sections: [SpaceList.Section]) -> SpaceList.Section? {
        let results = results(in: sections)
        return results.first { $0.id == pointed } ?? results.first
    }

    /// Points the first result, or the current space when the query is emptied.
    mutating func search(_ text: String, in sections: [SpaceList.Section]) {
        query = text
        pointed =
            text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? current : results(in: sections).first?.id
    }

    /// Goes round at both ends.
    mutating func move(_ step: Int, in sections: [SpaceList.Section]) {
        let results = results(in: sections)
        guard let target = target(in: sections), let index = results.firstIndex(of: target) else { return }
        pointed = results[(index + step + results.count) % results.count].id
    }

    mutating func point(_ id: String) { pointed = id }
}
