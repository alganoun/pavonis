import Foundation
import GitLab
import HerdrCore
import Observation

/// One thing that the search finds.
struct SearchResult: Equatable, Identifiable, Sendable {
    enum Target: Hashable, Sendable {
        case session(String)
        /// The id of its section.
        case space(String)
        case ticket(Int, space: String)
        /// Its path from the top of the folder of the shown session.
        case file(String)
    }

    let id: Target
    let name: String
    /// The space of a session or of a ticket, the folder of a file.
    var place = ""
}

/// The results of one kind, the best first.
struct SearchGroup: Equatable, Identifiable, Sendable {
    enum Kind: Sendable { case sessions, spaces, tickets, files }

    /// What is shown of each kind, so that none hides the next ones. Another letter finds the rest.
    static let limit = 6

    let id: Kind
    let results: [SearchResult]
    /// How many there are, shown or not.
    let count: Int

    /// Nil without any.
    init?<Found>(_ kind: Kind, _ found: [Found], _ result: (Found) -> SearchResult) {
        guard !found.isEmpty else { return nil }
        (id, count, results) = (kind, found.count, found.prefix(Self.limit).map(result))
    }
}

/// What the search looks in, as it is at one moment, so that it can be searched away from the main thread. The space on
/// screen comes first everywhere.
struct SearchSource: Sendable {
    struct Session: Equatable, Sendable {
        let address: String
        let title: String
        let program: String?
        let space: String
    }

    var sessions: [Session] = []
    var spaces: [SpaceList.Section] = []
    var tickets: [(space: Space, list: TicketList)] = []
    var files: FileIndex?

    /// Each kind follows the rules of its own search. Without a text, only the sessions and the spaces.
    func groups(for text: String) -> [SearchGroup] {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var named = SpaceSearch(current: nil)
        named.search(text, in: spaces)
        let tickets = text.isEmpty ? [] : tickets.flatMap { space, list in list.search(text).map { (space, $0) } }
        return [
            SearchGroup(.sessions, sessions(for: text)) {
                SearchResult(id: .session($0.address), name: $0.title, place: $0.space)
            },
            SearchGroup(.spaces, named.results(in: spaces)) {
                SearchResult(id: .space($0.id), name: SpaceSearch.name(of: $0))
            },
            SearchGroup(.tickets, tickets) { space, row in
                SearchResult(id: .ticket(row.issue.iid, space: space.id), name: row.issue.title, place: space.name)
            },
            SearchGroup(.files, files?.matches(text) ?? []) {
                SearchResult(id: .file($0), name: ($0 as NSString).lastPathComponent, place: $0.folder)
            },
        ].compactMap(\.self)
    }

    /// Those whose title or program holds the text. Titles that start with it come first.
    private func sessions(for text: String) -> [Session] {
        guard !text.isEmpty else { return sessions }
        let found = sessions.filter {
            $0.title.localizedStandardContains(text) || $0.program?.localizedStandardContains(text) == true
        }
        let starts = { (session: Session) in
            session.title.range(of: text, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil
        }
        return found.filter(starts) + found.filter { !starts($0) }
    }
}

/// The search over everything Pavonis knows, for as long as its panel is open. It asks nothing of the network.
@MainActor
@Observable
final class Search {
    private(set) var text = ""
    private(set) var groups: [SearchGroup] = []
    /// The text that `groups` answers.
    private(set) var answered = ""
    /// Only the first files of the folder are looked in.
    private(set) var isPartial = false
    /// The one that the user moved to.
    private var pointed: SearchResult.Target?
    /// Those of the folder of the shown session. Nil until they are read.
    @ObservationIgnored private var files: (address: String, root: String, index: FileIndex)?
    @ObservationIgnored private var searches = 0
    /// The sessions as they were when `groups` was found.
    @ObservationIgnored private var searched: [SearchSource.Session] = []
    var fileCount: Int { files?.index.count ?? 0 }
    private let model: AppModel

    init(model: AppModel) {
        self.model = model
        let source = source
        (groups, searched) = (source.groups(for: ""), source.sessions)
    }

    /// The result that Return takes.
    var target: SearchResult.Target? { Self.target(pointed, in: groups) }

