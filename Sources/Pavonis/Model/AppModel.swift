import AppKit
import AgentConversation
import Foundation
import Git
import GitLab
import HerdrCore
import Observation

/// Only these: `CloudAgents` has a `Repository` of its own.
import struct CloudAgents.CloudAgent
import enum CloudAgents.CloudService

/// One session in the sidebar. Its fields change only when what is drawn changes, so that a
/// program animating its title does not redraw the list.
@MainActor
@Observable
final class SessionItem: Identifiable {
    let address: String
    private(set) var title = ""
    /// Where its program works, as the core says it.
    private(set) var path = ""
    /// The program to show: its name when we know it, else what the core says runs. Nil when it does not say.
    private(set) var program: String?
    private(set) var agent: AgentProgram?
    private(set) var status: SessionStatus?
    /// Since when its status is this one, or since when it has ended. Nil when the core does not say.
    private(set) var since: Date?
    /// What it asks, while it waits for an answer.
    private(set) var question: String?
    private(set) var isLive = true
    private(set) var isAgent = false
    /// An agent is there to read a message.
    private(set) var takesMessages = false
    /// Ending it would interrupt something. Only an idle shell, or a program that says it is not working, is not.
    private(set) var isBusy = false
    private(set) var ticketChoice = TicketChoice.byBranch
    /// Whether the user wants its ticket beside its terminal.
    private(set) var wantsTicketPanel = false
    /// The session whose program started it.
    private(set) var parent: String?
    /// The folder of the worktree that Pavonis made for it.
    private(set) var worktree: String?
    /// The journal of its agent, while that is the program that was started.
    private(set) var journal: String?
    /// The program that it is of.
    private(set) var journalProgram: ConversationProgram?

    /// The path as it is shown.
    var folder: String { (path as NSString).abbreviatingWithTildeInPath }

    nonisolated var id: String { address }

    init(_ record: TerminalRecord) {
        address = record.address
        update(record)
    }

    func update(_ record: TerminalRecord) {
        set(\.title, Self.title(of: record))
        set(\.path, Self.folder(of: record))
        let agent = AgentProgram(record)
        set(\.agent, agent)
        set(\.program, agent?.name ?? Self.program(of: record))
        let status = SessionStatus(record)
        set(\.status, status)
        set(\.since, record.status_ms.map { Date(timeIntervalSince1970: Double($0) / 1000) })
        set(\.question, status == .waiting ? Self.question(of: record) : nil)
        set(\.isLive, record.isLive)
        set(\.isAgent, record.isAgent)
        set(\.takesMessages, record.takesMessages)
        set(\.isBusy, Self.isBusy(record))
        set(\.ticketChoice, TicketChoice(label: record.labels[Self.ticketLabel]))
        set(\.wantsTicketPanel, record.labels[Self.panelLabel] == Self.ticketPanel)
        set(\.parent, record.parent)
        set(\.worktree, record.labels[Self.worktreeLabel].flatMap { $0.isEmpty ? nil : $0 })
        // A shell that took the place of a lost agent writes nothing. Any program can set a label: only a name that is
        // one of ours makes a path.
        let journal = record.labels[Self.journalLabel].flatMap { UUID(uuidString: $0) == nil ? nil : $0 }
        let program = ConversationProgram(record.argv)
        set(\.journal, program == nil ? nil : journal)
        set(\.journalProgram, journal == nil ? nil : program)
    }

    /// What VoiceOver reads for its row.
    var spoken: String {
        [title, program == title ? nil : program, status?.label].compactMap(\.self).joined(separator: ", ")
    }

    /// The name the user gave it, in place of the program's title.
    nonisolated static let titleLabel = "pavonis.title"
    /// The ticket that the user chose for it, or that they removed.
    nonisolated static let ticketLabel = "pavonis.ticket"
    /// What is open beside its terminal.
    nonisolated static let panelLabel = "pavonis.panel"
    nonisolated static let ticketPanel = "ticket"
    /// The folder that Pavonis made for it, and removes only when asked.
    nonisolated static let worktreeLabel = "pavonis.worktree"
    /// What its agent writes in, to show the session as a conversation.
    nonisolated static let journalLabel = "pavonis.journal"

    nonisolated static func isBusy(_ record: TerminalRecord) -> Bool {
        guard record.isLive else { return false }
        if let status = record.status { return status.state == "working" }
        guard let foreground = record.foreground else { return true }
        return Int(foreground.pid) != record.pid || !TerminalRecord.shells.contains(foreground.name)
    }

    /// Without a status, a record says it: Codex asks there before it has one.
    private nonisolated static func question(of record: TerminalRecord) -> String? {
        let asked =
            record.status.map { [$0] }
            ?? (record.records ?? [:]).sorted { $0.key < $1.key }.map(\.value).filter { $0.state == "blocked" }
        return asked.lazy.compactMap { $0.msg?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
    }

    private func set<V: Equatable>(_ path: ReferenceWritableKeyPath<SessionItem, V>, _ value: V) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    /// Where its program works now: a shell changes it.
    nonisolated static func folder(of record: TerminalRecord) -> String { record.foreground?.cwd ?? record.cwd }

    nonisolated static func title(of record: TerminalRecord) -> String {
        if let given = record.labels[titleLabel], !given.isEmpty { return given }
        // Agents put a spinner in front of their title.
        let title = (record.title ?? "").drop { !$0.isLetter && !$0.isNumber && !"~/.([".contains($0) }
        if !title.isEmpty { return String(title) }
        if let name = record.name, !name.isEmpty { return name }
        return program(of: record) ?? record.address
    }

    private nonisolated static func program(of record: TerminalRecord) -> String? {
        record.foreground?.name ?? record.argv.first.map { ($0 as NSString).lastPathComponent }
    }
}

/// What the window is about. It is not kept: Pavonis opens on the agents.
enum Page: Hashable {
    case agents, tickets, files, changes
    /// The shown session, as what was said and done in it.
    case conversation
    /// Who needs the user, who works and who is done, in every space.
    case activity
    /// The page of one cloud agent. Nothing else says which one is open.
    case cloud(CloudAgent.ID)
    /// The settings of the cloud agents. They have the sidebar too.
    case cloudSettings
    /// The settings of the look.
    case appearance

