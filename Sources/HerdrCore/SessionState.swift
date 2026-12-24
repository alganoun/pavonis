/// Every terminal Core knows, kept up to date from its events.
public struct SessionState: Sendable {
    public private(set) var terminals: [String: TerminalRecord] = [:]
    public private(set) var seq: UInt64 = 0

    public init() {}

    public init(_ snapshot: Snapshot) { replace(with: snapshot) }

    public mutating func replace(with snapshot: Snapshot) {
        terminals = Dictionary(snapshot.terminals.map { ($0.address, $0) }, uniquingKeysWith: { $1 })
        seq = snapshot.seq
    }

    public mutating func apply(_ event: CoreEvent) {
        switch event {
        case .heartbeat: return
        case .missed(let snapshot): replace(with: snapshot)
        case .change(let seq, let address, let change):
            // Already in the snapshot.
            guard seq > self.seq else { return }
            self.seq = seq
            if let address { apply(change, to: address) }
        }
    }

    private mutating func apply(_ change: CoreEvent.Change, to address: String) {
        switch change {
        case .created(let record), .restarted(let record): terminals[address] = record
        case .removed: terminals[address] = nil
        case .lost(let reason):
            terminals[address]?.reason = reason
            terminals[address]?.pid = nil
            terminals[address]?.foreground = nil
        // The core is going away: until it is back, the session is as it was last seen.
        case .finished(CoreEvent.coreStops): break
        case .finished(let reason):
            terminals[address]?.state = "finished"
            terminals[address]?.reason = reason
            terminals[address]?.foreground = nil
        case .status(let status, let records, let reported, let status_ms):
            terminals[address]?.status = status
            terminals[address]?.status_ms = status_ms
            terminals[address]?.records = records
            terminals[address]?.reported = reported
        case .turn(let turn): terminals[address]?.turn = turn
        case .title(let title): terminals[address]?.title = title
        case .size(let grid):
            terminals[address]?.cols = grid.cols
            terminals[address]?.rows = grid.rows
        case .labels(let labels, let record):
            if let record { terminals[address] = record } else { terminals[address]?.labels = labels }
        case .foreground(let foreground): terminals[address]?.foreground = foreground
        case .document, .other: break
        }
    }
}
