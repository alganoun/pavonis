import Foundation
import Synchronization

/// A WebSocket on the socket of a Codex server. The system has one too, but not on such a socket.
final class CodexSocket: Sendable {
    /// Each message, until the end of the connection.
    let messages: AsyncStream<Data>
    private let inbox: AsyncStream<Data>.Continuation
    private let queue = DispatchQueue(label: "pavonis.codex")
    private let state: Mutex<State>

    private struct State {
        var fd: Int32
        var source: (any DispatchSourceRead)?
        var frames = WebSocketFrames()
        var greeting = Data()
        var isOpen = false
        var opened: CheckedContinuation<Bool, Never>?
    }

    /// Nil when nothing answers there. Codex makes a link to a shorter path, as a socket takes 103 bytes at most.
    init?(_ path: String) {
        guard let real = realpath(path, nil) else { return nil }
        defer { free(real) }
        guard let address = SocketAddress(String(cString: real)) else { return nil }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        guard address.connect(fd) else {
            Darwin.close(fd)
            return nil
        }
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        // A server that no longer reads must not hold the queue for ever.
        var limit = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        (messages, inbox) = AsyncStream.makeStream()
        state = Mutex(State(fd: fd))
    }

    deinit { close() }

    /// False when it is not a WebSocket, or after 5 s without an answer.
    func open() async -> Bool {
        let fd = state.withLock { $0.fd }
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.read(fd) }
        source.setCancelHandler { Darwin.close(fd) }
        let key = Data((0..<16).map { _ in UInt8.random(in: 0...255) }).base64EncodedString()
        let hello =
            "GET / HTTP/1.1\r\nHost: localhost\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
            + "Sec-WebSocket-Key: \(key)\r\nSec-WebSocket-Version: 13\r\n\r\n"
        return await withCheckedContinuation { continuation in
            state.withLock {
                $0.source = source
                $0.opened = continuation
            }
            source.resume()
            queue.async { [weak self] in self?.write(Data(hello.utf8)) }
            queue.asyncAfter(deadline: .now() + 5) { [weak self] in
                if self?.state.withLock({ $0.isOpen }) == false { self?.close() }
            }
        }
    }

    func send(_ message: Data) {
        queue.async { [weak self] in self?.write(WebSocketFrames.frame(.text, message)) }
    }

    func close() {
        let opened = state.withLock { state in
            // Its cancel handler closes the socket. Without a source, nothing else does.
            if let source = state.source { source.cancel() } else if state.fd >= 0 { Darwin.close(state.fd) }
            defer { (state.source, state.fd, state.opened) = (nil, -1, nil) }
            return state.opened
        }
        opened?.resume(returning: false)
        inbox.finish()
    }

    // MARK: On the queue

    private func write(_ data: Data) {
        let fd = state.withLock { $0.fd }
        guard fd >= 0 else { return }
        if !SocketAddress.write(data, to: fd) { close() }
    }

    private func read(_ fd: Int32) {
        var buffer = [UInt8](repeating: 0, count: 65_536)
        let count = Darwin.read(fd, &buffer, buffer.count)
        if count < 0, errno == EINTR { return }
        guard count > 0 else { return close() }
        var new = Data(buffer[..<count])
        if state.withLock({ !$0.isOpen }) {
            let (rest, opened): (Data?, CheckedContinuation<Bool, Never>?) = state.withLock { state in
                state.greeting.append(new)
                guard let end = state.greeting.range(of: Data("\r\n\r\n".utf8)),
                    state.greeting.starts(with: Data("HTTP/1.1 101".utf8))
                else { return (nil, nil) }
                defer { (state.isOpen, state.greeting, state.opened) = (true, Data(), nil) }
                return (Data(state.greeting[end.upperBound...]), state.opened)
            }
            guard let rest else { return }
            opened?.resume(returning: true)
            new = rest
        }
        let received = state.withLock { state in
            state.frames.add(new)
            return state.frames.next()
        }
        guard let received else { return close() }
        for message in received {
            switch message.kind {
            case .text: inbox.yield(message.data)
            case .ping: write(WebSocketFrames.frame(.pong, message.data))
            case .close: return close()
            case .pong: break
            }
        }
    }
}

/// The messages of a WebSocket, made from the bytes that come.
struct WebSocketFrames {
    enum Kind: UInt8 { case text = 1, close = 8, ping = 9, pong = 10 }

    private var bytes = Data()
    /// The start of a message whose end is in the next frames.
    private var start = Data()

    mutating func add(_ data: Data) { bytes.append(data) }

    /// The messages that are whole. Nil for something else than a WebSocket.
    mutating func next() -> [(kind: Kind, data: Data)]? {
        var found: [(Kind, Data)] = []
        var place = bytes.startIndex
        while true {
            let left = bytes[place...]
            guard left.count >= 2 else { break }
            let (first, second) = (left[place], left[place + 1])
            var (size, header) = (Int(second & 0x7F), 2)
            if size > 125 {
                let count = size == 126 ? 2 : 8
                guard left.count >= 2 + count else { break }
                let long = left[(place + 2)..<(place + 2 + count)].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
                // A server does not send that much: these are not its frames.
                guard long < 1 << 31 else { return nil }
                (size, header) = (Int(long), 2 + count)
            }
            // Only a client hides what it sends.
            guard second & 0x80 == 0 else { return nil }
            guard left.count >= header + size else { break }
            let data = left[(place + header)..<(place + header + size)]
            place += header + size
            let isLast = first & 0x80 != 0
            switch first & 0x0F {
            case 0, 1, 2:
                start.append(data)
                if isLast {
                    found.append((.text, start))
                    start = Data()
                }
            case let code:
                guard let kind = Kind(rawValue: code) else { return nil }
                found.append((kind, Data(data)))
            }
        }
        bytes = Data(bytes[place...])
        return found
    }

    /// One frame of a client.
    static func frame(_ kind: Kind, _ data: Data) -> Data {
        var frame = Data([0x80 | kind.rawValue])
        switch data.count {
        case ...125: frame.append(0x80 | UInt8(data.count))
        case ...0xFFFF:
            frame.append(0x80 | 126)
            withUnsafeBytes(of: UInt16(data.count).bigEndian) { frame.append(contentsOf: $0) }
        default:
            frame.append(0x80 | 127)
            withUnsafeBytes(of: UInt64(data.count).bigEndian) { frame.append(contentsOf: $0) }
        }
        let mask = (0..<4).map { _ in UInt8.random(in: 0...255) }
        frame.append(contentsOf: mask)
        frame.append(contentsOf: data.enumerated().map { $1 ^ mask[$0 & 3] })
        return frame
    }
}
