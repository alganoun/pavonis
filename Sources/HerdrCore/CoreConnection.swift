import Foundation
import Synchronization

public enum CoreError: Error, Equatable, LocalizedError {
    case cannotConnect(path: String, errno: Int32)
    /// The core that comes with the app did not start.
    case cannotStart(String)
    case disconnected
    case unsupported(String)
    /// An error answered by Core, with its stable kind (`not_found`, `finished`, ...).
    case remote(kind: String, message: String)

    public var errorDescription: String? {
        switch self {
        case .cannotConnect(let path, let code):
            "Cannot reach Herdr Core at \(path): \(String(cString: strerror(code)))"
        case .cannotStart(let reason): reason
        case .disconnected: "The connection to Herdr Core was lost"
        case .unsupported(let what): "This Herdr Core does not support \(what)"
        case .remote(_, let message): message
        }
    }
}

/// What a watched terminal sends. A `resize` applies to everything that comes after it.
public enum StreamEvent: Sendable {
    case resize(Grid)
    case output(Data)
    /// Core closed the stream, mostly because the program ended.
    case closed(reason: String?)
    /// The connection was lost, or the core is stopping. Only the next connection tells what became of the program.
    case disconnected
}

/// A terminal being watched. It has no way to type or to resize: that is what makes lot 1 safe
/// to use on real sessions, whatever the terminal view tries to send.
public final class ObservedStream: Sendable {
    public let terminal: TerminalRecord
    private let channel: StreamChannel

    init(terminal: TerminalRecord, channel: StreamChannel) {
        self.terminal = terminal
        self.channel = channel
    }

    /// Tells Core that the view has taken these bytes, so that it can send more.
    public func consumed(_ bytes: Int) { channel.consumed(bytes) }

    public func close() { channel.close() }
}

/// A terminal to type in. Whatever is sent once the stream is over is dropped.
public final class InteractiveStream: Sendable {
    public let terminal: TerminalRecord
    private let channel: StreamChannel
    private let replyKind: Frame.Kind

    init(terminal: TerminalRecord, channel: StreamChannel, replyKind: Frame.Kind) {
        self.terminal = terminal
        self.channel = channel
        self.replyKind = replyKind
    }

    /// Tells Core that the view has taken these bytes, so that it can send more.
    public func consumed(_ bytes: Int) { channel.consumed(bytes) }

    public func close() { channel.close() }

    public func send(keys: Data) { channel.send(.data, keys) }

    /// What the terminal answers to a program by itself. Core must not take it for the user's activity,
    /// which decides whose size and colors count.
    public func reply(_ data: Data) { channel.send(replyKind, data) }

    public func resize(to grid: Grid) { channel.send(.resize, grid.payload) }

    public func focus(_ focused: Bool) { channel.send(.focus, Data([focused ? 1 : 0])) }
}

/// What every kind of stream needs. Each keeps it private: it can send anything, which a watched terminal must not.
final class StreamChannel: Sendable {
    private let number: UInt32
    private let connection: CoreConnection
    private let owed = Mutex(0)

    /// Core gives 256 KiB of credit per stream; returning it in pieces avoids a frame per chunk.
    private static let creditStep = 32 * 1024

    init(number: UInt32, connection: CoreConnection) {
        self.number = number
        self.connection = connection
    }

    func consumed(_ bytes: Int) {
        let due = owed.withLock { owed -> Int in
            owed += bytes
            guard owed >= Self.creditStep else { return 0 }
            defer { owed = 0 }
            return owed
        }
        if due > 0 { send(.credit, UInt32(due).littleEndianData) }
    }

    /// Core ends the connection on a frame above the limit, which a large paste can reach.
    func send(_ kind: Frame.Kind, _ payload: Data) {
        var frames = Data()
        var rest = payload
        while !rest.isEmpty {
            frames.append(Frame(channel: number, kind: kind, payload: rest.prefix(Frame.maxPayload)).encoded)
            rest = rest.dropFirst(Frame.maxPayload)
        }
        connection.write(frames, ifOpen: number)
    }