    /// In place of the terminal, under the Agents tab: the files and the changes of the shown session, the page of a
    /// cloud agent, the activity of every space and the settings.
    var isUnderAgents: Bool { self != .agents && self != .tickets }

    /// Nothing is left of it without the shown session.
    var isOfSession: Bool { self == .files || self == .changes || self == .conversation }

    /// The shown session is in sight, with its title and what is done to it.
    var showsSession: Bool { self == .agents || self == .conversation }

    var isSettings: Bool { self == .cloudSettings || self == .appearance }

    var cloudAgent: CloudAgent.ID? { if case .cloud(let id) = self { id } else { nil } }
}

/// A row of the sidebar that can be chosen.
enum SidebarRow: Hashable {
    case session(String)
    case cloud(CloudAgent.ID)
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
    /// When the core we were connected to went away. Nil before the first connection and once it is back.
    private(set) var lostAt: Date?
    /// The agents found on this Mac. Nil until `findAgents` has looked for them.
    private(set) var installedAgents: [AgentProgram]?
    private(set) var sections: [SpaceList.Section] = []
    private(set) var spaceList = SpaceList()
    var spaces: [Space] { spaceList.spaces }
    /// No key reaches a session while another page is on screen. The session stays open under it, as it is, so that its
    /// program is not resized and its earlier lines are not lost at each look.
    var page = Page.agents {
        didSet {
            guard page != oldValue else { return }
            host.isCovered = page != .agents
            // The activity page reads the branches of every space, and what its done agents changed.
            if page == .activity || oldValue == .activity {
                followBranches()
                if page == .activity { countLines() } else { stopCounting() }
            }
            guard page != .agents else { return }
            // Not even a field under the page keeps the keys. What it lists takes them. The page of a cloud agent
            // leaves them to the list of the sidebar when it has them, so that the arrows go on from row to row.
            let window = host.container.window
            if page.cloudAgent == nil || !(window?.firstResponder is NSTableView) { window?.makeFirstResponder(nil) }
        }
    }
    private(set) var items: [String: SessionItem] = [:]
    var selection: String? {
        didSet {
            if selection != oldValue {
                // A shown session is always in the current section.
                if let selection, let section = Self.section(holding: selection, in: sections) { shown = section.id }
                // The files and the changes are those of one session. The other pages are of none: a session that only
                // goes away leaves them.
                let isGone = oldValue.map { sessions.terminals[$0] == nil } ?? false
                if page.isUnderAgents, !isGone || page.isOfSession { page = .agents }
                // Without a session, nothing is opened to type in: that would leave the page on screen.
                openSelection(selection != nil && selection == typeOnSelect ? .typing : .typingIfFree)
                followBranches()
                remember()
            }
            typeOnSelect = nil
        }
    }
    /// The git branch of each folder of the sessions of the current section, and of the agents of every section on the
    /// activity page, by their path. None outside git, and until it is read.
    private(set) var branches: [String: GitBranch] = [:]
    @ObservationIgnored private var branchReaders: [String: Task<Void, Never>] = [:]
    /// The git branch of the folder of the shown session.
    var branch: String? { selection.flatMap { items[$0] }.flatMap { branches[$0.path]?.name } }

    /// The id of the section on screen. Use `current`: this one can name a section that is gone.
    private var shown: String?
    @ObservationIgnored private var last: LastShown
    /// Nil to save nothing.
    private let lastFile: URL?

    /// The lines that the folder of each done agent changes, by its path. Kept when the activity page closes, so that it
    /// does not flicker when it opens again.
    private(set) var lineCounts: [String: LineCount] = [:]
    /// The end of the turn after which each folder was read, since the activity page opened.
    @ObservationIgnored private var counted: [String: Date] = [:]
    @ObservationIgnored private var counting: Task<Void, Never>?

    /// What the files page of each session had open.
    @ObservationIgnored private var browsers: [String: FileBrowser] = [:]
    /// What the page of the changes of each session had chosen.
    @ObservationIgnored private var reviews: [String: BranchReview] = [:]

    /// What is written to each session under its conversation.
    private(set) var messages: [String: MessageDraft] = [:]

    let host: TerminalHost
    let tickets: SpaceTickets
    let cloud: CloudFollowing
    let cloudSettings: CloudSettingsEditor
    let quotas: AgentQuotas
    let appearance: Appearance
    let conversations: Conversations
    /// Nil when the app was built without an address for its updates.
    let updates: AppUpdates?
    /// Where closing the settings goes back to.
    @ObservationIgnored private var behindSettings = Page.agents
    /// What was read of the changes, for every session.
    private let marks: ReadingMarks
    /// The guides of the changes, for every session.
    private let guides: ReviewGuides
    /// The notes on the changes, for every session.
    private let notes: ReviewNotes
    let endpoint: Endpoint
    /// Nil when the core is not ours to start.
    private let core: OwnCore?
    private let shell: LoginShell
    /// Read once, when the app opens: Core gives a program only the variables of `.zprofile` and its own PATH.
    @ObservationIgnored private var shellVariables: Task<[String: String], Never>?

