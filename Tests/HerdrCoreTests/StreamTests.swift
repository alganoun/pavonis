import Foundation
import Synchronization
import Testing

@testable import HerdrCore

/// What the core receives from a stream, frame by frame. No Herdr Core needed.
@Suite(.timeLimit(.minutes(1))) struct StreamTests {
    private struct Call: Decodable {
        struct Params: Decodable, Equatable {
            var terminal: String?
            var cols: Int?, rows: Int?, history: Int?
            var observe: Bool?, resumed: Bool?
        }
        var id: Int
        var method: String
        var params: Params
    }

    private final class Received: Sendable {
        let frames = Mutex<[Frame]>([])
        let attached = Mutex<[Call.Params]>([])
    }

    /// Connects to a core that opens channels 1, 2, 3... and closes the one where `exit` or `stop` is typed, as when the
    /// program ends or when the core is stopped.
    /// `confirmed` is its word on automatic input when a stream opens, if it has one.
    private static func connect(
        features: [String] = [], confirmed: Bool? = nil
    ) async throws -> (CoreConnection, Received) {
        let received = Received()
        let core = try FakeCore { peer in
            try peer.welcome(features: features)
            var channel = 0
            while let frame = try? peer.next() {
                guard frame.channel == 0 else {
                    received.frames.withLock { $0.append(frame) }
                    let reasons = [Data("exit".utf8): "exited", Data("stop".utf8): "server_stop"]
                    if let reason = reasons[frame.payload] {
                        let payload = Data(#"{"reason":"\#(reason)"}"#.utf8)
                        try peer.send(Frame(channel: frame.channel, kind: .close, payload: payload).encoded)
                    }
                    continue
                }
                let call = try JSONDecoder().decode(Call.self, from: frame.payload)
                guard call.method == "terminal.attach" else {
                    try peer.send(#"{"id":\#(call.id),"result":{"terminals":[]}}"#)
                    continue
                }
                received.attached.withLock { $0.append(call.params) }
                channel += 1
                let automatic = confirmed.map { #","automatic_input":\#($0)"# } ?? ""
                try peer.send(
                    #"{"id":\#(call.id),"result":{"channel":\#(channel),"terminal":\#(ConnectionTests.terminal),"#
                        + #""resize_notifications":\#(call.params.observe == true)\#(automatic)}}"#)
            }
        }
        return (try await CoreConnection.connect(to: core.endpoint).0, received)
    }

    /// Frames go out in order: once Core has answered a call, it has received everything sent before.
    private static func frames(_ received: Received, from connection: CoreConnection) async throws -> [Frame] {
        _ = try await connection.listTerminals()
        return received.frames.withLock { $0 }
    }

    private static func sendEverything(on stream: InteractiveStream) {
        stream.send(keys: Data("late".utf8))
        stream.reply(Data("late".utf8))
        stream.resize(to: Grid(cols: 90, rows: 30))
        stream.focus(true)
        stream.consumed(100_000)
        stream.close()
    }

    @Test func onlyWatchingAsksToObserve() async throws {
        let (connection, received) = try await Self.connect()
        _ = try await connection.observe("t1") { _ in }
        _ = try await connection.attach("t1", size: Grid(cols: 100, rows: 30), history: 50, resumed: true) { _ in }
        let attached = received.attached.withLock { $0 }
        #expect(attached.first?.observe == true)
        #expect(attached.last == .init(terminal: "t1", cols: 100, rows: 30, history: 50, observe: nil, resumed: true))
        connection.disconnect()
    }

    @Test func keysSizeAndFocusGoToTheirOwnChannel() async throws {
        let (connection, received) = try await Self.connect()
        let one = try await connection.attach("t1", size: Grid(cols: 80, rows: 24)) { _ in }
        let two = try await connection.attach("t1", size: Grid(cols: 80, rows: 24)) { _ in }
        two.send(keys: Data("ls\r".utf8))
        one.resize(to: Grid(cols: 300, rows: 40))
        two.focus(true)
        two.focus(false)
        #expect(
            try await Self.frames(received, from: connection) == [
                Frame(channel: 2, kind: .data, payload: Data("ls\r".utf8)),
                Frame(channel: 1, kind: .resize, payload: Data([0x2C, 0x01, 40, 0])),
                Frame(channel: 2, kind: .focus, payload: Data([1])),
                Frame(channel: 2, kind: .focus, payload: Data([0])),
            ])
        connection.disconnect()
    }

    @Test(
        arguments: [
            (["automatic_input"], true, Frame.Kind.automaticInput),
            (["automatic_input"], false, .data),
            (["automatic_input"], nil, .data),
            (["resize_notifications"], true, .data),
        ] as [([String], Bool?, Frame.Kind)])
    func repliesAreTaggedOnlyWhenBothHalvesAgree(features: [String], confirmed: Bool?, kind: Frame.Kind) async throws {
        let (connection, received) = try await Self.connect(features: features, confirmed: confirmed)
        let stream = try await connection.attach("t1", size: Grid(cols: 80, rows: 24)) { _ in }
        let answer = Data("\u{1B}[1;1R".utf8)
        stream.reply(answer)
        let frames = try await Self.frames(received, from: connection)
        #expect(frames == [Frame(channel: 1, kind: kind, payload: answer)])
        connection.disconnect()
    }

    @Test func nothingIsSentAfterAClose() async throws {
        let (connection, received) = try await Self.connect()
        let stream = try await connection.attach("t1", size: Grid(cols: 80, rows: 24)) { _ in }
        stream.close()
        Self.sendEverything(on: stream)
        #expect(try await Self.frames(received, from: connection) == [Frame(channel: 1, kind: .close)])
        connection.disconnect()
    }

    @Test func nothingIsSentOnceTheCoreHasClosed() async throws {
        let (connection, received) = try await Self.connect()
        let (ended, end) = AsyncStream.makeStream(of: Void.self)
        let stream = try await connection.attach("t1", size: Grid(cols: 80, rows: 24)) { event in
            if case .closed = event { end.finish() }
        }
        let exit = Data("exit".utf8)
        stream.send(keys: exit)
        for await _ in ended {}
        Self.sendEverything(on: stream)
        #expect(
            try await Self.frames(received, from: connection) == [Frame(channel: 1, kind: .data, payload: exit)])
        connection.disconnect()
    }

    enum End: CaseIterable, Sendable { case program, core, connection }

    @Test(arguments: End.allCases) func tellsTheEndOfTheProgramFromALostConnection(_ end: End) async throws {
        let (connection, _) = try await Self.connect()
        let (events, inbox) = AsyncStream.makeStream(of: StreamEvent.self)
        let stream = try await connection.attach("t1", size: Grid(cols: 80, rows: 24)) { inbox.yield($0) }
        switch end {
        case .program: stream.send(keys: Data("exit".utf8))
        case .core: stream.send(keys: Data("stop".utf8))
        case .connection: connection.disconnect()
        }
        let first = await events.first { _ in true }
        switch first {
        case .closed(let reason): #expect(end == .program && reason == "exited")
        case .disconnected: #expect(end != .program)
        default: Issue.record("\(String(describing: first))")
        }
        connection.disconnect()
    }

    @Test func nothingFollowsACloseFromAnotherThread() async throws {
        let (connection, received) = try await Self.connect()
        for _ in 0..<200 {
            let stream = try await connection.attach("t1", size: Grid(cols: 80, rows: 24)) { _ in }
            DispatchQueue.concurrentPerform(iterations: 4) { thread in
                for _ in 0..<10 { stream.send(keys: Data("x".utf8)) }
                if thread == 0 { stream.close() }
            }
        }
        let streams = Dictionary(grouping: try await Self.frames(received, from: connection), by: \.channel)
        #expect(streams.count == 200)
        for frames in streams.values { #expect(frames.firstIndex { $0.kind == .close } == frames.count - 1) }
        connection.disconnect()
    }

    @Test func aPasteAboveTheLimitOfAFrameIsCut() async throws {
        let (connection, received) = try await Self.connect()
        let stream = try await connection.attach("t1", size: Grid(cols: 80, rows: 24)) { _ in }
        let limit = 16 * 1024 * 1024
        let paste = Data(repeating: 0x61, count: limit) + Data("the end".utf8)
        stream.send(keys: paste)
        let frames = try await Self.frames(received, from: connection)
        #expect(frames.map(\.kind) == [.data, .data])
        #expect(frames.map(\.payload.count) == [limit, 7])
        #expect(frames.reduce(Data()) { $0 + $1.payload } == paste)
        connection.disconnect()
    }
}