    func close() { connection.closeChannel(number) }
}

/// One framed connection to Herdr Core. Frames are read on a thread of their own and handed over in order.
public final class CoreConnection: Sendable {
    public typealias StreamHandler = @Sendable (StreamEvent) -> Void
    public typealias EventHandler = @Sendable (CoreEvent) -> Void

    private struct Pending {
        var resume: @Sendable (Result<Data, any Error>) -> Void
        /// Runs on the reading thread before the next frame is read, so that a stream's first bytes
        /// always find their handler.
        var onResult: (@Sendable (Data) -> Void)?
    }

    private struct State {
        var nextID = 1
        var pending: [Int: Pending] = [:]
        var streams: [UInt32: StreamHandler] = [:]
        var onDisconnect: (@Sendable () -> Void)?
        var automaticInput = false
        var closed = false
    }

    private let fd: Int32
    private let state = Mutex(State())
    private let writer = DispatchQueue(label: "pavonis.core.write", qos: .userInteractive)

    private init(fd: Int32) { self.fd = fd }

    // MARK: Connecting

    public static func connect(to endpoint: Endpoint) async throws -> (CoreConnection, HelloResult) {
        let connection = CoreConnection(fd: try openSocket(endpoint.socketPath))
        struct Params: Encodable { var framed = true; var generation = 1 }
        // Core answers `hello` as a plain line, then both sides switch to frames.
        do {
            connection.writePlain(try request(id: 0, method: "hello", params: Params()))
            let hello: HelloResult = try await withCheckedThrowingContinuation { done in
                let thread = Thread { connection.readLoop(hello: done) }
                thread.name = "pavonis.core.read"
                thread.qualityOfService = .userInteractive
                thread.start()
            }
            connection.state.withLock { $0.automaticInput = hello.features.contains("automatic_input") }
            return (connection, hello)
        } catch {
            connection.disconnect()
            throw error
        }
    }