    @ObservationIgnored private var sessions = SessionState()
    /// The version of `spaceList`: an older list never replaces it.
    @ObservationIgnored private var spacesVersion: UInt64 = 0
    @ObservationIgnored private var connection: CoreConnection?
    @ObservationIgnored private var triedToReplace = false
    /// Between two tries to connect.
    @ObservationIgnored private var pause: Task<Void, Never>?
    /// The program that was opened to type in, also if it is free only. Nil when it was opened to watch it. The host cannot
    /// say: it is back to watching as soon as the stream closes, which can come before or after we learn that the
    /// connection is lost.
    @ObservationIgnored private var typingIn: Program?
    /// The shown session was asked for to watch it.
    @ObservationIgnored private var isOnlyRead = false
    /// Started from here and not yet known from the events: shown to type in as soon as it is.
    @ObservationIgnored private var started: String?
    /// Opened to type in when it becomes the selection: the user has just started it.
    @ObservationIgnored private var typeOnSelect: String?

    /// A program that runs, whatever its address says: a restarted one has another pid.
    private struct Program: Equatable {
        var address: String
        var pid: Int

        init?(_ record: TerminalRecord?) {
            guard let record, record.isLive, let pid = record.pid else { return nil }
            (address, self.pid) = (record.address, pid)
        }
    }

    init(
        endpoint: Endpoint = .current(), core: OwnCore? = nil, shell: LoginShell = LoginShell(), lastFile: URL? = nil,
        tickets: SpaceTickets = SpaceTickets(), marks: ReadingMarks = ReadingMarks(),
        guides: ReviewGuides = ReviewGuides(), notes: ReviewNotes = ReviewNotes(),
        cloud: CloudFollowing = CloudFollowing(), quotas: AgentQuotas = AgentQuotas(),
        appearance: Appearance = Appearance(), conversations: Conversations = Conversations(),
        updates: AppUpdates? = nil, metal: Bool = true
    ) {
        (self.tickets, self.marks, self.guides, self.notes) = (tickets, marks, guides, notes)
        (self.cloud, self.quotas, self.appearance) = (cloud, quotas, appearance)
        (self.conversations, self.updates) = (conversations, updates)
        cloudSettings = CloudSettingsEditor(cloud: cloud, tickets: tickets)
        cloud.tickets = tickets
        self.endpoint = endpoint
        self.lastFile = lastFile
        let last = LastShown(file: lastFile)
        self.last = last
        shown = last.section
        self.core = core
        self.shell = shell
        host = TerminalHost(metal: metal)
        conversations.isWaiting = { [weak self] journal in
            self?.items.values.contains { $0.journal == journal && $0.isLive && $0.status == .waiting } == true
        }
        host.onCommandNumber = { [weak self] in self?.showTerminal(number: $0) ?? false }
    }

    /// Stays connected for as long as the app runs.
    func run() async {
        let shell = shell
        shellVariables = Task { await shell.variables() }
        async let following: Void = conversations.follow()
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
            if connection != nil { noteLoss() }
            connection = nil
            let pause = Task { [delay] in _ = try? await Task.sleep(for: delay) }
            self.pause = pause
            await withTaskCancellationHandler {
                await pause.value
            } onCancel: {
                pause.cancel()
            }
            delay = min(delay * 2, .seconds(5))
        }
        await following
    }

    /// Tries again now, not at the end of the pause.
    func retry() {
        if case .cannotStart = link { link = .starting }
        pause?.cancel()
    }

    private func noteLoss() {
        guard lostAt == nil else { return }
        lostAt = .now
        host.disconnected()
    }

    /// Looks for the agents in the PATH that a new session gets. The shell is asked again as long as there is none:
    /// installing the first one often changes this PATH.
    func findAgents() async {
        if installedAgents?.isEmpty == true {
            let shell = shell
            shellVariables = Task { await shell.variables() }
        }
        guard let variables = await shellVariables?.value else { return }
        installedAgents = AgentProgram.installed(in: variables["PATH"] ?? "")
    }

    /// The programs whose quota matters now: those of the live agents of every space.
    var quotaAgents: Set<AgentProgram> {
        Set(items.values.compactMap { $0.isAgent && $0.isLive ? $0.agent : nil }).intersection(QuotaReader.agents)
    }

    /// Reads their quota for as long as the task lasts.
    func followQuotas() async {
        await quotas.follow(quotaAgents) { await self.gitEnvironment() }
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
        spacesVersion = 0
        adopt(try await connection.spaces())
        // Only at the first connection, and before `connection` is set: the session is opened once, below.
        if lostAt == nil, let current { selection = lastSession(in: current) }
        self.connection = connection
        link = .online(version: hello.version ?? "?")
        let wasLost = lostAt != nil
        lostAt = nil
        connected()
        refreshAll()
        conversations.prune()
        // Another program, even at the same address, is only watched: what is typed was for the one before.
        let isSame = typingIn != nil && typingIn == selection.flatMap { Program(sessions.terminals[$0]) }
        // One that the user chose during the loss was never open here.
        if wasLost {
            openSelection(!isSame ? .watching : host.wasTypedIn ? .typing : .typingIfFree, afterLoss: true)
        } else {
            openSelection(.typingIfFree)
            host.takeKeyboardForChoice()
        }

        for await event in events {
            sessions.apply(event)
            switch event {
            case .heartbeat: break
            // It ends its programs one by one before it goes, which can take seconds.
            case .change(_, let address?, .finished(CoreEvent.coreStops)):
                noteLoss()
                // Its last status is back.
                refresh(address, after: .finished(reason: CoreEvent.coreStops))
            case .missed:
                adopt(try await connection.spaces())
                refreshAll()
            // Our own writes are already adopted by then.
            case .change(_, _, .document(SpaceList.documentName, let version, nil)) where version > spacesVersion:
                adopt(try await connection.spaces())
            case .change(_, let address?, let change): refresh(address, after: change)
            case .change: break
            }
        }
    }

    /// False as soon as the core stops, although it still answers for a moment.
    var isOnline: Bool { if case .online = link { lostAt == nil } else { false } }

    /// Changes the spaces for every window. The answer and an event can cross, so the older one is dropped.
    func editSpaces(_ edit: @Sendable (inout SpaceList) -> Void) async throws {
        guard let connection else { throw CoreError.disconnected }
        adopt(try await connection.editSpaces(edit))
    }

