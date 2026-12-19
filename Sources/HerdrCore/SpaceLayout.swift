import Foundation

/// The spaces and tabs of Herdr, from the `herdr-app` document that the app keeps in Core.
/// Pavonis only reads it: the newest write wins there, so writing could undo a change made in Herdr.
public struct SpaceLayout: Equatable, Sendable {
    public static let documentName = "herdr-app"

    public struct Space: Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var folder: String?
        public var tabs: [Tab]
        public var terminals: [String] { tabs.flatMap(\.terminals) }
    }

    public struct Tab: Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        /// Addresses of the terminals in its splits, in reading order.
        public var terminals: [String]
    }

    public var spaces: [Space]

    public init(spaces: [Space] = []) { self.spaces = spaces }

    /// Terminals that no space shows, for instance those started by an agent with `hc run`.
    public func orphans(among addresses: some Sequence<String>) -> [String] {
        let placed = Set(spaces.flatMap(\.terminals))
        return addresses.filter { !placed.contains($0) }
    }
}

extension SpaceLayout: Decodable {
    private struct Raw: Decodable {
        struct Space: Decodable { var id: String; var name: String?; var folder: String?; var tabs: [Tab]? }
        struct Tab: Decodable { var id: String; var name: String?; var root: Node? }
        /// A row, a column, or a block whose content may be a terminal or a mod's own view.
        struct Node: Decodable {
            struct Content: Decodable { var terminal: String? }
            var children: [Node]?
            var content: Content?
            var terminals: [String] {
                (content?.terminal).map { [$0] } ?? (children ?? []).flatMap(\.terminals)
            }
        }
        var spaces: [Space]?
    }

    public init(from decoder: any Decoder) throws {
        let raw = try Raw(from: decoder)
        spaces = (raw.spaces ?? []).map { space in
            Space(
                id: space.id, name: space.name ?? "", folder: space.folder,
                tabs: (space.tabs ?? []).map {
                    Tab(id: $0.id, name: $0.name ?? "", terminals: $0.root?.terminals ?? [])
                }
            )
        }
    }
}
