import CloudAgents
import Foundation
import GitLab
import HerdrCore

/// Prints the cloud agents of each repository in the settings of this session, and gives the exit code.
func printCloudAgents(
    session: String, environment: [String: String] = ProcessInfo.processInfo.environment,
    tokens: any TokenStore = KeychainTokens(), keys: any TokenStore = KeychainTokens(service: CursorProvider.service)
) async -> Int32 {
    let file = CloudSettings.file(session: session, home: Endpoint.home(environment))
    let settings: [CloudSettings]
    do {
        settings = try CloudSettings.read(file)
    } catch CocoaError.fileReadNoSuchFile {
        complain("no settings file: \(file.path)")
        return 1
    } catch let error as DecodingError {
        complain("\(file.path): \(mistake(in: error))")
        return 1
    } catch {
        complain("\(file.path): \(error.localizedDescription)")
        return 1
    }

    var code: Int32 = 0
    for config in settings.compactMap(\.labels) {
        let title = "\(config.repository.project) on \(config.repository.host)"
        do {
            let project = try GitLabProject(host: config.repository.host, path: config.repository.project)
            guard let token = try tokens.token(for: project.host) else {
                complain("\(title): no token for \(project.host). Add it in Pavonis, \"GitLab project…\".")
                code = 1
                continue
            }
            show(try await GitLabLabelProvider(config: config, token: token).list(), in: title)
        } catch let mistake as GitLabProject.Mistake {
            complain("\(title): the \(mistake == .path ? "project" : "host") in the settings cannot be used")
            code = 1
        } catch let problem as GitLabProblem {
            complain("\(title): cannot read the token (\(problem))")
            code = 1
        } catch {
            complain("\(title): \(error.localizedDescription)")
            code = 1
        }
    }

    let withCursor = settings.filter { $0.cursor != nil }
    guard !withCursor.isEmpty else { return code }
    do {
        guard let key = try keys.token(for: CursorProvider.account()) else {
            complain("Cursor: no key in the Keychain")
            return 1
        }
        let repositories = Dictionary(
            withCursor.compactMap { entry in entry.cursor.map { (entry.repository, $0) } }, uniquingKeysWith: { $1 })
        let agents = try await CursorProvider(repositories: repositories, key: key).list()
        for repository in Set(withCursor.map(\.repository)).sorted(by: { $0.project < $1.project }) {
            show(
                agents.filter { $0.repository == repository },
                in: "\(repository.project) on \(repository.host), by Cursor")
        }
    } catch let problem as GitLabProblem {
        complain("Cursor: cannot read the key (\(problem))")
        return 1
    } catch {
        complain("Cursor: \(error.localizedDescription)")
        return 1
    }
    return code
}

private func show(_ agents: [CloudAgent], in title: String) {
    show("\(title): \(agents.count) \(agents.count == 1 ? "agent" : "agents")")
    for agent in agents {
        show("- \(agent.id.service == .gitLab ? "#" : "")\(agent.id.key) \(agent.status.rawValue)  \(agent.name)")
        show("    \(agent.webURL.absoluteString)")
        if let url = agent.changeURL {
            show("    merge request \(url.absoluteString)  branch \(agent.branch ?? "?")")
        }
        if let message = agent.lastMessage { show("    last message: \(message.text)") }
    }
}

/// On one line, without control characters: much of it comes from the server, and a terminal would obey them.
private func oneLine(_ text: String) -> String {
    String(
        String.UnicodeScalarView(
            text.unicodeScalars.map {
                $0.properties.generalCategory == .control || CharacterSet.newlines.contains($0) ? " " : $0
            }))
}

private func show(_ line: String) { print(oneLine(line)) }

private func complain(_ line: String) {
    FileHandle.standardError.write(Data("pavonis-probe: \(oneLine(line))\n".utf8))
}

/// Which key of the file is wrong, and why.
private func mistake(in error: DecodingError) -> String {
    let (path, reason): ([any CodingKey], String) =
        switch error {
        case .keyNotFound(let key, let context): (context.codingPath + [key], "Is missing")
        case .typeMismatch(_, let context), .valueNotFound(_, let context), .dataCorrupted(let context):
            (context.codingPath, context.debugDescription)
        @unknown default: ([], "\(error)")
        }
    let key = path.map { key in key.intValue.map { "[\($0)]" } ?? ".\(key.stringValue)" }.joined()
    return key.isEmpty ? reason : "\(key): \(reason)"
}