    private func adopt(_ stored: StoredSpaces) {
        guard stored.version >= spacesVersion else { return }
        spacesVersion = stored.version
        tickets.forget(Set(tickets.entries.keys).subtracting(stored.list.spaces.map(\.id)))
        if stored.list != spaceList { spaceList = stored.list }
        refreshSections()
    }

    private func refresh(_ address: String, after change: CoreEvent.Change) {
        if let record = sessions.terminals[address], let item = items[address] {
            let (wasAgent, path) = (item.isAgent, item.path)
            update(item, record)
            switch change {
            case .labels, .restarted: refreshSections()
            default: if wasAgent != item.isAgent { refreshSections() }
            }
            // Not at each event: a title can change many times a second.
            if item.path != path { followBranches() }
            // The program that wrote the conversation can be gone.
            if page == .conversation, address == selection, item.journal == nil { page = .agents }
            // A turn may have ended, or a done agent gone to another folder.
            if case .status = change { countLines() }
            if item.path != path { countLines() }
        } else {
            refreshAll()
        }
        // A lost program closes its stream and comes back as a new shell.
        // What the user types for the one before must not reach it. When they typed nothing yet, as when Pavonis opens
        // while the core brings its sessions back, it is ready as any other.
        if case .restarted = change, address == selection {
            openSelection(isOnlyRead || host.hasKeys ? .watching : .typingIfFree)
        }
    }

    private func update(_ item: SessionItem, _ record: TerminalRecord) {
        let (wasWaiting, since, journal) = (item.status == .waiting, item.since, item.journal)
        item.update(record)
        // Another date is another question: what came between was missed, as when the core was lost.
        if wasWaiting, let journal, item.status != .waiting || !item.isLive || item.since != since {
            conversations.wentOn(journal, at: item.status == nil ? .now : item.since ?? .now)
        }
        followConversation(of: item)
    }

    private func followConversation(of item: SessionItem) {
        if let journal = item.journal, let program = item.journalProgram {
            conversations.follow(journal, of: program, isLive: item.isLive)
        }
    }

    private func refreshAll() {
        let terminals = sessions.terminals
        for (address, record) in terminals {
            if let item = items[address] {
                update(item, record)
            } else {
                let item = SessionItem(record)
                items[address] = item
                followConversation(of: item)
            }
        }
        for address in items.keys where terminals[address] == nil { items[address] = nil }
        for address in browsers.keys where terminals[address] == nil { browsers[address] = nil }
        for address in reviews.keys where terminals[address] == nil { reviews[address] = nil }
        for address in messages.keys where terminals[address] == nil { messages[address] = nil }
        conversations.keep(Set(terminals.values.compactMap { $0.labels[SessionItem.journalLabel] }))
        refreshSections()
        if let started, terminals[started] != nil { select(started: started) }
    }

    // MARK: Sessions

    /// The section that the sidebar lists: the one of the shown session, else the last one chosen, else the first.
    var current: SpaceList.Section? { sections.first { $0.id == shown } ?? sections.first }

    /// Without the idle agents that another agent started, unless the user wants them. The shown session is always there.
    func listed(_ section: SpaceList.Section) -> SpaceList.Section {
        guard !appearance.showsIdleSubagents else { return section }
        var section = section
        section.agents.removeAll { address in
            guard address != selection, let item = items[address], let parent = item.parent else { return false }
            return item.status == .idle && items[parent]?.isAgent == true
        }
        return section
    }

    /// Nil for "Hors espace".
    var currentSpace: Space? { current?.space }

    /// The terminals that ⌘1 to ⌘9 show, the first nine of the current space. The rows and the menu both read it.
    var shortcutTerminals: [String] { Array((current?.terminals ?? []).prefix(9)) }

    private func showTerminal(number: Int) -> Bool {
        guard shortcutTerminals.indices.contains(number - 1) else { return false }
        show(session: shortcutTerminals[number - 1])
        return true
    }

    /// Shows the session that the user asked for, also from the tickets, and gives it the keys.
    func show(session address: String) {
        page = .agents
        selection = address
        host.takeKeyboardForChoice()
    }

    /// The row that the sidebar lights: the cloud agent of the open page, else the shown session, also as a
    /// conversation. None on the files and changes pages, so that a click on any row, also the one of the shown session,
    /// shows its terminal.
    var listed: SidebarRow? {
        get {
            if let agent = page.cloudAgent { return .cloud(agent) }
            return page.isUnderAgents && page != .conversation ? nil : selection.map(SidebarRow.session)
        }
        set {
            switch newValue {
            case .cloud(let agent): page = .cloud(agent)
            // The list keeps the keys, to go on with ↑ and ↓. A click gives them to the session.
            case .session(let address):
                if page.isUnderAgents { page = .agents }
                selection = address
            // A list also writes this when the row it lit is gone, which must not close the page of its agent.
            case nil where !page.isUnderAgents: selection = nil
            case nil: break
            }
        }
    }

    // MARK: Settings

    /// On the repository of a project when it is given and known.
    func openCloudSettings(on project: GitLabProject? = nil) {
        if let project { cloudSettings.choose(project) }
        openSettings(.cloudSettings)
    }

    func toggleAppearance() {
        if page == .appearance { closeSettings() } else { openSettings(.appearance) }
    }

    /// From one page of the settings to another, closing still goes back to what was there before them.
    func openSettings(_ settings: Page) {
        if !page.isSettings { behindSettings = page }
        page = settings
    }

    func closeSettings() {
        guard page.isSettings else { return }
        page = behindSettings.isOfSession && selection == nil ? .agents : behindSettings
        if page == .agents { host.takeKeyboard() }
    }

    // MARK: Conversation

