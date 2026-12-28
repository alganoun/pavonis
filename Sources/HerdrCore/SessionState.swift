/// Every terminal Core knows, kept up to date from its events.
public struct SessionState: Sendable {
    public private(set) var terminals: [String: TerminalRecord] = [:]
    public private(set) var seq: UInt64 = 0
    /// What a program said before it went silent, until something else than the end of its turn comes from it. A core
    /// that stops sends this silence just before it says that the program is gone.
    private var lastReports: [String: Report] = [:]

    public init() {}

    public init(_ snapshot: Snapshot) { replace(with: snapshot) }

    public mutating func replace(with snapshot: Snapshot) {
        terminals = Dictionary(snapshot.terminals.map { ($0.address, $0) }, uniquingKeysWith: { $1 })
        seq = snapshot.seq
        lastReports = [:]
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
        let lastReport = lastReports.removeValue(forKey: address)
        switch change {
        case .created(let record), .restarted(let record): terminals[address] = record
        case .removed: terminals[address] = nil
        // The core is going away: until it is back, the session is as it was last seen.
        case .finished(CoreEvent.coreStops), .lost(CoreEvent.coreStops):
            if let lastReport { terminals[address]?.report = lastReport }
        case .lost(let reason):
            terminals[address]?.reason = reason
            terminals[address]?.pid = nil
            terminals[address]?.foreground = nil
        case .finished(let reason):
            terminals[address]?.state = "finished"
            terminals[address]?.reason = reason
            terminals[address]?.foreground = nil
        case .status(let status, let records, let reported, let status_ms):
            let report = Report(status: status, status_ms: status_ms, records: records, reported: reported)
            if report.isSilent, let last = terminals[address]?.report, !last.isSilent { lastReports[address] = last }
            terminals[address]?.report = report
        case .turn(let turn):
            terminals[address]?.turn = turn
            lastReports[address] = lastReport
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

/// All that a program says of itself.
private struct Report {
    var status: ProgramStatus?
    var status_ms: Int?
    var records: [String: ProgramStatus]?
    var reported: Bool?

    var isSilent: Bool { status == nil && records?.isEmpty != false }
}

extension TerminalRecord {
    fileprivate var report: Report {
        get { Report(status: status, status_ms: status_ms, records: records, reported: reported) }
        set {
            (status, status_ms, records, reported) = (
                newValue.status, newValue.status_ms, newValue.records, newValue.reported
            )
        }
    }
}
