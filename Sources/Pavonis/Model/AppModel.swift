import Foundation
import HerdrCore
import Observation

/// One session in the sidebar. Its fields change only when what is drawn changes, so that a
/// program animating its title does not redraw the list.
@MainActor
@Observable
final class SessionItem: Identifiable {
    let address: String
    private(set) var title = ""
    private(set) var folder = ""
    private(set) var state: String?
    private(set) var isLive = true

    nonisolated var id: String { address }

    init(_ record: TerminalRecord) {
        address = record.address
        update(record)
    }

    func update(_ record: TerminalRecord) {
        set(\.title, Self.title(of: record))
        set(\.folder, ((record.foreground?.cwd ?? record.cwd) as NSString).abbreviatingWithTildeInPath)
        set(\.state, record.status?.state)
        set(\.isLive, record.isLive)
    }

    private func set<V: Equatable>(_ path: ReferenceWritableKeyPath<SessionItem, V>, _ value: V) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    nonisolated static func title(of record: TerminalRecord) -> String {
        // Agents put a spinner in front of their title.
        let title = (record.title ?? "").drop { !$0.isLetter && !$0.isNumber && !"~/.([".contains($0) }
        if !title.isEmpty { return String(title) }
        if let name = record.name, !name.isEmpty { return name }
        let program = record.foreground?.name ?? record.argv.first.map { ($0 as NSString).lastPathComponent }
        return program ?? record.address
    }
}

struct SidebarSection: Identifiable, Equatable {
    var id: String
    var name: String
    var sessions: [String]
}

@MainActor
@Observable
final class AppModel {
    enum Link: Equatable {
        case connecting, online(version: String), offline(String)
        /// Our own core is stopped: we start it, or it cannot start.
        case starting, cannotStart(String)
    }

    private(set) var link = Link.connecting
    private(set) var sections: [SidebarSection] = []
    private(set) var items: [String: SessionItem] = [:]
    var selection: String? { didSet { if selection != oldValue { openSelection() } } }

    let host: TerminalHost
    let endpoint: Endpoint
    /// Nil when the core is not ours to start.
    private let core: OwnCore?

    @ObservationIgnored private var sessions = SessionState()
    @ObservationIgnored private var layout = SpaceLayout()
    @ObservationIgnored private var connection: CoreConnection?
    @ObservationIgnored private var triedToReplace = false
    /// The program the user asked to type in, nil when nobody did. The host cannot say: it is back to watching as
    /// soon as the stream closes, which can come before or after we learn that the connection is lost.
    @ObservationIgnored private var typingIn: Program?

    /// A program that runs, whatever its address says: a restarted one has another pid.
    private struct Program: Equatable {
        var address: String
        var pid: Int

        init?(_ record: TerminalRecord?) {
            guard let record, record.isLive, let pid = record.pid else { return nil }
            (address, self.pid) = (record.address, pid)
        }
    }

    init(endpoint: Endpoint = .current(), core: OwnCore? = nil, metal: Bool = true) {
        self.endpoint = endpoint
        self.core = core
        host = TerminalHost(metal: metal)
    }

    /// Stays connected for as long as the app runs.
    func run() async {
        var delay = Duration.milliseconds(250)
        while !Task.isCancelled {
            do {
                try await follow { delay = .milliseconds(250) }
                link = .offline(CoreError.disconnected.localizedDescription)
            } catch CoreError.cannotStart(let reason) {
                link = .cannotStart(reason)
                // Each try runs the user's shell files.
                delay = .seconds(30)
            } catch {
                link = .offline(error.localizedDescription)
            }
            connection = nil
            try? await Task.sleep(for: delay)
            delay = min(delay * 2, .seconds(5))
        }
    }

    /// Starts our own core when it is stopped, and replaces it when the app brings a newer one.
    private func connect() async throws -> (CoreConnection, HelloResult) {
        guard let core else { return try await CoreConnection.connect(to: endpoint) }
        let found: (connection: CoreConnection, hello: HelloResult)
        do {
            found = try await CoreConnection.connect(to: endpoint)
        } catch CoreError.cannotConnect {
            // After a failure, what went wrong stays on screen while we try again.
            if case .cannotStart = link {} else { link = .starting }
            try await core.start()
            return try await CoreConnection.connect(to: endpoint)
        }
        // Once: if the older core is still there after that, it is better than none.
        guard !triedToReplace, core.replaces(found.hello.version) else { return found }
        triedToReplace = true
        found.connection.disconnect()
        link = .starting
        try? await core.restart()
        return try await connect()
    }

    /// Connects, then applies every change until the connection ends.
    private func follow(connected: () -> Void) async throws {
        let (connection, hello) = try await connect()
        defer { connection.disconnect() }
        let (events, inbox) = AsyncStream.makeStream(of: CoreEvent.self)
        connection.onDisconnect { inbox.finish() }
        // Subscribing comes before reading, so that no change is lost in between.
        sessions = SessionState(try await connection.subscribe { inbox.yield($0) })
        layout = try await connection.spaceLayout()
        self.connection = connection
        link = .online(version: hello.version ?? "?")
        connected()
        refreshAll()
        let resumes = typingIn != nil && typingIn == selection.flatMap { Program(sessions.terminals[$0]) }
        openSelection(resumes ? .typing : .watching, resumed: resumes)

        for await event in events {
            sessions.apply(event)
            switch event {
            case .heartbeat: break
            case .missed:
                layout = try await connection.spaceLayout()
                refreshAll()
            case .change(_, _, .document(SpaceLayout.documentName, _, nil)):
                layout = try await connection.spaceLayout()
                refreshSections()
            case .change(_, let address?, let change): refresh(address, after: change)
            case .change: break
            }
        }
    }

    private func refresh(_ address: String, after change: CoreEvent.Change) {
        if let record = sessions.terminals[address], let item = items[address] {
            item.update(record)
        } else {
            refreshAll()
        }
        // A lost program closes its stream and comes back as a new shell.
        if case .restarted = change, address == selection { openSelection() }
    }

    private func refreshAll() {
        let terminals = sessions.terminals
        for (address, record) in terminals {
            if let item = items[address] { item.update(record) } else { items[address] = SessionItem(record) }
        }
        for address in items.keys where terminals[address] == nil { items[address] = nil }
        refreshSections()
    }

    private func refreshSections() {
        let known = sessions.terminals
        var new = layout.spaces.map { space in
            SidebarSection(
                id: space.id, name: space.name.isEmpty ? "~" : space.name,
                sessions: space.terminals.filter { known[$0] != nil })
        }
        let orphans = layout.orphans(among: known.keys).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        if !orphans.isEmpty { new.append(SidebarSection(id: "orphans", name: "Hors espace", sessions: orphans)) }
        if new != sections { sections = new }
        if let selection, known[selection] == nil { self.selection = nil }
    }

    /// Opens the shown session again, to type in it or only to watch it. Typing can be stopped at any time.
    func setAccess(_ access: TerminalHost.Access) {
        // Also while the connection is lost, when the host is already back to watching.
        if access == .watching { typingIn = nil }
        guard host.access != access, host.phase == .live || access == .watching else { return }
        openSelection(access)
    }

    private func openSelection(_ access: TerminalHost.Access = .watching, resumed: Bool = false) {
        let record = selection.flatMap { sessions.terminals[$0] }
        typingIn = access == .typing ? Program(record) : nil
        guard let connection, let record else { return host.clear() }
        host.show(record, on: connection, access: access, resumed: resumed)
    }
}
