import CloudAgents
import FakeServer
import Foundation

/// What a fake provider needs to speak HTTP to a `FakeServer`, with the results in the words of the protocol.
struct Fetch: Sendable {
    let server: FakeServer

    func request(_ method: String, _ path: String, query: [String: String] = [:], body: [String: String]? = nil)
        -> URLRequest
    {
        let items = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        var request = URLRequest(url: server.baseURL.appending(path: path).appending(queryItems: items))
        request.httpMethod = method
        if let body, let data = try? JSONEncoder().encode(body) {
            request.httpBody = data
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    func send(_ method: String, _ path: String, query: [String: String] = [:], body: [String: String]? = nil)
        async throws(CloudAgentError) -> Data
    {
        do {
            let (data, response) = try await server.session.data(
                for: request(method, path, query: query, body: body))
            try check(response)
            return data
        } catch let error as CloudAgentError {
            throw error
        } catch {
            throw unreachable(error)
        }
    }

    func check(_ response: URLResponse) throws(CloudAgentError) {
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw .badAnswer("not HTTP") }
        switch status {
        case 200..<300: return
        case 401, 403: throw .notAllowed
        case 404: throw .notFound
        default: throw .badAnswer("HTTP \(status)")
        }
    }

    func unreachable(_ error: any Error) -> CloudAgentError { .unreachable(error.localizedDescription) }

    func decode<T: Decodable>(_ type: T.Type, from data: Data) throws(CloudAgentError) -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        do { return try decoder.decode(type, from: data) } catch { throw .badAnswer("\(error)") }
    }
}
