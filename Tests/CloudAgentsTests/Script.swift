import Synchronization

/// Hands out its items in order, and the last one again and again.
final class Script<Item: Sendable>: Sendable {
    private let items: Mutex<[Item]>

    init(_ items: [Item]) { self.items = Mutex(items) }

    func next() -> Item? { items.withLock { $0.count > 1 ? $0.removeFirst() : $0.first } }
}