    private static func target(_ pointed: SearchResult.Target?, in groups: [SearchGroup]) -> SearchResult.Target? {
        let results = groups.flatMap(\.results).map(\.id)
        return pointed.flatMap { results.contains($0) ? $0 : nil } ?? results.first
    }

    private var ordered: [SpaceList.Section] {
        let current = model.current?.id
        return model.sections.filter { $0.id == current } + model.sections.filter { $0.id != current }
    }

    /// Those that can be found now.
    var sessions: [SearchSource.Session] {
        ordered.flatMap { section in
            section.sessions.compactMap { model.items[$0] }.map {
                .init(address: $0.address, title: $0.title, program: $0.program, space: SpaceSearch.name(of: section))
            }
        }
    }

    private var source: SearchSource {
        let ordered = ordered
        return SearchSource(
            sessions: sessions,
            spaces: ordered,
            tickets: ordered.compactMap { section in
                guard let space = section.space, let list = model.tickets.entries[space.id]?.list else { return nil }
                return (space, list)
            },
            files: files?.index)
    }

    /// Reads what this Mac has and Pavonis has not read yet: the files of the shown session, and the tickets of the
    /// spaces that were not on screen.
    func read() async {
        async let files: Void = readFiles()
        async let tickets: Void = readTickets()
        _ = await (files, tickets)
    }

    private func readTickets() async {
        await model.tickets.readKept()
        await answer()
    }

    private func readFiles() async {
        if let files, files.address != model.selection { (self.files, isPartial) = (nil, false) }
        guard let item = model.selection.flatMap({ model.items[$0] }) else { return }
        let address = item.address
        let place = await FileDisk.place(of: item.path)
        let environment = place.gitDirectory == nil ? nil : await model.gitEnvironment()
        let found = await FileDisk.names(in: place.root, environment: environment)
        guard !Task.isCancelled else { return }
        (files, isPartial) = ((address, place.root, found.index), !found.isWhole)
        await answer()
    }

    func type(_ new: String) {
        guard new != text else { return }
        (text, pointed) = (new, nil)
        Task { await answer() }
    }

    /// Looks again for the same text.
    func refresh() { Task { await answer() } }

    private func answer() async {
        searches += 1
        let (number, asked, source) = (searches, text, source)
        let found = await Self.groups(for: asked, in: source)
        // A later text wins.
        guard number == searches else { return }
        if found != groups { groups = found }
        (answered, searched) = (asked, source.sessions)
    }

    @concurrent private static func groups(for text: String, in source: SearchSource) async -> [SearchGroup] {
        source.groups(for: text)
    }

    func point(_ target: SearchResult.Target) { pointed = target }

    /// Goes round at both ends. Gives what it points now.
    func move(_ step: Int) -> SearchResult? {
        let results = groups.flatMap(\.results)
        guard let index = results.firstIndex(where: { $0.id == target }) else { return nil }
        let next = results[(index + step + results.count) % results.count]
        pointed = next.id
        return next
    }

    /// Return: shows the pointed result. False when there is none.
    func takeTarget() -> Bool {
        if answered == text, searched == sessions { return target.map(show) ?? false }
        // Return can come before the answer to the last letter.
        let found = source.groups(for: text)
        guard answered == text else { return Self.target(pointed, in: found).map(show) ?? false }
        // Or once a session ended or changed its name. What was on screen is taken, or nothing: not the next one.
        guard let target, found.contains(where: { $0.results.contains { $0.id == target } }) else { return false }
        return show(target)
    }

    /// Shows a result. A session is shown to watch it. False when it is gone since it was found.
    func show(_ target: SearchResult.Target) -> Bool {
        switch target {
        case .session(let address):
            guard model.items[address] != nil else { return false }
            model.show(session: address)
        case .space(let id):
            guard model.sections.contains(where: { $0.id == id }) else { return false }
            if model.page.isUnderAgents { model.page = .agents }
            model.show(section: id)
        case .ticket(let iid, let id):
            guard let space = model.sections.first(where: { $0.id == id })?.space,
                model.tickets.entries[id]?.list?.row(iid) != nil
            else { return false }
            model.show(section: id)
            model.show(.ticket(iid), in: space)
        case .file(let path):
            guard let files, model.selection == files.address else { return false }
            model.files(of: files.address).open(path, in: files.root)
            model.page = .files
        }
        return true
    }
}
