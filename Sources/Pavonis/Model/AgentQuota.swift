import Foundation
import Programs

/// One quota window of an agent program: how much of it is used and when it starts again.
struct QuotaWindow: Equatable {
    enum Kind: Equatable {
        case fiveHours, week
        /// The week of one model only.
        case weekOf(String)
        /// Any other length, in minutes. Nil when the program does not say it.
        case other(minutes: Int?)
    }

    enum Level { case normal, close, critical }

    let kind: Kind
    let usedPercent: Int
    let resetsAt: Date?

    /// The thresholds of the meter of Claude Code.
    var level: Level { usedPercent >= 90 ? .critical : usedPercent >= 75 ? .close : .normal }
}

/// The program did not say its quota.
struct QuotaProblem: Error {}

/// Asks an agent program for its quota, without a session nor a message to a model, so it uses no token.
enum QuotaReader {
    /// The programs that are known to say it.
    static let agents: [AgentProgram] = [.claudeCode, .codex]

    private static let timeout = Duration.seconds(20)

    /// Empty when the program has no window, as with an API key.
    @concurrent static func read(_ agent: AgentProgram, environment: [String: String]) async throws -> [QuotaWindow] {
        guard let program = agent.path(in: environment["PATH"] ?? "") else { throw QuotaProblem() }
        // Always the same one: Claude Code can keep something for each folder it runs in.
        let folder = FileManager.default.temporaryDirectory.appending(path: "pavonis-quota")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if agent == .codex {
            let line = try await answer(
                of: program, ["app-server"], environment, input: codexRequest, folder: folder.path, timeout: timeout,
                where: isCodexAnswer)
            return try codexWindows(line)
        }
        // A question in the background must not update the program.
        let environment = environment.merging(["DISABLE_AUTOUPDATER": "1"]) { $1 }
        let said = try await output(of: program, claudeArguments, environment, folder: folder.path, timeout: timeout)
        return try claudeWindows(status: said.status, output: said.output)
    }

    private static func window(_ kind: QuotaWindow.Kind, _ percent: Double, _ resetsAt: Date?) -> QuotaWindow {
        // Bounded: `Int` stops the app on a number that it cannot hold.
        QuotaWindow(kind: kind, usedPercent: Int(min(max(percent, 0), 999).rounded()), resetsAt: resetsAt)
    }

    // MARK: Claude Code

    static let claudeArguments = [
        "-p", "/usage", "--safe-mode", "--tools", "", "--strict-mcp-config", "--no-session-persistence",
        "--output-format", "stream-json", "--verbose",
    ]

    /// One JSON message per line. The report of `/usage` is beside one of them, as `SDKUsageReport`.
    static func claudeWindows(status: Int32, output: String) throws -> [QuotaWindow] {
        struct Limit: Decodable {
            struct Scope: Decodable {
                struct Model: Decodable { let display_name: String? }
                let model: Model?
            }
            let kind: String
            let percent: Double?
            let resets_at: String?
            let scope: Scope?
        }
        struct Line: Decodable {
            struct Report: Decodable {
                struct Limits: Decodable { let limits: [Limit]? }
                let rate_limits: Limits?
            }
            let type: String?
            let is_error: Bool?
            let usage_report: Report?
        }
        guard status == 0 else { throw QuotaProblem() }
        let lines = output.split(separator: "\n")
            .compactMap { try? JSONDecoder().decode(Line.self, from: Data($0.utf8)) }
        guard let report = lines.lazy.compactMap(\.usage_report).first else {
            guard lines.contains(where: { $0.type == "result" && $0.is_error != true }) else { throw QuotaProblem() }
            return []
        }
        return (report.rate_limits?.limits ?? []).compactMap { limit in
            let kind: QuotaWindow.Kind? =
                switch limit.kind {
                case "session": .fiveHours
                case "weekly_all": .week
                case "weekly_scoped": limit.scope?.model?.display_name.map { .weekOf($0) }
                default: nil
                }
            guard let kind, let percent = limit.percent else { return nil }
            return window(kind, percent, limit.resets_at.flatMap(date))
        }
    }

    /// With or without a fraction of a second, which nobody needs here.
    private static func date(_ text: String) -> Date? {
        try? Date(text.replacing(/\.\d+/, with: ""), strategy: .iso8601)
    }

    // MARK: Codex

    /// What `codex app-server` is asked: who we are, then the limits of the account.
    static let codexRequest = """
        {"id":1,"method":"initialize","params":{"clientInfo":{"name":"pavonis","version":"1"}}}
        {"method":"initialized"}
        {"id":2,"method":"account/rateLimits/read"}

        """

    /// The answer to the second request. It also sends notices, and can ask things of its own.
    static func isCodexAnswer(_ line: String) -> Bool {
        struct Message: Decodable {
            let id: Int?
            let method: String?
        }
        let message = try? JSONDecoder().decode(Message.self, from: Data(line.utf8))
        return message?.id == 2 && message?.method == nil
    }

    /// Nil for no answer at all.
    static func codexWindows(_ line: String?) throws -> [QuotaWindow] {
        struct Answer: Decodable {
            struct Window: Decodable {
                let usedPercent: Double
                let windowDurationMins: Int?
                let resetsAt: Double?
            }
            struct Limits: Decodable { let primary, secondary: Window? }
            struct Result: Decodable { let rateLimits: Limits? }
            struct Failure: Decodable { let message: String? }
            let result: Result?
            let error: Failure?
        }
        guard let line, let answer = try? JSONDecoder().decode(Answer.self, from: Data(line.utf8)) else {
            throw QuotaProblem()
        }
        guard let result = answer.result else {
            // What it says with an API key, which has no window.
            guard answer.error?.message?.contains("chatgpt authentication required") == true else {
                throw QuotaProblem()
            }
            return []
        }
        return [result.rateLimits?.primary, result.rateLimits?.secondary].compactMap(\.self).map { said in
            let kind: QuotaWindow.Kind =
                switch said.windowDurationMins {
                case 300: .fiveHours
                case 10080: .week
                case let minutes: .other(minutes: minutes)
                }
            return window(kind, said.usedPercent, said.resetsAt.map { Date(timeIntervalSince1970: $0) })
        }
    }
}