    /// Whether a session can be read as a conversation: its journal has something, or its page says why it has not.
    func hasConversation(_ address: String) -> Bool {
        guard let item = items[address], let journal = item.journal else { return false }
        return conversations.written.contains(journal) || conversations.silent.contains(journal)
    }

    func conversation(of item: SessionItem) -> ConversationFeed? {
        guard let journal = item.journal, let program = item.journalProgram else { return nil }
        return conversations.feed(of: journal, program)
    }

    /// The shown session as a conversation, or back to its terminal. False without one.
    func toggleConversation() -> Bool {
        if page == .conversation {
            page = .agents
            host.takeKeyboard()
        } else {
            guard selection.map(hasConversation) == true else { return false }
            page = .conversation
        }
        return true
    }

    func message(to address: String) -> MessageDraft { messages[address] ?? MessageDraft() }

    func type(_ text: String, to address: String) {
        guard message(to: address).text != text else { return }
        messages[address] = MessageDraft(text: text)
    }

    /// Gives the message to the agent of the shown session.
    func sendMessage(to address: String) async {
        var draft = message(to: address)
        guard address == selection, draft.canSend, canContinue(in: address) else { return }
        draft.step = .sending
        messages[address] = draft
        do {
            try await deliver(draft.text.trimmingCharacters(in: .whitespacesAndNewlines).withoutControls, to: address)
            messages[address] = nil
        } catch {
            messages[address] = MessageDraft(text: message(to: address).text, step: .failed(error))
        }
    }

    /// The only way to give a text to the agent of the shown session, as if it was typed in its terminal. It never goes
    /// with what is half typed there, nor answers a question. Codex gets it through its server, which knows what its
    /// terminal shows but not what is typed there.
    private func deliver(_ text: String, to address: String) async throws(MessageDraft.Problem) {
        guard address == selection, canContinue(in: address), let connection, let item = items[address] else {
            throw .disconnected
        }
        guard item.status != .waiting else { throw .waiting }
        let feed = conversation(of: item)
        do {
            switch feed?.program {
            case .codex:
                // Only the terminal knows its commands: the agent would read it as a message.
                if text.prefixMatch(of: /\/[A-Za-z][\w:-]*(?:\s|$)/) != nil { throw MessageDraft.Problem.command }
                try await feed?.send(text)
                return
            // The core would paste it after what is there, and send both as one.
            case .openCode: guard try await feed?.hasEmptyField() == true else { throw MessageDraft.Problem.halfTyped }
            case .claudeCode, nil: guard host.hasEmptyPrompt else { throw MessageDraft.Problem.halfTyped }
            }
            try await connection.send(text, to: address)
        } catch let problem as MessageDraft.Problem {
            throw problem
        } catch CoreError.remote("blocked", _) {
            throw .waiting
        } catch CoreError.disconnected {
            throw .disconnected
        } catch DeliveryProblem.noAnswer {
            throw .disconnected
        } catch DeliveryProblem.refused(let reason) {
            throw .other(reason)
        } catch {
            throw .other(error.localizedDescription)
        }
    }

    /// Stops the agent, as its key does in the terminal. What is being written stays.
    func stopAgent(of address: String) async {
        guard isOnline, let connection, let item = items[address], item.status == .working else { return }
        if let feed = conversation(of: item), feed.program != .claudeCode, (try? await feed.stop()) != nil { return }
        _ = try? await connection.interrupt(address)
    }

    // MARK: Files

    /// Opens a file of the shown session in its files page. `root` is the top of its tree, which the file is under.
    func showFile(_ path: String, root: String) {
        guard let selection, path.hasPrefix(root + "/") else { return }
        files(of: selection).open(String(path.dropFirst(root.count + 1)), in: root)
        page = .files
    }

    /// The files of the folder of the shown session, or back to it. False without a session.
    func toggleFiles() -> Bool {
        if page == .files {
            page = .agents
            host.takeKeyboard()
        } else {
            guard selection.flatMap({ items[$0] }) != nil else { return false }
            page = .files
        }
        return true
    }

    func files(of address: String) -> FileBrowser {
        if let browser = browsers[address] { return browser }
        let browser = FileBrowser()
        browsers[address] = browser
        return browser
    }

    // MARK: Changes

    /// What the folder of the shown session changes, or back to it. False without a repository.
    func toggleChanges() -> Bool {
        if page == .changes {
            page = .agents
            host.takeKeyboard()
        } else {
            guard branch != nil else { return false }
            page = .changes
        }
        return true
    }

    func review(of address: String) -> BranchReview {
        if let review = reviews[address] { return review }
        let review = BranchReview(marks: marks, guides: guides, notes: notes)
        reviews[address] = review
        return review
    }

    /// Opens the changes of the shown session on a file, by its path from the top of the worktree.
    func showChanges(of path: String) {
        guard let selection else { return }
        review(of: selection).choose(.file(path))
        page = .changes
    }

    /// Whether there is an agent in a session to give a text to.
    func canContinue(in address: String) -> Bool { isOnline && items[address]?.takesMessages == true }

    /// Gives the notes on the changes of a session to its agent. Without any, shows it to type in it.
    func continueReview(in address: String) async {
        guard canContinue(in: address) else { return }
        let review = review(of: address)
        guard !review.notesToSend.isEmpty else { return write(in: address) }
        await review.sendNotes { message throws(MessageDraft.Problem) in try await deliver(message, to: address) }
    }

    /// Shows the session `step` rows further in the current section, and goes round at both ends. False without any.
    func showSession(_ step: Int) -> Bool {
        let sessions = current.map(listed)?.sessions ?? []
        guard !sessions.isEmpty else { return false }
        let shown = selection.flatMap { sessions.firstIndex(of: $0) }
        show(
            session: sessions[
                shown.map { ($0 + step + sessions.count) % sessions.count } ?? (step > 0 ? 0 : sessions.count - 1)])
        return true
    }

