import Foundation

public struct Space: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public var name: String
    /// Absolute path.
    public var folder: String

    public init(id: String = UUID().uuidString, name: String, folder: String) {
        (self.id, self.name, self.folder) = (id, name, folder)
    }
}

/// The spaces of Pavonis, in sidebar order, kept in a document of Core. A terminal belongs to the space
/// that its label names, so deleting a space never touches a program.
///
/// Each change names spaces by id and holds on a newer list than the one the person saw.
public struct SpaceList: Codable, Equatable, Sendable {
    public static let documentName = "pavonis-spaces"
    /// Set on a terminal: the id of its space.
    public static let label = "pavonis.space"

    public private(set) var spaces: [Space] = []

    public init() {}

    public mutating func add(_ space: Space) {
        if !spaces.contains(where: { $0.id == space.id }) { spaces.append(space) }
    }

    public mutating func rename(_ id: String, to name: String) {
        if let i = spaces.firstIndex(where: { $0.id == id }) { spaces[i].name = name }
    }

    public mutating func setFolder(of id: String, to folder: String) {
        if let i = spaces.firstIndex(where: { $0.id == id }) { spaces[i].folder = folder }
    }

    /// Puts a space in front of `other`, or last when `other` is nil or gone.
    public mutating func move(_ id: String, before other: String?) {
        guard other != id, let from = spaces.firstIndex(where: { $0.id == id }) else { return }
        let space = spaces.remove(at: from)
        spaces.insert(space, at: spaces.firstIndex { $0.id == other } ?? spaces.endIndex)
    }

    public mutating func remove(_ id: String) { spaces.removeAll { $0.id == id } }

    /// The sessions of a space, or of none.
    public struct Section: Identifiable, Equatable, Sendable {
        /// Nil for the sessions that belong to no space.
        public var space: Space?
        public var agents: [String] = []
        public var terminals: [String] = []
        public var id: String { space?.id ?? "outside" }
        /// In the order of the sidebar.
        public var sessions: [String] { agents + terminals }
    }

    /// Every space, even empty, then the sessions of none when there are any. A session keeps its place among the
    /// agents or the terminals of `previous`. One that was not there goes last, and several of them in the order they
    /// were started.
    public func sections(
        of terminals: some Sequence<TerminalRecord>, after previous: [Section] = []
    ) -> [Section] {
        let known = Set(spaces.map(\.id))
        let placed = Dictionary(grouping: terminals) { record in
            record.labels[Self.label].flatMap { known.contains($0) ? $0 : nil }
        }
        func section(_ space: Space?) -> Section {
            let records = placed[space?.id] ?? []
            let before = previous.first { $0.space?.id == space?.id }
            return Section(
                space: space,
                agents: Self.order(records.filter(\.isAgent), after: before?.agents ?? []),
                terminals: Self.order(records.filter { !$0.isAgent }, after: before?.terminals ?? []))
        }
        let sections = spaces.map(section)
        return placed[nil] == nil ? sections : sections + [section(nil)]
    }

    private static func order(_ records: [TerminalRecord], after previous: [String]) -> [String] {
        let known = Set(previous), addresses = Set(records.map(\.address))
        let new = records.filter { !known.contains($0.address) }.sorted {
            let (one, other) = ($0.created_ms ?? 0, $1.created_ms ?? 0)
            return one == other ? $0.address.localizedStandardCompare($1.address) == .orderedAscending : one < other
        }
        return previous.filter(addresses.contains) + new.map(\.address)
    }
}

/// A list and the version of the document that holds it. Core refuses a write made over another version.
public struct StoredSpaces: Equatable, Sendable {
    public var list: SpaceList
    public var version: UInt64
}
