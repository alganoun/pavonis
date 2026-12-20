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
        public var sessions: [String]
        public var id: String { space?.id ?? "outside" }
    }

    /// Every space, even empty, then the sessions of none when there are any. Sessions are in reading order.
    public func sections(of terminals: some Sequence<TerminalRecord>) -> [Section] {
        let known = Set(spaces.map(\.id))
        var placed: [String: [String]] = [:]
        var outside: [String] = []
        for record in terminals.sorted(by: { $0.address.localizedStandardCompare($1.address) == .orderedAscending }) {
            if let id = record.labels[Self.label], known.contains(id) {
                placed[id, default: []].append(record.address)
            } else {
                outside.append(record.address)
            }
        }
        let sections = spaces.map { Section(space: $0, sessions: placed[$0.id] ?? []) }
        return outside.isEmpty ? sections : sections + [Section(space: nil, sessions: outside)]
    }
}

/// A list and the version of the document that holds it. Core refuses a write made over another version.
public struct StoredSpaces: Equatable, Sendable {
    public var list: SpaceList
    public var version: UInt64
}
