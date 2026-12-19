import Foundation
import Synchronization
import Testing

@testable import HerdrCore

/// How the connection behaves when the core is slow, refuses, or breaks. No Herdr Core needed.
@Suite(.timeLimit(.minutes(1))) struct ConnectionTests {
    private static let terminal =
        #"{"address":"t1","argv":["sh"],"cwd":"/","state":"live","cols":80,"rows":24,"labels":{}}"#

    private static func attached(_ id: Int, resizes: Bool = true) -> String {
        #"{"id":\#(id),"result":{"channel":5,"terminal":\#(terminal),"resize_notifications":\#(resizes),"#
            + #""automatic_input":false}}"#
    }

    @Test func readsAHelloThatComesInPieces() async throws {
        let core = try FakeCore { peer in
            try peer.hello()
            for byte in Data(FakeCore.Peer.welcome.utf8) { try peer.send(Data([byte])) }
            let id = try peer.call("terminal.list")
            try peer.send(#"{"id":\#(id),"result":{"terminals":[\#(Self.terminal)]}}"#)
            peer.waitUntilGone()
        }
        let (connection, hello) = try await CoreConnection.connect(to: core.endpoint)
        #expect(hello.version == "9.9.9")
        #expect(try await connection.listTerminals().map(\.address) == ["t1"])
        connection.disconnect()
    }

    @Test func reportsARefusedHello() async throws {
        let core = try FakeCore { peer in
            try peer.hello()
            let refusal =
                #"{"id":0,"error":{"code":-32000,"message":"too old","data":{"kind":"unsupported_generation"}}}"#
            try peer.send(Data((refusal + "\n").utf8))
            peer.waitUntilGone()
        }
        await #expect(throws: CoreError.remote(kind: "unsupported_generation", message: "too old")) {
            _ = try await CoreConnection.connect(to: core.endpoint)
        }
    }

    @Test func reportsACoreThatHangsUp() async throws {
        let silent = try FakeCore { try $0.hello() }
        await #expect(throws: CoreError.disconnected) { _ = try await CoreConnection.connect(to: silent.endpoint) }

        let leaving = try FakeCore { peer in
            try peer.welcome()
            _ = try peer.call("terminal.list")
        }
        let (connection, _) = try await CoreConnection.connect(to: leaving.endpoint)
        await #expect(throws: CoreError.disconnected) { _ = try await connection.listTerminals() }
    }

    @Test func refusesAPathTooLongForASocket() async {
        let path = "/" + String(repeating: "x", count: 200)
        await #expect(throws: CoreError.cannotConnect(path: path, errno: ENAMETOOLONG)) {
            _ = try await CoreConnection.connect(to: Endpoint(socketPath: path, session: "long"))
        }
    }

    /// Without size notifications the screen could be silently wrong.
    @Test func closesAStreamWithoutSizeNotifications() async throws {
        let closed = Mutex<UInt32?>(nil)
        let core = try FakeCore { peer in
            try peer.welcome()
            try peer.send(Self.attached(try peer.call("terminal.attach"), resizes: false))
            let frame = try peer.next()
            if frame.kind == .close { closed.withLock { $0 = frame.channel } }
            try peer.send(#"{"id":\#(try peer.call("terminal.list")),"result":{"terminals":[]}}"#)
            peer.waitUntilGone()
        }
        let (connection, _) = try await CoreConnection.connect(to: core.endpoint)
        await #expect(throws: CoreError.unsupported("resize notifications")) {
            _ = try await connection.observe("t1") { _ in }
        }
        _ = try await connection.listTerminals()
        #expect(closed.withLock { $0 } == 5)
        connection.disconnect()
    }

    @Test func returnsCreditInPieces() async throws {
        let credits = Mutex<[Frame]>([])
        let core = try FakeCore { peer in
            try peer.welcome()
            try peer.send(Self.attached(try peer.call("terminal.attach")))
            while let frame = try? peer.next() {
                guard frame.channel == 0 else { credits.withLock { $0.append(frame) }; continue }
                let call = try JSONDecoder().decode(FakeCore.Peer.Call.self, from: frame.payload)
                try peer.send(#"{"id":\#(call.id),"result":{"terminals":[]}}"#)
            }
        }
        let (connection, _) = try await CoreConnection.connect(to: core.endpoint)
        let stream = try await connection.observe("t1") { _ in }
        stream.consumed(20_000)
        _ = try await connection.listTerminals()
        #expect(credits.withLock { $0.isEmpty })
        stream.consumed(20_000)
        _ = try await connection.listTerminals()
        #expect(credits.withLock { $0 } == [.credit(channel: 5, bytes: 40_000)])
        connection.disconnect()
    }

    @Test func anUnreadableEventEndsTheConnection() async throws {
        let core = try FakeCore { peer in
            try peer.welcome()
            let id = try peer.call("events.subscribe")
            try peer.send(#"{"id":\#(id),"result":{"channel":3,"seq":1,"terminals":[\#(Self.terminal)]}}"#)
            try peer.send(#"{"method":"event","params":{"seq":"broken"}}"# + "\n", on: 3)
            peer.waitUntilGone()
        }
        let (connection, _) = try await CoreConnection.connect(to: core.endpoint)
        let (ended, end) = AsyncStream.makeStream(of: Void.self)
        connection.onDisconnect { end.finish() }
        _ = try? await connection.subscribe { _ in Issue.record("this event cannot be read") }
        for await _ in ended {}
        // Past the time limit, the next call would wait for good: this core no longer answers.
        try Task.checkCancellation()
        await #expect(throws: CoreError.disconnected) { _ = try await connection.listTerminals() }
    }
}
