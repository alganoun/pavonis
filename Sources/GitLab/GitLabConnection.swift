import Foundation

/// What it takes to ask one project: where it is, the token that opens it and the way there. It sends the request that
/// it is given, so that what a request may be is said by who makes it: `GitLabReader` or `GitLabWriter`.
struct GitLabConnection: Sendable {
    typealias Answer = (data: Data, response: HTTPURLResponse)

    let project: GitLabProject
    let token: GitLabToken
    let session: URLSession

    var projectPath: String { "/projects/" + Self.escape(project.path) }

    func request(_ path: String, _ query: [String: String] = [:]) throws -> URLRequest {
        var address = project.api
        address.percentEncodedPath = "/api/v4" + path
        if !query.isEmpty { address.queryItems = query.map(URLQueryItem.init).sorted { $0.name < $1.name } }
        // Left as it is, GitLab would read a space.
        address.percentEncodedQuery = address.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = address.url else { throw GitLabProblem.projectNotFound }
        var request = URLRequest(url: url)
        request.setValue(token.secret, forHTTPHeaderField: "PRIVATE-TOKEN")
        return request
    }

    func send(_ request: URLRequest) async throws -> Answer {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request, delegate: StayHere())
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw GitLabProblem(error)
        }
        guard let response = response as? HTTPURLResponse else { throw GitLabProblem.notUnderstood }
        return (data, response)
    }

    func checked(_ answer: Answer) throws -> Answer {
        if let problem = GitLabProblem(answer.response, now: .now) { throw problem }
        return answer
    }

    func decode<V: Decodable>(_ data: Data) throws -> V {
        do { return try GitLabJSON.decoder().decode(V.self, from: data) } catch { throw GitLabProblem.notUnderstood }
    }

    /// `/` too: the path of a project is one part of the address.
    static func escape(_ path: String) -> String {
        path.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(["-", "_", ".", "~"])) ?? path
    }
}

/// Follows no redirection: `URLSession` would send the token to the new address, whatever its host.
public final class StayHere: NSObject, URLSessionTaskDelegate {
    public func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? { nil }
}