    /// Shows the next session that waits for an answer. It looks in every section, from the shown session
    /// down, then from the top. False when no other one waits.
    func showNextWaiting() -> Bool {
        let sessions = sections.flatMap(\.sessions)
        let shown = selection.flatMap { sessions.firstIndex(of: $0) }
        let start = shown ?? current?.sessions.first.flatMap { sessions.firstIndex(of: $0) } ?? 0
        let next = (sessions[start...] + sessions[..<start]).first { $0 != selection && items[$0]?.status == .waiting }
        guard let next else { return false }
        show(session: next)
        return true
    }

    private static func section(holding address: String, in sections: [SpaceList.Section]) -> SpaceList.Section? {
        sections.first { $0.sessions.contains(address) }
    }

    /// The session that a section showed last. Nil when it is gone, even if another one has its
    /// address, or in another section now.
    private func lastSession(in section: SpaceList.Section) -> String? {
        guard let session = last.sessions[section.id], section.sessions.contains(session.address),
            sessions.terminals[session.address].map(LastShown.Session.init) == session
        else { return nil }
        return session.address
    }

    /// A session that goes away stays the last one of its section: no other takes its place.
    private func remember() {
        var new = last
        new.section = shown
        if let shown, let record = selection.flatMap({ sessions.terminals[$0] }) { new.sessions[shown] = .init(record) }
        guard new != last else { return }
        last = new
        if let lastFile { new.save(to: lastFile) }
    }

    /// Lists another section, with the session it showed last, or its first one when it never showed any.
    /// Picking the current one changes nothing: it must not open its session again.
    func show(section id: String) {
        guard id != current?.id, let section = sections.first(where: { $0.id == id }) else { return }
        shown = id
        selection = last.sessions[id] == nil ? listed(section).sessions.first : lastSession(in: section)
        followBranches()
        remember()
    }

    /// Starts an agent in a space, or the user's shell with no `argv`, then shows it to type in.
    func start(_ argv: [String] = [], in space: Space?) async throws {
        var labels = space.map { [SpaceList.label: $0.id] } ?? [:]
        if !argv.isEmpty { labels[TerminalRecord.agentLabel] = "yes" }
        try await start(Launch(argv: argv, folder: space?.folder ?? NSHomeDirectory(), labels: labels))
    }

    /// Starts an ended session again, in its folder, and puts the new one in its place.
    func startAgain(_ address: String) async throws {
        guard let record = sessions.terminals[address], !record.isLive else { return }
        try await start(Launch(again: record))
        try await connection?.remove(address)
    }

    private func start(_ launch: Launch) async throws {
        var launch = launch
        launch.environment = await shellVariables?.value ?? [:]
        guard let connection else { throw CoreError.disconnected }
        conversations.prepare(&launch)
        select(started: try await connection.run(launch).address)
    }

    private func select(started address: String) {
        guard sessions.terminals[address] != nil else {
            started = address
            return
        }
        started = nil
        typeOnSelect = address
        selection = address
    }

    /// An empty name gives the session the program's title again.
    func rename(_ address: String, to name: String) async throws {
        try await label(address, [SessionItem.titleLabel: name.trimmingCharacters(in: .whitespacesAndNewlines)])
    }

    /// Nil puts it in no space.
    func move(_ address: String, to space: Space?) async throws {
        try await label(address, [SpaceList.label: space?.id ?? ""])
    }

    /// Ends its program if it runs, removes the folder that Pavonis made for it when asked, then removes it from the
    /// list. A folder that cannot be removed leaves the session, ended, to try again.
    func close(_ address: String, removingWorktree: Bool = false) async throws {
        guard let connection else { throw CoreError.disconnected }
        if sessions.terminals[address]?.isLive == true {
            if let item = items[address], let journal = item.journal, let program = item.journalProgram {
                await conversations.stopWork(in: journal, of: program)
            }
            try await connection.kill(address)
        }
        // Asked again: work can have come since the question.
        if removingWorktree, let found = await folderToClose(of: address) {
            switch found {
            case .kept(let folder, let reason): throw TicketAgentProblem.folderKept(folder, reason)
            case .removable(let folder): try await repository(containing: folder).removeWorktree(folder)
            }
        }
        try await connection.remove(address)
    }

    private func label(_ address: String, _ labels: [String: String]) async throws {
        guard let connection else { throw CoreError.disconnected }
        try await connection.label(address, labels)
    }

    private func refreshSections() {
        let new = spaceList.sections(of: sessions.terminals.values, after: sections)
        if new != sections { sections = new }
        if let selection, sessions.terminals[selection] == nil { self.selection = nil }
        if let selection, let section = Self.section(holding: selection, in: new) {
            if shown != section.id { shown = section.id }
        } else if !new.contains(where: { $0.id == shown }) {
            // A stale id would make the list jump later, when a section of that id comes back.
            shown = new.first?.id
        }
        followBranches()
        remember()
        countLines()
    }

    /// Whether the user can ask to type in it now. The shown one must be open first.
    func canWrite(in address: String) -> Bool {
        isOnline && items[address]?.isLive == true && (address != selection || host.phase == .live)
    }

    func isWriting(in address: String) -> Bool { address == selection && host.access == .typing }

    /// Shows a session to type in it.
    func write(in address: String) {
        guard canWrite(in: address) else { return }
        // The session may be open to type in already, under another page.
        page = .agents
        if address == selection {
            setAccess(.typing)
            return host.takeKeyboard()
        }
        typeOnSelect = address
        selection = address
    }

    /// Sends the keys to the shown session, opened to type in if it is not yet. False when it cannot be.
    func typeInShown() -> Bool {
        guard let selection else { return false }
        if isWriting(in: selection) {
            page = .agents
            host.takeKeyboard()
            return true
        }
        guard canWrite(in: selection) else { return false }
        write(in: selection)
        return true
    }

