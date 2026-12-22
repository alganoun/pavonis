import Foundation
import Synchronization

/// A web server that lives in the process, for the answers that a real one hardly ever gives.
/// Its session never reaches the network: `URLProtocol` answers before.
/// Each server has a host of its own, as tests run in parallel.
public final class FakeServer: Sendable {
    public struct Request: Equatable, Sendable {
        public var method: String
        /// Still escaped, so that a project path is one part.
        public var path: String
        public var query: [String: String]
        /// As it was sent.
        public var rawQuery: String
        public var headers: [String: String]
        public var body: Data
    }

    public enum Answer: Sendable {
        /// Without a content type, `URLSession` keeps the answer until the first chunk.
        case reply(
            status: Int = 200, headers: [String: String] = ["Content-Type": "application/json"], body: Data = Data())
        /// The connection fails, as when the network is lost.
        case failure(URLError)
        /// Status 200, then chunks as they come, for server-sent events. The load ends when the stream does.
        case stream(AsyncThrowingStream<String, any Error>)
        /// Waits for the first answer of the stream, and gives that one.
        case later(AsyncStream<Answer>)

        public static func reply(status: Int = 200, body: String) -> Answer {
            .reply(status: status, body: Data(body.utf8))
        }
    }

    public let host = "\(UUID().uuidString.lowercased()).test"
    public let session: URLSession
    /// Every request, as it comes in.
    public let arrived: AsyncStream<Request>
    /// A request that its reader gave up before the end of the answer.
    public let cancelled: AsyncStream<Request>

    private let handler: @Sendable (Request) -> Answer
    private let received = Mutex<[Request]>([])
    private let arrivals: AsyncStream<Request>.Continuation
    fileprivate let cancellations: AsyncStream<Request>.Continuation

    public init(_ handler: @escaping @Sendable (Request) -> Answer) {
        self.handler = handler
        (arrived, arrivals) = AsyncStream.makeStream()
        (cancelled, cancellations) = AsyncStream.makeStream()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeProtocol.self]
        session = URLSession(configuration: configuration)
        registry.withLock { $0[host] = Weak(server: self) }
    }

    /// Gives the answers one after the other, and the last one again and again.
    public convenience init(answering answers: [Answer]) {
        let script = Script(answers)
        self.init { _ in script.next() ?? .reply() }
    }

    deinit {
        registry.withLock { $0[host] = nil }
    }

    public var baseURL: URL {
        guard let url = URL(string: "http://\(host)") else { preconditionFailure("\(host) is not a host") }
        return url
    }

    public var requests: [Request] { received.withLock { $0 } }

    fileprivate func answer(_ request: Request) -> Answer {
        let answer = handler(request)
        // Last, so that a test that sees the request knows that its answer is chosen.
        received.withLock { $0.append(request) }
        arrivals.yield(request)
        return answer
    }
}

private struct Weak: Sendable {
    weak var server: FakeServer?
}

private let registry = Mutex<[String: Weak]>([:])

private final class FakeProtocol: URLProtocol, @unchecked Sendable {
    private struct State {
        var server: FakeServer?
        var request: FakeServer.Request?
        var task: Task<Void, Never>?
        var done = false
    }

    private let state = Mutex(State())

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url
        guard let url, let server = registry.withLock({ $0[url.host() ?? ""]?.server }) else {
            return finish(failing: URLError(.cannotFindHost))
        }
        let received = FakeServer.Request(
            method: request.httpMethod ?? "GET", path: url.path(),
            query: Dictionary(
                (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map {
                    ($0.name, $0.value ?? "")
                },
                uniquingKeysWith: { $1 }),
            rawQuery: url.query(percentEncoded: true) ?? "", headers: request.allHTTPHeaderFields ?? [:],
            body: bodyOfRequest())
        state.withLock { ($0.server, $0.request) = (server, received) }
        give(server.answer(received))
    }

    private func give(_ answer: FakeServer.Answer) {
        switch answer {
        case .reply(let status, let headers, let body):
            respond(status: status, headers: headers)
            client?.urlProtocol(self, didLoad: body)
            finish()
        case .failure(let error):
            finish(failing: error)
        case .stream(let chunks):
            respond(status: 200, headers: ["Content-Type": "text/event-stream"])
            run { await $0.pump(chunks) }
        case .later(let answers):
            run { await $0.wait(for: answers) }
        }
    }

    private func run(_ work: @escaping @Sendable (Loading) async -> Void) {
        let task = Task { [loading = Loading(protocol: self)] in await work(loading) }
        state.withLock { $0.task = task }
    }

    /// The client is called from any thread, as `URLSession` does.
    private struct Loading: @unchecked Sendable {
        let `protocol`: FakeProtocol

        func wait(for answers: AsyncStream<FakeServer.Answer>) async {
            for await answer in answers {
                if !Task.isCancelled { `protocol`.give(answer) }
                return
            }
        }

        func pump(_ chunks: AsyncThrowingStream<String, any Error>) async {
            do {
                for try await chunk in chunks {
                    guard !Task.isCancelled else { return }
                    `protocol`.client?.urlProtocol(`protocol`, didLoad: Data(chunk.utf8))
                }
                if !Task.isCancelled { `protocol`.finish() }
            } catch {
                if !Task.isCancelled { `protocol`.finish(failing: error) }
            }
        }
    }

    override func stopLoading() {
        let (server, request, task, done) = state.withLock { ($0.server, $0.request, $0.task, $0.done) }
        task?.cancel()
        if !done, let request { server?.cancellations.yield(request) }
    }

    /// `URLSession` moves `httpBody` to a stream before the protocol sees it.
    private func bodyOfRequest() -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var body = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            body.append(contentsOf: buffer[..<count])
        }
        return body
    }

    private func respond(status: Int, headers: [String: String]) {
        guard
            let url = request.url,
            let response = HTTPURLResponse(
                url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)
        else { return }
        if let place = headers["Location"].flatMap(URL.init) {
            var next = request
            next.url = place
            client?.urlProtocol(self, wasRedirectedTo: next, redirectResponse: response)
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    }

    private func finish(failing error: (any Error)? = nil) {
        state.withLock { $0.done = true }
        if let error {
            client?.urlProtocol(self, didFailWithError: error)
        } else {
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}
