import Foundation

public struct ProgramStatus: Codable, Equatable, Sendable {
    /// `idle`, `working`, `done`, `blocked`, `error`: the program's own word.
    public var state: String
    public var msg: String?
    public var app: String?
    public var kind: String?
    public var title: String?
}

public struct Foreground: Codable, Equatable, Sendable {
    public var pid: Int32
    public var name: String
    public var argv: [String]
    public var cwd: String
}

/// The part of Core's `Terminal` record that Pavonis uses. Other fields are ignored.
public struct TerminalRecord: Codable, Equatable, Sendable, Identifiable {
    public var address: String
    public var name: String?
    public var argv: [String]
    public var cwd: String
    public var state: String
    public var cols: Int
    public var rows: Int
    public var labels: [String: String]
    public var title: String?
    public var status: ProgramStatus?
    /// When the status word last changed, in milliseconds. Once a program that reported one has ended, when it ended.
    public var status_ms: Int?
    /// What the program says beside its status. Codex asks its first question there.
    public var records: [String: ProgramStatus]?
    /// It has said something at least once, even if it says nothing now.
    public var reported: Bool?
    public var foreground: Foreground?
    public var pid: Int?
    public var turn: Int?
    /// The terminal whose program started it.
    public var parent: String?
    public var reason: String?
    /// When it was started, in milliseconds. Addresses do not tell: `t1b` comes after `t19` and before `t20`.
    public var created_ms: Int?

    public var id: String { address }
    public var isLive: Bool { state == "live" }

    /// Set on what the user started as an agent, which is one before it says anything.
    public static let agentLabel = "pavonis.agent"

    /// An agent is started as one, or it reports what it does. One that quits stops reporting before it ends, and stays
    /// an agent. A shell is one only while an agent runs in it.
    public var isAgent: Bool {
        if labels[Self.agentLabel]?.isEmpty == false || status != nil || records?.isEmpty == false { return true }
        return reported == true && !isShell
    }

    /// An agent is there to read a message. In a shell, such as the one that comes in place of a lost agent, each line
    /// of the message would run as a command.
    public var takesMessages: Bool {
        guard isLive, isAgent else { return false }
        if status != nil { return true }
        guard let program = foreground?.name ?? argv.first.map({ ($0 as NSString).lastPathComponent }) else {
            return false
        }
        return !Self.shells.contains(program)
    }

    /// A shell to type in, not one that runs a command or a script.
    private var isShell: Bool {
        guard let program = argv.first else { return true }
        return Self.shells.contains((program as NSString).lastPathComponent)
            && argv.dropFirst().allSatisfy { $0.hasPrefix("-") }
    }

    public static let shells: Set = ["zsh", "bash", "fish", "sh", "dash", "ksh", "tcsh", "csh", "nu"]
}

/// What to start in a new terminal.
public struct Launch: Equatable, Sendable {
    /// Empty for the user's login shell.
    public var argv: [String]
    /// Absolute path.
    public var folder: String
    public var labels: [String: String]
    /// In place of Core's own variables.
    public var environment: [String: String]

    public init(
        argv: [String] = [], folder: String, labels: [String: String] = [:], environment: [String: String] = [:]
    ) {
        (self.argv, self.folder, self.labels, self.environment) = (argv, folder, labels, environment)
    }

    /// The same program again, in the same folder, with the same labels.
    public init(again record: TerminalRecord) {
        self.init(argv: record.argv, folder: record.cwd, labels: record.labels)
    }
}

public struct CoreIdentity: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
}

public struct HelloResult: Decodable, Sendable {
    public var core: CoreIdentity
    public var version: String?
    public var generation: Int
    public var features: [String]
    public var framed: Bool
}

public struct AttachResult: Decodable, Sendable {
    public var channel: UInt32
    public var terminal: TerminalRecord
    /// Both are absent from a core that does not know them, which means no.
    public var resize_notifications: Bool?
    public var automatic_input: Bool?
}

struct ListResult: Decodable { var terminals: [TerminalRecord] }

public struct Snapshot: Decodable, Sendable {
    public var seq: UInt64
    public var terminals: [TerminalRecord]
}

/// What `events.subscribe` sends after its first snapshot.
public enum CoreEvent: Sendable {
    case change(seq: UInt64, terminal: String?, Change)
    case heartbeat(seq: UInt64)
    /// We fell behind: replace everything with this.
    case missed(Snapshot)

    public enum Change: Sendable {
        case created(TerminalRecord), restarted(TerminalRecord)
        case lost(reason: String?), finished(reason: String?), removed
        case status(ProgramStatus?, records: [String: ProgramStatus]?, reported: Bool?, status_ms: Int?)
        case turn(Int), title(String), size(Grid)
        case labels([String: String], record: TerminalRecord?)
        case foreground(Foreground?)
        case document(name: String, version: UInt64, machine: String?)
        case other(String)
    }

    /// Why Core ends a program or closes a stream when it is itself being stopped.
    public static let coreStops = "server_stop"
}

extension CoreEvent {
    /// Decodes a notification, or returns nil for one that is not about events.
    static func decode(method: String, message: Data) throws -> CoreEvent? {
        struct Envelope<P: Decodable>: Decodable { var params: P }
        struct Seq: Decodable { var seq: UInt64 }
        let json = JSONDecoder()
        switch method {
        case "heartbeat": return .heartbeat(seq: try json.decode(Envelope<Seq>.self, from: message).params.seq)
        case "missed": return .missed(try json.decode(Envelope<Snapshot>.self, from: message).params)
        case "event": break
        default: return nil
        }

        struct Head: Decodable { var seq: UInt64; var type: String; var terminal: String?; var machine: String? }
        struct Body<D: Decodable>: Decodable { var data: D }
        func data<D: Decodable>(_: D.Type) throws -> D {
            let envelope = try json.decode(Envelope<Body<D>>.self, from: message)
            return envelope.params.data
        }
        struct End: Decodable { var reason: String? }
        struct StatusData: Decodable {
            var status: ProgramStatus?
            var records: [String: ProgramStatus]?
            var reported: Bool?
            var status_ms: Int?
        }
        struct TurnData: Decodable { var turn: Int }
        struct TitleData: Decodable { var title: String }
        struct SizeData: Decodable { var cols: Int; var rows: Int }
        struct LabelsData: Decodable { var labels: [String: String]; var record: TerminalRecord? }
        struct DocData: Decodable { var name: String; var version: UInt64 }

        let head = try json.decode(Envelope<Head>.self, from: message).params
        let change: Change =
            switch head.type {
            case "created": .created(try data(TerminalRecord.self))
            case "restarted": .restarted(try data(TerminalRecord.self))
            case "lost": .lost(reason: try data(End.self).reason)
            case "finished": .finished(reason: try data(End.self).reason)
            case "removed": .removed
            case "status":
                try {
                    let d = try data(StatusData.self)
                    return .status(d.status, records: d.records, reported: d.reported, status_ms: d.status_ms)
                }()
            case "turn": .turn(try data(TurnData.self).turn)
            case "title": .title(try data(TitleData.self).title)
            case "labels":
                try {
                    let d = try data(LabelsData.self)
                    return .labels(d.labels, record: d.record)
                }()
            case "size":
                try {
                    let d = try data(SizeData.self)
                    return .size(Grid(cols: d.cols, rows: d.rows))
                }()
            case "foreground": .foreground(try data(Foreground?.self))
            case "doc":
                try {
                    let d = try data(DocData.self)
                    return .document(name: d.name, version: d.version, machine: head.machine)
                }()
            default: .other(head.type)
            }
        return .change(seq: head.seq, terminal: head.terminal, change)
    }
}
