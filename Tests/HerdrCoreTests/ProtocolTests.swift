import Foundation
import Testing
@testable import HerdrCore

@Suite struct FrameTests {
    @Test func layoutOnTheWire() {
        let frame = Frame(channel: 0x0102_0304, kind: .resize, payload: Data([80, 0, 24, 0]))
        #expect([UInt8](frame.encoded) == [4, 3, 2, 1, 3, 4, 0, 0, 0, 80, 0, 24, 0])
    }

    @Test(arguments: [1, 2, 7, 9, 10, 64, 4096])
    func anySplitGivesTheSameFrames(piece: Int) throws {
        let frames = [
            Frame(channel: 0, kind: .data, payload: Data("{}".utf8)),
            Frame(channel: 7, kind: .close),
            Frame(channel: 7, kind: .data, payload: Data((0..<3000).map { UInt8($0 % 251) })),
            .credit(channel: 9, bytes: 70_000),
        ]
        let bytes = [UInt8](frames.map(\.encoded).reduce(Data(), +))
        var decoder = FrameDecoder()
        var decoded: [Frame] = []
        for start in stride(from: 0, to: bytes.count, by: piece) {
            decoder.append(bytes[start..<min(start + piece, bytes.count)])
            while let frame = try decoder.next() { decoded.append(frame) }
        }
        #expect(decoded == frames)
    }

    @Test func refusesAnOversizedFrame() {
        var decoder = FrameDecoder()
        decoder.append([0, 0, 0, 0, 0, 1, 0, 0, 1])
        #expect(throws: ProtocolError.frameTooLarge(16 * 1024 * 1024 + 1)) { try decoder.next() }
    }

    @Test func keepsAnUnknownKind() throws {
        var decoder = FrameDecoder()
        decoder.append([1, 0, 0, 0, 99, 0, 0, 0, 0])
        let frame = try #require(try decoder.next())
        #expect(frame.kind == nil && frame.rawKind == 99)
    }

    @Test func linesCutAnywhere() {
        let lines = LineBuffer()
        #expect(lines.append(Data("one\ntw".utf8)) == [Data("one".utf8)])
        #expect(lines.append(Data("o".utf8)) == [])
        #expect(lines.append(Data("\n\nend\n".utf8)) == [Data("two".utf8), Data(), Data("end".utf8)])
    }

    @Test func gridPayload() {
        #expect(Grid(payload: Data([0x2C, 1, 50, 0])) == Grid(cols: 300, rows: 50))
        #expect(Grid(payload: Data([1, 2])) == nil)
    }
}

@Suite struct SessionStateTests {
    static func record(_ address: String) -> TerminalRecord {
        TerminalRecord(address: address, argv: ["sh"], cwd: "/", state: "live", cols: 80, rows: 24, labels: [:])
    }

    static func event(_ seq: Int, _ type: String, _ data: String, terminal: String = "t1") throws -> CoreEvent {
        let json =
            #"{"jsonrpc":"2.0","method":"event","params":{"seq":\#(seq),"type":"\#(type)","terminal":"\#(terminal)","data":\#(data)}}"#
        return try #require(try CoreEvent.decode(method: "event", message: Data(json.utf8)))
    }

    @Test func appliesChangesInOrder() throws {
        var state = SessionState(Snapshot(seq: 10, terminals: [Self.record("t1")]))
        state.apply(
            try Self.event(11, "status", #"{"status":{"state":"working"},"records":{},"reported":true,"status_ms":1}"#))
        state.apply(try Self.event(12, "title", #"{"title":"Build"}"#))
        state.apply(try Self.event(13, "size", #"{"cols":120,"rows":40}"#))
        state.apply(try Self.event(14, "foreground", #"{"pid":3,"name":"vim","argv":["vim"],"cwd":"/tmp"}"#))
        let record = try #require(state.terminals["t1"])
        #expect(record.status?.state == "working")
        #expect(record.title == "Build")
        #expect(record.cols == 120 && record.rows == 40)
        #expect(record.foreground?.cwd == "/tmp")

        state.apply(try Self.event(15, "foreground", "null"))
        state.apply(try Self.event(16, "status", #"{"status":null,"records":{},"reported":true}"#))
        #expect(state.terminals["t1"]?.foreground == nil)
        #expect(state.terminals["t1"]?.status == nil)
    }

    @Test func ignoresWhatTheSnapshotAlreadyHolds() throws {
        var state = SessionState(Snapshot(seq: 10, terminals: [Self.record("t1")]))
        state.apply(try Self.event(10, "title", #"{"title":"old"}"#))
        #expect(state.terminals["t1"]?.title == nil)
    }

    @Test func endsAndDisappears() throws {
        var state = SessionState(Snapshot(seq: 0, terminals: [Self.record("t1")]))
        state.apply(try Self.event(1, "finished", #"{"reason":"exited","exit_code":0,"signal":null,"finished_ms":5}"#))
        #expect(state.terminals["t1"]?.isLive == false)
        state.apply(try Self.event(2, "removed", "{}"))
        #expect(state.terminals.isEmpty)
    }

    @Test func aMissedSnapshotReplacesEverything() throws {
        var state = SessionState(Snapshot(seq: 5, terminals: [Self.record("t1")]))
        state.apply(.missed(Snapshot(seq: 9, terminals: [Self.record("t2")])))
        #expect(state.terminals.keys.sorted() == ["t2"])
        #expect(state.seq == 9)
    }

    @Test func anUnknownEventIsSkipped() throws {
        var state = SessionState(Snapshot(seq: 1, terminals: [Self.record("t1")]))
        state.apply(try Self.event(2, "invented", #"{"x":1}"#))
        #expect(state.seq == 2 && state.terminals.count == 1)
    }

    @Test func documentEventsNameTheirMachine() throws {
        let json =
            #"{"method":"event","params":{"seq":4,"type":"doc","machine":"vps","data":{"name":"herdr-app","version":2}}}"#
        guard
            case .change(4, nil, .document("herdr-app", 2, "vps")) = try CoreEvent.decode(
                method: "event", message: Data(json.utf8))
        else { Issue.record("wrong event"); return }
    }
}

@Suite struct SpaceLayoutTests {
    @Test func findsTerminalsInSplitsAndSkipsModViews() throws {
        let json = #"""
            {"spaces":[{"id":"sp1","name":"Work","folder":"/w","tabs":[{"id":"tb1","name":"","root":{"type":"row","id":"tb1","children":[
              {"type":"block","id":"p1","content":{"terminal":"t1"}},
              {"type":"column","id":"c","children":[{"type":"block","id":"p2","content":{"mod":"deck","pane":"home"}},{"type":"block","id":"p3","content":{"terminal":"t3"}}]}]}}]},
              {"id":"sp2","tabs":[]}],"later":true}
            """#
        let layout = try JSONDecoder().decode(SpaceLayout.self, from: Data(json.utf8))
        #expect(layout.spaces.map(\.terminals) == [["t1", "t3"], []])
        #expect(layout.spaces[1].name == "")
        #expect(layout.orphans(among: ["t1", "t2"]) == ["t2"])
    }
}

@Suite struct EndpointTests {
    @Test func followsTheSessionName() {
        let environment = ["XDG_STATE_HOME": "/s", "HC_SESSION": "demo"]
        #expect(Endpoint.current(environment).socketPath == "/s/herdr-core/demo/demo.sock")
        #expect(Endpoint.current(["XDG_STATE_HOME": "/s"]).session == "pavonis")
        #expect(Endpoint.current(["HOME": "/h"]).socketPath == "/h/.local/state/herdr-core/pavonis/pavonis.sock")
    }
}
