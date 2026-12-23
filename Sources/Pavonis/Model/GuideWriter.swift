import Foundation
import Programs

/// What stops a guide.
enum GuideProblem: Error, Equatable {
    case noProgram(AgentProgram), tooLong, tooSlow, unreadable
    /// What the program says.
    case refused(String)
}

/// Asks an agent for a guide, once and without a session. The agent has no tool to change anything with, works in an
/// empty folder, and runs with none of the hooks, plugins and MCP servers of the user.
enum GuideWriter {
    /// The agents that are known to run that way.
    static let agents: [AgentProgram] = [.claudeCode, .codex]

    private static let timeout = Duration.seconds(300)

    @concurrent static func write(
        _ request: GuideRequest, with agent: AgentProgram, environment: [String: String]
    ) async throws -> ReviewGuide {
        guard request.file.patchSize <= GuideRequest.fileLimit else { throw GuideProblem.tooLong }
        guard let program = agent.path(in: environment["PATH"] ?? "") else { throw GuideProblem.noProgram(agent) }
        let folder = FileManager.default.temporaryDirectory.appending(path: "pavonis-guide-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        func run(_ arguments: [String], input: String? = nil) async throws -> (
            status: Int32, output: String, errors: String
        ) {
            // The clock of the limit, which goes on while the Mac sleeps.
            let start = ContinuousClock.now
            let answer = try await output(
                of: program, arguments, environment, input: input, folder: folder.path, timeout: timeout)
            guard ContinuousClock.now - start < timeout else { throw GuideProblem.tooSlow }
            return answer
        }

        let answer: GuideAnswer
        if agent == .codex {
            let schema = folder.appending(path: "schema.json")
            try Data(GuideAnswer.schema.utf8).write(to: schema)
            let list = try await run(["mcp", "list", "--json"] + codexWithout)
            guard list.status == 0 else { throw GuideProblem.refused(words(list.errors, list.status)) }
            let prompt = request.prompt
            var said = try await run(
                codexArguments(schema: schema.path, servers: try codexServers(list.output)), input: prompt)
            // It repeats the whole message there, which can have an « error » of its own.
            said.errors = said.errors.replacing(prompt, with: "")
            answer = try codexAnswer(said)
        } else {
            answer = try claudeAnswer(try await run(claudeArguments, input: request.prompt))
        }
        guard let guide = ReviewGuide(answer, to: request, by: agent) else { throw GuideProblem.unreadable }
        return guide
    }

    // MARK: Claude Code

    /// `--safe-mode` leaves out hooks, plugins, MCP servers and CLAUDE.md, and keeps the sign-in and the model.
    static let claudeArguments = [
        "-p", "--safe-mode", "--tools", "", "--strict-mcp-config", "--no-session-persistence", "--output-format",
        "json",
        "--json-schema", GuideAnswer.schema,
    ]

    static func claudeAnswer(_ said: (status: Int32, output: String, errors: String)) throws -> GuideAnswer {
        struct Result: Decodable {
            let is_error: Bool?
            let result: String?
            let structured_output: GuideAnswer?
        }
        let result = try? JSONDecoder().decode(Result.self, from: Data(said.output.utf8))
        guard said.status == 0, result?.is_error != true else {
            throw GuideProblem.refused(words(result?.result ?? said.errors, said.status))
        }
        guard let answer = result?.structured_output else { throw GuideProblem.unreadable }
        return answer
    }

    // MARK: Codex

    private static let codexWithout = ["shell_tool", "unified_exec", "apps", "plugins", "hooks"]
        .flatMap { ["--disable", $0] }

    static func codexArguments(schema: String, servers: [String]) -> [String] {
        ["exec", "--sandbox", "read-only", "--skip-git-repo-check", "--ephemeral", "--ignore-rules", "--no-subagents"]
            + codexWithout + ["-c", "web_search=\"disabled\""]
            // One by one: an empty table does not take away those of the user.
            + servers.flatMap { ["-c", "mcp_servers.\($0).enabled=false"] }
            + ["--color", "never", "--output-schema", schema, "-"]
    }

    /// The names of the MCP servers of the user. One that could not be turned off stops the guide.
    static func codexServers(_ list: String) throws -> [String] {
        struct Server: Decodable { let name: String }
        let names = try JSONDecoder().decode([Server].self, from: Data(list.utf8)).map(\.name)
        if let odd = names.first(where: { $0.wholeMatch(of: /[A-Za-z0-9_-]+/) == nil }) {
            throw GuideProblem.refused("Le serveur MCP « \(odd) » ne peut pas être coupé.")
        }
        return names
    }

    static func codexAnswer(_ said: (status: Int32, output: String, errors: String)) throws -> GuideAnswer {
        guard said.status == 0 else {
            let errors = said.errors.split(separator: "\n").filter { $0.lowercased().hasPrefix("error") }
            throw GuideProblem.refused(words(errors.last.map(String.init) ?? "", said.status))
        }
        guard let answer = try? JSONDecoder().decode(GuideAnswer.self, from: Data(said.output.utf8)) else {
            throw GuideProblem.unreadable
        }
        return answer
    }

    private static func words(_ text: String, _ status: Int32) -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "code \(status)" : String(text.prefix(300))
    }
}