    private static func openSocket(_ path: String) throws -> Int32 {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
            throw CoreError.cannotConnect(path: path, errno: ENAMETOOLONG)
        }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw CoreError.cannotConnect(path: path, errno: errno) }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard result == 0 else {
            let code = errno
            Darwin.close(fd)
            throw CoreError.cannotConnect(path: path, errno: code)
        }
        return fd
    }

    /// Ends the connection. Programs keep running in Core.
    public func disconnect() { shutdown(fd, SHUT_RDWR) }

    /// Runs once when the connection ends, at once if it already has.
    public func onDisconnect(_ handler: @escaping @Sendable () -> Void) {
        let already = state.withLock { state in
            if !state.closed { state.onDisconnect = handler }
            return state.closed
        }
        if already { handler() }
    }

    // MARK: Calls

    public func listTerminals() async throws -> [TerminalRecord] {
        try await call("terminal.list", NoParams(), as: ListResult.self).terminals
    }

    /// Starts a program in a new terminal. Its `created` event may come before or after the answer.
    public func run(_ launch: Launch) async throws -> TerminalRecord {
        struct Params: Encodable {
            var argv: [String]
            var cwd: String
            var labels: [String: String]
            var env: [String: String]
            var no_parent = true
        }
        return try await call(
            "terminal.run",
            Params(argv: launch.argv, cwd: launch.folder, labels: launch.labels, env: launch.environment),
            as: TerminalRecord.self)
    }

    /// Ends the program, and answers once it has ended.
    public func kill(_ terminal: String) async throws {
        _ = try await call("terminal.kill", Address(terminal: terminal), as: Ignored.self)
    }

    /// Removes a terminal whose program has ended.
    public func remove(_ terminal: String) async throws {
        _ = try await call("terminal.rm", Address(terminal: terminal), as: Ignored.self)
    }

    /// Sets labels; an empty value removes one.
    public func label(_ terminal: String, _ labels: [String: String]) async throws {
        struct Params: Encodable {
            var terminal: String
            var labels: [String: String]
        }
        _ = try await call("terminal.label", Params(terminal: terminal, labels: labels), as: Ignored.self)
    }

    /// Pastes a text in one piece, then presses Enter. Core first waits for the end of what a person types there, and
    /// refuses a program that waits for an answer, with the kind `blocked`.
    public func send(_ text: String, to terminal: String) async throws {
        struct Params: Encodable {
            var terminal: String
            var text: String
        }
        _ = try await call("terminal.send", Params(terminal: terminal, text: text), as: Ignored.self)
    }

    /// Presses the key that stops what the program does, and answers once Core saw an effect, or after 10 s.
    public func interrupt(_ terminal: String) async throws {
        _ = try await call("terminal.interrupt", Address(terminal: terminal), as: Ignored.self)
    }

    private struct Address: Encodable { var terminal: String }
    private struct Ignored: Decodable {}

    /// The terminals as they are now; every later change goes to `handler`, in order.
    public func subscribe(_ handler: @escaping EventHandler) async throws -> Snapshot {
        struct Opened: Decodable { var channel: UInt32 }
        return try await call("events.subscribe", NoParams(), as: Snapshot.self) { [weak self] data in
            guard let self, let channel = try? JSONDecoder().decode(Envelope<Opened>.self, from: data).result.channel
            else { return }
            let lines = LineBuffer()
            state.withLock {
                $0.streams[channel] = { [weak self] in
                    self?.receiveEvents($0, channel: channel, lines: lines, handler: handler)
                }
            }
        }
    }

    /// Events come as lines on a channel of their own, which needs credit like any other stream.
    private func receiveEvents(
        _ event: StreamEvent, channel: UInt32, lines: LineBuffer, handler: EventHandler
    ) {
        switch event {
        case .resize: break
        case .closed, .disconnected: disconnect()
        case .output(let data):
            for line in lines.append(data) {
                struct Head: Decodable { var method: String }
                do {
                    let method = try JSONDecoder().decode(Head.self, from: line).method
                    if let event = try CoreEvent.decode(method: method, message: line) { handler(event) }
                } catch {
                    // A change we cannot read must not leave the list silently wrong: start again.
                    return disconnect()
                }
            }
            send(.credit(channel: channel, bytes: UInt32(data.count)))
        }
    }

    /// Empty, at version 0, until a space is first written. A document that cannot be read throws.
    public func spaces() async throws -> StoredSpaces {
        struct Params: Encodable { var name: String }
        struct Document: Decodable {
            var value: SpaceList?
            var version: UInt64
        }
        let document = try await call("doc.get", Params(name: SpaceList.documentName), as: Document.self)
        return StoredSpaces(list: document.value ?? SpaceList(), version: document.version)
    }

    /// Applies `edit` to the list as it is now. When another writer got there first, the same edit is applied to
    /// what they wrote, so that no change is lost. Nothing is written when the edit changes nothing.
    @discardableResult
    public func editSpaces(_ edit: @Sendable (inout SpaceList) -> Void) async throws -> StoredSpaces {
        struct Params: Encodable {
            var name = SpaceList.documentName
            var value: SpaceList
            var version: UInt64
        }
        struct Written: Decodable { var version: UInt64 }
        while true {
            try Task.checkCancellation()
            var stored = try await spaces()
            let before = stored.list
            edit(&stored.list)
            guard stored.list != before else { return stored }
            do {
                let written = try await call(
                    "doc.set", Params(value: stored.list, version: stored.version), as: Written.self)
                return StoredSpaces(list: stored.list, version: written.version)
            } catch CoreError.remote("conflict", _) {
                continue
            }
        }
    }

    /// Watches a terminal without typing in it or changing its size.
    public func observe(
        _ terminal: String, history: Int = 0, handler: @escaping StreamHandler
    ) async throws -> ObservedStream {
        struct Params: Encodable {
            var terminal: String
            var cols = 80, rows = 24
            var history: Int
            var observe = true
            var resize_notifications = true
        }
        let (result, channel) = try await openStream(Params(terminal: terminal, history: history), handler: handler)
        guard result.resize_notifications == true else {
            channel.close()
            throw CoreError.unsupported("resize notifications")
        }
        return ObservedStream(terminal: result.terminal, channel: channel)
    }

    /// Opens a terminal to type in it, and gives it this size. With `resumed`, for a stream lost with its
    /// connection, the size waits until the user is active again: another viewer may have taken over.
    ///
    /// Core announces sizes only to those who watch, so `handler` gets no `resize`, nor the paint that follows one.
    /// To show the screen while its size changes, `observe` it too.
    public func attach(
        _ terminal: String, size: Grid, history: Int = 0, resumed: Bool = false, handler: @escaping StreamHandler
    ) async throws -> InteractiveStream {
        struct Params: Encodable {
            var terminal: String
            var cols: Int, rows: Int
            var history: Int
            var resumed: Bool
        }
        let (result, channel) = try await openStream(
            Params(terminal: terminal, cols: size.cols, rows: size.rows, history: history, resumed: resumed),
            handler: handler)
        // Both are needed: a core that does not know this kind of frame loses it without a word.
        let tagged = result.automatic_input == true && state.withLock { $0.automaticInput }
        return InteractiveStream(
            terminal: result.terminal, channel: channel, replyKind: tagged ? .automaticInput : .data)
    }

    private func openStream(
        _ params: some Encodable, handler: @escaping StreamHandler
    ) async throws -> (AttachResult, StreamChannel) {
        let result = try await call("terminal.attach", params, as: AttachResult.self) { [weak self] data in
            guard let channel = try? JSONDecoder().decode(Envelope<AttachResult>.self, from: data).result.channel
            else { return }
            self?.state.withLock { $0.streams[channel] = handler }
        }
        return (result, StreamChannel(number: result.channel, connection: self))
    }

    private struct NoParams: Encodable {}
    private struct Envelope<R: Decodable>: Decodable { var result: R }
    private struct Head: Decodable {
        struct Failure: Decodable {
            struct Info: Decodable { var kind: String? }
            var message: String
            var data: Info?
        }
        var id: Int?
        var error: Failure?
    }

    private struct Request<P: Encodable>: Encodable {
        var jsonrpc = "2.0"
        var id: Int
        var method: String
        var params: P
    }

    private static func request(id: Int, method: String, params: some Encodable) throws -> Data {
        try JSONEncoder().encode(Request(id: id, method: method, params: params))
    }

    /// Not public: what an app may ask for is the methods above. Tests use it to prepare a core.
    func call<R: Decodable>(
        _ method: String, _ params: some Encodable, as _: R.Type, onResult: (@Sendable (Data) -> Void)? = nil
    ) async throws -> R {
        let id = state.withLock { state in
            defer { state.nextID += 1 }
            return state.nextID
        }
        let message = try Self.request(id: id, method: method, params: params)
        let data: Data = try await withCheckedThrowingContinuation { done in
            let closed = state.withLock { state in
                if !state.closed { state.pending[id] = Pending(resume: { done.resume(with: $0) }, onResult: onResult) }
                return state.closed
            }
            if closed {
                done.resume(throwing: CoreError.disconnected)
            } else {
                send(Frame(channel: 0, kind: .data, payload: message))
            }
        }
        return try JSONDecoder().decode(Envelope<R>.self, from: data).result
    }

    // MARK: Writing

    func send(_ frame: Frame) { write(frame.encoded) }

    private func writePlain(_ message: Data) { write(message + Data([0x0A])) }

    private func write(_ data: Data) {
        // Holding self keeps the descriptor open until the write is over.
        writer.async { [self] in
            data.withUnsafeBytes { bytes in
                guard let start = bytes.baseAddress else { return }
                var sent = 0
                while sent < bytes.count {
                    let n = Darwin.write(fd, start + sent, bytes.count - sent)
                    if n > 0 { sent += n } else if errno != EINTR { return disconnect() }
                }
            }
        }
    }

    /// Queued under the lock, like the close below: nothing may follow a close that another thread sends.
    /// The number is enough to know the stream, since Core never gives one twice on a connection.
    func write(_ frames: Data, ifOpen channel: UInt32) {
        state.withLock { if $0.streams[channel] != nil { write(frames) } }
    }

    func closeChannel(_ channel: UInt32) {
        state.withLock {
            if $0.streams.removeValue(forKey: channel) != nil { send(Frame(channel: channel, kind: .close)) }
        }
    }

    // MARK: Reading

    private func readLoop(hello: CheckedContinuation<HelloResult, any Error>) {
        var hello: CheckedContinuation<HelloResult, any Error>? = hello
        var line = Data()
        var decoder = FrameDecoder()
        let size = 256 * 1024
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        defer { buffer.deallocate() }

        reading: while true {
            let n = Darwin.read(fd, buffer, size)
            if n < 0 && errno == EINTR { continue }
            guard n > 0 else { break }
            var bytes = UnsafeRawBufferPointer(start: buffer, count: n)
            if let waiting = hello {
                guard let end = bytes.firstIndex(of: 0x0A) else {
                    line.append(contentsOf: bytes)
                    continue
                }
                line.append(contentsOf: bytes[..<end])
                bytes = UnsafeRawBufferPointer(rebasing: bytes[(end + 1)...])
                hello = nil
                do {
                    if let failure = try JSONDecoder().decode(Head.self, from: line).error {
                        throw CoreError.remote(kind: failure.data?.kind ?? "", message: failure.message)
                    }
                    waiting.resume(returning: try JSONDecoder().decode(Envelope<HelloResult>.self, from: line).result)
                } catch {
                    waiting.resume(throwing: error)
                    break reading
                }
            }
            decoder.append(bytes)
            do {
                while let frame = try decoder.next() { receive(frame) }
            } catch { break }
        }
        hello?.resume(throwing: CoreError.disconnected)
        finish()
    }

    private func receive(_ frame: Frame) {
        guard frame.channel != 0 else {
            if frame.kind == .data { receiveMessage(frame.payload) }
            return
        }
        guard let handler = state.withLock({ $0.streams[frame.channel] }) else { return }
        switch frame.kind {
        case .data: handler(.output(frame.payload))
        case .resize: if let grid = Grid(payload: frame.payload) { handler(.resize(grid)) }
        case .close:
            state.withLock { $0.streams[frame.channel] = nil }
            struct Reason: Decodable { var reason: String? }
            let reason = try? JSONDecoder().decode(Reason.self, from: frame.payload).reason
            handler(reason == CoreEvent.coreStops ? .disconnected : .closed(reason: reason))
        default: break
        }
    }

    private func receiveMessage(_ message: Data) {
        guard let head = try? JSONDecoder().decode(Head.self, from: message) else { return }
        guard let id = head.id, let pending = state.withLock({ $0.pending.removeValue(forKey: id) }) else { return }
        if let failure = head.error {
            pending.resume(.failure(CoreError.remote(kind: failure.data?.kind ?? "", message: failure.message)))
        } else {
            pending.onResult?(message)
            pending.resume(.success(message))
        }
    }

    private func finish() {
        shutdown(fd, SHUT_RDWR)
        let (pending, streams, onDisconnect) = state.withLock { state in
            defer {
                state.closed = true
                state.pending = [:]
                state.streams = [:]
                state.onDisconnect = nil
            }
            return (state.pending.values.map(\.resume), Array(state.streams.values), state.onDisconnect)
        }
        for resume in pending { resume(.failure(CoreError.disconnected)) }
        for handler in streams { handler(.disconnected) }
        onDisconnect?()
    }

    deinit { Darwin.close(fd) }
}