    /// Opens the shown session again, to type in it or only to watch it. Typing can be stopped at any time.
    func setAccess(_ access: TerminalHost.Access) {
        // Also while the connection is lost, when the host is already back to watching.
        if access == .watching { (typingIn, isOnlyRead) = (nil, true) }
        guard host.access != access, host.phase == .live || access == .watching else { return }
        openSelection(access == .typing ? .typing : .watching)
    }

    private func openSelection(_ opening: TerminalHost.Opening, afterLoss: Bool = false) {
        let record = selection.flatMap { sessions.terminals[$0] }
        // A connection that comes back opens the session again under the page of the user.
        if opening == .typing, !afterLoss { page = .agents }
        isOnlyRead = opening == .watching
        typingIn = isOnlyRead ? nil : Program(record)
        guard let connection, let record else { return host.clear() }
        host.show(record, on: connection, opening, afterLoss: afterLoss)
    }

    /// Reads away from the main thread the branches that can be on screen: one reader for each folder, for as long as
    /// a session wants it.
    private func followBranches() {
        var sessions = (current?.sessions ?? []) + [selection].compactMap(\.self)
        // The activity page finds the ticket of an agent of any space by its branch.
        if page == .activity { sessions += sections.flatMap(\.agents) }
        let wanted = Set(sessions.compactMap { items[$0]?.path })
        for (path, reader) in branchReaders where !wanted.contains(path) {
            reader.cancel()
            branchReaders[path] = nil
            branches[path] = nil
        }
        for path in wanted where branchReaders[path] == nil {
            branchReaders[path] = Task { [weak self] in
                for await branch in GitBranch.changes(in: path) {
                    guard !Task.isCancelled else { return }
                    self?.branches[path] = branch
                }
            }
        }
    }

    // MARK: Activity

    var activity: Activity { Activity(sections: sections.map(listed), items: items) }

    /// The agents of every space, or back to the shown session.
    func toggleActivity() {
        if page == .activity {
            page = .agents
            host.takeKeyboard()
        } else {
            page = .activity
        }
    }

    /// Opens a session to type in it. When it cannot be typed in, shows it.
    func answer(_ address: String) {
        if canWrite(in: address) { write(in: address) } else { show(session: address) }
    }

    /// Shows a session, then what its folder changes.
    func showChanges(ofSession address: String) {
        selection = address
        page = .changes
    }

    /// Reads what the folders of the done agents change, one folder after the other, while the activity page is open.
    private func countLines() {
        guard page == .activity, counting == nil, uncounted != nil else { return }
        counting = Task { [weak self] in
            while !Task.isCancelled, let folder = self?.uncounted, let environment = await self?.gitEnvironment() {
                let changes = try? await BranchChanges.read(in: folder.path, environment: environment)
                // The page has closed: another task may already be counting for its next opening.
                guard !Task.isCancelled else { return }
                self?.counted[folder.path] = folder.end
                self?.lineCounts[folder.path] = changes.flatMap(LineCount.init)
            }
            // A cancelled task leaves `counting` to the one that may have taken its place.
            if !Task.isCancelled { self?.counting = nil }
        }
    }

    /// The next folder of a done agent that was not read since its last turn ended.
    private var uncounted: (path: String, end: Date)? {
        activity.done.lazy.map { (path: $0.item.path, end: $0.item.since ?? .distantPast) }
            .first { folder in self.counted[folder.path].map { $0 < folder.end } ?? true }
    }

    private func stopCounting() {
        counting?.cancel()
        counting = nil
        counted = [:]
    }

    // MARK: Tickets

    /// The space of a session. Nil outside any.
    func space(of address: String) -> Space? { Self.section(holding: address, in: sections)?.space }

    /// The ticket of a session, among those of the project of its space. Nil when there is none to show.
    func ticket(of address: String) -> TicketList.Row? {
        guard let item = items[address], let space = space(of: address), let entry = tickets.entries[space.id],
            let list = entry.list
        else { return nil }
        let branch = branches[item.path]
        return item.ticketChoice
            .number(branch: branch?.name, origin: branch?.origin, project: entry.settings.project)
            .flatMap(list.row)
    }

    /// The agents of the current section that are on a ticket.
    func agents(on iid: Int) -> [SessionItem] {
        (current?.agents ?? []).compactMap { items[$0] }.filter { ticket(of: $0.address)?.issue.iid == iid }
    }

    func choose(_ choice: TicketChoice, for address: String) async throws {
        try await label(address, [SessionItem.ticketLabel: choice.label])
    }

    /// The ticket beside the terminal of the shown session. Nil when it is hidden, and when the session has none.
    var ticketBeside: TicketList.Row? {
        guard let selection, items[selection]?.wantsTicketPanel == true else { return nil }
        return ticket(of: selection)
    }

    /// Shows or hides the ticket of a session beside its terminal. The core keeps it, as the name of the session.
    func setTicketPanel(_ isOpen: Bool, for address: String) async throws {
        try await label(address, [SessionItem.panelLabel: isOpen ? SessionItem.ticketPanel : ""])
    }

    /// The inbox of the current space, or back to the agents from it. False without a project.
    func toggleInbox() -> Bool {
        guard let space = currentSpace, let entry = tickets.entries[space.id] else { return false }
        if page == .tickets, entry.base == .inbox, entry.path.isEmpty {
            page = .agents
        } else {
            page = .tickets
            tickets.openInbox(in: space.id)
        }
        return true
    }

    /// Opens the page of a ticket or of a merge request of a space, in place of the one that was open.
    func show(_ opened: OpenPage, in space: Space) {
        page = .tickets
        if opened.request == nil { tickets.closePages(space.id) } else { tickets.openRequests(in: space.id) }
        tickets.open(opened, in: space.id)
    }

    /// The open merge request of the branch of a session, in the project of its space.
    func request(of address: String) -> MergeRequest? {
        guard let item = items[address], let space = space(of: address), let entry = tickets.entries[space.id],
            let branch = branches[item.path], let origin = branch.origin,
            entry.settings.project.isAt(remote: origin)
        else { return nil }
        return entry.list?.request(ofBranch: branch.name)
    }

