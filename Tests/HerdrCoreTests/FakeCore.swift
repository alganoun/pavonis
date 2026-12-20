import Foundation
import Testing

@testable import HerdrCore

/// A core that follows a script, for the answers that a real one hardly ever gives.
struct FakeCore {
    let endpoint: Endpoint

    /// Accepts one connection and runs `script` with it on a thread of its own.
    init(_ script: @escaping @Sendable (Peer) throws -> Void) throws {
        // Short on purpose: the path of a socket holds 104 bytes at most.
        let path = NSTemporaryDirectory() + "pv-\(UUID().uuidString.prefix(8)).sock"
        endpoint = Endpoint(socketPath: path, session: "fake")
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        try #require(path.utf8.count < MemoryLayout.size(ofValue: address.sun_path))
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: Array(path.utf8)) }
        let listener = socket(AF_UNIX, SOCK_STREAM, 0)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(listener, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        try #require(listener >= 0 && bound == 0 && listen(listener, 1) == 0)
        Thread.detachNewThread {
            let fd = accept(listener, nil, nil)
            close(listener)
            unlink(path)
            guard fd >= 0 else { return }
            var on: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
            let peer = Peer(fd: fd)
            do { try script(peer) } catch { Issue.record(error) }
            close(fd)
        }
    }

    /// The core's end of the connection.
    final class Peer {
        struct Gone: Error {}
        struct Call: Decodable { var id: Int; var method: String }

        private let file: FileHandle
        private var decoder = FrameDecoder()
        private var buffer = [UInt8](repeating: 0, count: 64 * 1024)

        init(fd: Int32) { file = FileHandle(fileDescriptor: fd, closeOnDealloc: false) }

        func send(_ bytes: Data) throws { try file.write(contentsOf: bytes) }
        func send(_ text: String, on channel: UInt32 = 0) throws {
            try send(Frame(channel: channel, kind: .data, payload: Data(text.utf8)).encoded)
        }

        func next() throws -> Frame {
            while true {
                if let frame = try decoder.next() { return frame }
                let count = Darwin.read(file.fileDescriptor, &buffer, buffer.count)
                guard count > 0 else { throw Gone() }
                decoder.append(buffer[..<count])
            }
        }

        /// The next call, with `method` checked.
        func call(_ method: String) throws -> Int {
            let call = try JSONDecoder().decode(Call.self, from: try next().payload)
            #expect(call.method == method)
            return call.id
        }

        /// The client's `hello`, which is a plain line.
        func hello() throws {
            var line = Data()
            while line.last != 0x0A {
                guard let byte = try file.read(upToCount: 1), !byte.isEmpty else { throw Gone() }
                line.append(byte)
            }
            #expect(try JSONDecoder().decode(Call.self, from: line).method == "hello")
        }

        static func welcome(features: [String] = []) -> String {
            #"{"jsonrpc":"2.0","id":0,"result":{"core":{"id":"c","name":"fake"},"version":"9.9.9","#
                + #""generation":1,"features":\#(features),"framed":true}}"# + "\n"
        }

        func welcome(features: [String] = []) throws {
            try hello()
            try send(Data(Self.welcome(features: features).utf8))
        }

        func waitUntilGone() { while (try? next()) != nil {} }
    }
}
