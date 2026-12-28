import Foundation
import Synchronization

/// Where the hooks of Claude Code bring their questions: a socket beside the journals. Each question has a connection of
/// its own, so an answer can only reach the one that it was given to.
public final class QuestionDesk: Sendable {
    public enum Event: Equatable, Sendable {
        case asked(HeldQuestion)
        /// Its hook has ended, answered or not.
        case ended(HeldQuestion)
    }

    /// Beside the journals.
    public static let socketName = "answers"

    private struct Hook {
        var said = Data()
        var question: HeldQuestion?
        /// Answered or left to the terminal.
        var isOver = false
        var source: any DispatchSourceRead
    }

    private struct State {
        var hooks: [Int32: Hook] = [:]
        var listener: (any DispatchSourceRead)?
    }

    public let events: AsyncStream<Event>
    private let inbox: AsyncStream<Event>.Continuation
    private let state = Mutex(State())
    private let queue = DispatchQueue(label: "pavonis.questions")

    /// Nil when it cannot listen there: another Pavonis does, or the path is too long for a socket. The questions are then
    /// only in the terminal.
    public init?(in folder: URL) {
        let path = folder.appending(path: Self.socketName).path
        guard let address = Self.address(path), !Self.isTaken(address) else { return nil }
        unlink(path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        guard Self.with(address, { Darwin.bind(fd, $0, $1) }) == 0, listen(fd, 16) == 0 else {
            Darwin.close(fd)
            return nil
        }
        Self.keepFromPrograms(fd)
        (events, inbox) = AsyncStream.makeStream()
        let listener = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        listener.setEventHandler { [weak self] in self?.accept(on: fd) }
        listener.setCancelHandler { Darwin.close(fd) }
        state.withLock { $0.listener = listener }
        listener.resume()
    }

    deinit { close() }

    /// Leaves every question to the terminal.
    public func close() {
        state.withLock { state in
            state.listener?.cancel()
            state.listener = nil
            for hook in state.hooks.values { hook.source.cancel() }
            state.hooks = [:]
        }
        inbox.finish()
    }

    /// False when its hook no longer waits, or for an answer that does not fit the question.
    public func answer(_ question: HeldQuestion, _ answer: HeldQuestion.Answer) -> Bool {
        guard let output = question.output(answer) else { return false }
        return end(question, with: output)
    }

    /// Ends its hook without an answer: the question stays in the terminal.
    public func leave(_ question: HeldQuestion) { _ = end(question, with: Data()) }

    private func end(_ question: HeldQuestion, with output: Data) -> Bool {
        state.withLock { state in
            guard let fd = state.hooks.first(where: { $0.value.question?.id == question.id })?.key,
                state.hooks[fd]?.isOver == false
            else { return false }
            state.hooks[fd]?.isOver = true
            // The hook reads all the time. Its end closes the connection.
            queue.async { [self] in
                guard waits(fd, with: question) else { return }
                Self.write(output, to: fd)
                shutdown(fd, SHUT_WR)
            }
            return true
        }
    }

    /// Whether the connection is still the one of this question: a number can be given again.
    private func waits(_ fd: Int32, with question: HeldQuestion) -> Bool {
        state.withLock { $0.hooks[fd]?.question?.id == question.id }
    }

    // MARK: On the queue

    private func accept(on listener: Int32) {
        let fd = Darwin.accept(listener, nil, nil)
        guard fd >= 0 else { return }
        Self.keepFromPrograms(fd)
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.read(fd) }
        source.setCancelHandler { Darwin.close(fd) }
        state.withLock { $0.hooks[fd] = Hook(source: source) }
        source.resume()
    }

    private func read(_ fd: Int32) {
        var buffer = [UInt8](repeating: 0, count: 65_536)
        let count = Darwin.read(fd, &buffer, buffer.count)
        if count < 0, errno == EINTR { return }
        guard count > 0 else {
            let hook = state.withLock { $0.hooks.removeValue(forKey: fd) }
            hook?.source.cancel()
            if let question = hook?.question { inbox.yield(.ended(question)) }
            return
        }
        let asked: HeldQuestion? = state.withLock { state in
            guard var hook = state.hooks[fd], hook.question == nil, !hook.isOver else { return nil }
            // Only what is new can have the end of the line.
            let end = buffer[..<count].firstIndex(of: UInt8(ascii: "\n"))
            hook.said.append(contentsOf: buffer[..<(end ?? count)])
            if end != nil {
                hook.question = HeldQuestion(line: String(decoding: hook.said, as: UTF8.self))
                hook.said = Data()
                if hook.question == nil {
                    hook.isOver = true
                    shutdown(fd, SHUT_WR)
                }
            }
            state.hooks[fd] = hook
            return hook.question
        }
        if let asked { inbox.yield(.asked(asked)) }
    }

    private static func write(_ data: Data, to fd: Int32) {
        data.withUnsafeBytes { bytes in
            guard let start = bytes.baseAddress else { return }
            var sent = 0
            while sent < bytes.count {
                let count = Darwin.write(fd, start + sent, bytes.count - sent)
                if count > 0 { sent += count } else if errno != EINTR { return }
            }
        }
    }

    // MARK: Its address

    /// A program that Pavonis starts must not keep a question open after it.
    private static func keepFromPrograms(_ fd: Int32) { _ = fcntl(fd, F_SETFD, FD_CLOEXEC) }

    private static func address(_ path: String) -> sockaddr_un? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        return address
    }

    private static func with(
        _ address: sockaddr_un, _ body: (UnsafePointer<sockaddr>, socklen_t) -> Int32
    ) -> Int32 {
        withUnsafePointer(to: address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                body($0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
    }

    /// Someone answers there. What a Pavonis that crashed left does not.
    private static func isTaken(_ address: sockaddr_un) -> Bool {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { Darwin.close(fd) }
        return with(address) { connect(fd, $0, $1) } == 0
    }
}
