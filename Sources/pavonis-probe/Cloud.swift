import CloudAgents
import Foundation
import GitLab
import HerdrCore

/// Prints the cloud agents of each repository in the settings of this session, and gives the exit code.
func printCloudAgents(
    session: String, environment: [String: String] = ProcessInfo.processInfo.environment,
    tokens: any TokenStore = KeychainTokens()
) async -> Int32 {
    let file = URL(
        filePath: Endpoint.home(environment) + "/Library/Application Support/Pavonis/Cloud agents/\(session).json")
    let configs: [LabelConfig]
    do {
        configs = try LabelConfig.read(file)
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
    for config in configs {
        let title = "\(config.repository.project) on \(config.repository.host)"
        do {
            let project = try GitLabProject(host: config.repository.host, path: config.repository.project)
            guard let token = try tokens.token(for: project.host) else {
                complain("\(title): no token for \(project.host). Add it in Pavonis, \"Projet GitLab…\".")
                code = 1
                continue
            }
            let agents = try await GitLabLabelProvider(config: config, token: token).list()
            show("\(title): \(agents.count) \(agents.count == 1 ? "agent" : "agents")")
            for agent in agents {
                show("- #\(agent.id.key) \(agent.status.rawValue)  \(agent.name)")
                show("    \(agent.webURL.absoluteString)")
                if let url = agent.changeURL {
                    show("    merge request \(url.absoluteString)  branch \(agent.branch ?? "?")")
                }
                if let message = agent.lastMessage { show("    last message: \(message)") }
            }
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
    return code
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