    // MARK: An agent on a ticket

    /// What its sheet starts from. It reads the repository of the folder of the space and changes nothing.
    func prepareAgent(on row: TicketList.Row, in space: Space) async throws -> AgentDraft {
        let repository = try await repository(containing: space.folder)
        let issue = row.issue
        let usual = TicketAgent.branch(for: issue.iid, title: issue.title)
        let free = try await repository.free(
            branch: usual, folder: TicketAgent.folder(for: issue.iid, beside: repository.folder))
        let agent = TicketAgent(
            folder: (free.folder as NSString).abbreviatingWithTildeInPath, branch: free.branch,
            start: try await repository.startingPoint(), message: TicketAgent.message(for: issue))
        return AgentDraft(
            agent: agent, leftOut: try await repository.hasChanges() ? space.folder : nil,
            taken: free.branch == usual ? nil : usual)
    }

    /// Makes a branch and its folder for a ticket, starts an agent in it, then shows it to type in, with the ticket
    /// beside it. When it cannot, nothing is left behind, unless the core did not answer.
    func start(_ agent: TicketAgent, on iid: Int, in space: Space) async throws {
        // Before anything is made: without the core, nothing could run in it.
        guard isOnline else { throw CoreError.disconnected }
        guard let project = tickets.entries[space.id]?.settings.project else { throw TicketAgentProblem.noProject }
        let command = AgentCommand(text: agent.command)
        guard !command.argv.isEmpty else { throw TicketAgentProblem.noCommand }
        let repository = try await repository(containing: space.folder)
        let worktree = try await repository.addWorktree(
            at: (agent.folder.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath,
            branch: agent.branch.trimmingCharacters(in: .whitespaces),
            from: agent.start.trimmingCharacters(in: .whitespaces))
        // Lost while git was at work: nothing has been asked of the core.
        guard isOnline else {
            try await repository.undo(worktree)
            throw CoreError.disconnected
        }
        let labels = [
            SpaceList.label: space.id,
            TerminalRecord.agentLabel: "yes",
            SessionItem.ticketLabel: TicketChoice.ticket(iid, in: project).label,
            SessionItem.panelLabel: SessionItem.ticketPanel,
            SessionItem.worktreeLabel: worktree.folder,
        ]
        do {
            try await start(Launch(argv: command.argv(with: agent.message), folder: worktree.folder, labels: labels))
        } catch CoreError.remote(let kind, let message) {
            // The core said no: nothing runs there.
            try await repository.undo(worktree)
            throw CoreError.remote(kind: kind, message: message)
        } catch {
            throw TicketAgentProblem.unanswered(folder: worktree.folder, branch: worktree.branch)
        }
    }

    /// Where a ticket of this space can be sent to a cloud agent: the services that the settings file has for its project,
    /// without GitLab while the project allows no change.
    func cloudSources(for space: Space) -> [CloudFollowing.Source] {
        guard let settings = tickets.entries[space.id]?.settings else { return [] }
        return cloud.sources(of: settings.project).filter { settings.allowsWriting || $0.service != .gitLab }
    }

    /// Starts a cloud agent on a ticket, then shows its page. The first one of a service in a project needs `isConfirmed`.
    /// `message` is for Cursor, which reads nothing of the ticket itself.
    func startCloudAgent(
        on issue: Issue, with service: CloudService, saying message: String, in space: Space, isConfirmed: Bool
    ) async throws {
        guard let source = cloudSources(for: space).first(where: { $0.service == service }) else {
            throw TicketAgentProblem.noProject
        }
        guard isConfirmed || tickets.entries[space.id]?.settings.starts(service) == true else {
            throw TicketAgentProblem.notConfirmed
        }
        let agent =
            switch service {
            case .gitLab: try await cloud.start(.issue(issue.iid), in: source.id)
            case .cursor:
                try await cloud.start(
                    .prompt(message, startingRef: nil), named: Self.cloudName(of: issue), in: source.id)
            }
        tickets.confirmCloudAgents(of: service, in: space.id)
        page = .cloud(agent)
    }

    /// What an agent of Cursor on a ticket is called, as Cursor keeps nothing else of the ticket.
    static func cloudName(of issue: Issue) -> String { "#\(issue.iid) \(issue.title)" }

    /// What becomes of the folder that Pavonis made for a session, if it is closed now. Nil without one, and when it
    /// is gone.
    func folderToClose(of address: String) async -> Closing.Folder? {
        guard let folder = items[address]?.worktree else { return nil }
        do {
            switch try await Repository.state(of: folder, environment: await gitEnvironment()) {
            case .gone: return nil
            case .hasWork: return .kept(folder, .hasWork)
            case .clean: break
            }
        } catch {
            return .kept(folder, .unreadable(error.localizedDescription))
        }
        // After git: a session may have come meanwhile.
        return isInUse(folder, besides: address) ? .kept(folder, .shared) : .removable(folder)
    }

    /// Whether another running session was started in the folder or works in it now, or under it.
    private func isInUse(_ folder: String, besides address: String) -> Bool {
        func resolved(_ path: String) -> String { URL(filePath: path).resolvingSymlinksInPath().path }
        let folder = resolved(folder)
        return sessions.terminals.values.contains { record in
            record.address != address && record.isLive
                && [record.cwd, SessionItem.folder(of: record)].map(resolved).contains {
                    $0 == folder || $0.hasPrefix(folder + "/")
                }
        }
    }

    /// Git runs as in the user's terminal, with their PATH, for their hooks.
    func gitEnvironment() async -> [String: String] { await shellVariables?.value ?? [:] }

    private func repository(containing folder: String) async throws -> Repository {
        try await Repository(containing: folder, environment: await gitEnvironment())
    }
}
