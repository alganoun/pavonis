import Foundation
import Testing

@testable import HerdrCore

@Suite struct EventTests {
    private static let record =
        #"{"address":"t1","argv":["sh"],"cwd":"/","state":"live","cols":80,"rows":24,"labels":{"a":"b"},"later":1}"#

    private func decode(_ method: String, _ params: String) throws -> CoreEvent? {
        try CoreEvent.decode(method: method, message: Data(#"{"method":"\#(method)","params":\#(params)}"#.utf8))
    }

    private func state(after type: String, _ data: String) throws -> SessionState {
        try state(after: [(type, data)])
    }

    private func state(after events: [(type: String, data: String)]) throws -> SessionState {
        var state = SessionState()
        for (seq, event) in ([("created", Self.record)] + events).enumerated() {
            let params = #"{"seq":\#(seq + 1),"type":"\#(event.0)","terminal":"t1","data":\#(event.1)}"#
            state.apply(try #require(try decode("event", params)))
        }
        return state
    }

    @Test func aLostProgramKeepsItsTerminal() throws {
        let record = try #require(try state(after: "lost", #"{"reason":"killed"}"#).terminals["t1"])
        #expect(record.isLive && record.reason == "killed" && record.pid == nil && record.foreground == nil)
    }

    @Test func labelsComeAloneOrWithTheWholeRecord() throws {
        let alone = try state(after: "labels", #"{"labels":{"c":"d"}}"#)
        #expect(alone.terminals["t1"]?.labels == ["c": "d"])
        let whole = try state(after: "labels", #"{"labels":{},"record":\#(Self.record)}"#)
        #expect(whole.terminals["t1"]?.labels == ["a": "b"])
    }

    @Test func countsTurnsAndRestarts() throws {
        #expect(try state(after: "turn", #"{"turn":4}"#).terminals["t1"]?.turn == 4)
        #expect(try state(after: "restarted", Self.record).terminals["t1"]?.isLive == true)
    }

    @Test func aStatusComesWithWhatElseTheProgramSaid() throws {
        let asked = try state(
            after: "status",
            #"{"status":null,"records":{"startup/trust":{"app":"codex","state":"blocked"}},"reported":true}"#)
        let record = try #require(asked.terminals["t1"])
        #expect(record.status == nil && record.records?["startup/trust"]?.state == "blocked" && record.reported == true)
    }

    /// As core 0.1.23 sends it: the end of a program that has reported comes as a status of that time, then `finished`.
    @Test func theTimeOfTheStatusComesWithTheRecordAndWithEachChange() throws {
        let made = #"{"address":"t1","argv":["sh"],"cwd":"/","state":"live","cols":80,"rows":24,"labels":{},"#
        let known = try state(after: "restarted", made + #""status_ms":1000}"#)
        #expect(known.terminals["t1"]?.status_ms == 1000)
        #expect(try state(after: "restarted", made + #""status_ms":null}"#).terminals["t1"]?.status_ms == nil)

        var state = try state(
            after: "status", #"{"status":{"state":"done"},"records":{},"reported":true,"status_ms":2000}"#)
        #expect(state.terminals["t1"]?.status_ms == 2000)
        for (seq, type, data) in [
            (3, "status", #"{"status":null,"records":{},"reported":true,"status_ms":3000}"#),
            (4, "finished", #"{"exit_code":0,"finished_ms":3000,"reason":"exited","signal":null}"#),
        ] {
            let params = #"{"seq":\#(seq),"type":"\#(type)","terminal":"t1","data":\#(data)}"#
            state.apply(try #require(try decode("event", params)))
        }
        let record = try #require(state.terminals["t1"])
        #expect(!record.isLive && record.status_ms == 3000)
    }

    private static let silent = #"{"status":null,"records":{},"reported":true,"status_ms":3000}"#
    private static let stopped = #"{"reason":"server_stop"}"#

    /// What core 0.1.23 sends for each program when it stops: the program says nothing any more, then it is gone.
    @Test(arguments: [
        [("status", silent), ("turn", #"{"turn":1}"#), ("finished", stopped)],
        [("status", silent), ("lost", stopped), ("lost", stopped)],
    ])
    func aCoreThatStopsLeavesTheLastStatus(_ events: [(String, String)]) throws {
        let said = #"{"status":{"state":"blocked","msg":"Q"},"records":{},"reported":true,"status_ms":2000}"#
        let record = try #require(try state(after: [("status", said)] + events).terminals["t1"])
        #expect(record.isLive && record.status == ProgramStatus(state: "blocked", msg: "Q"))
        #expect(record.status_ms == 2000)

        let asked = #"{"status":null,"records":{"startup/trust":{"state":"blocked"}},"reported":true}"#
        let codex = try #require(try state(after: [("status", asked)] + events).terminals["t1"])
        #expect(codex.status == nil && codex.records?["startup/trust"]?.state == "blocked")
    }

    @Test func aStatusThatEndedBeforeTheCoreStopsDoesNotComeBack() throws {
        let said = ("status", #"{"status":{"state":"done"},"records":{},"reported":true,"status_ms":2000}"#)
        let shell = ("foreground", #"{"pid":1,"name":"zsh","argv":["-zsh"],"cwd":"/"}"#)
        let quit = try state(after: [said, ("status", Self.silent), shell, ("finished", Self.stopped)])
        #expect(quit.terminals["t1"]?.status == nil && quit.terminals["t1"]?.status_ms == 3000)
        // Its own end, while the core runs.
        let ended = try state(after: [said, ("status", Self.silent), ("finished", #"{"reason":"exited"}"#)])
        #expect(ended.terminals["t1"]?.status == nil && ended.terminals["t1"]?.isLive == false)
    }

    @Test func readsWhatIsNotAChange() throws {
        guard case .heartbeat(seq: 7) = try decode("heartbeat", #"{"seq":7}"#) else {
            Issue.record("not a heartbeat")
            return
        }
        guard case .missed(let snapshot) = try decode("missed", #"{"seq":8,"terminals":[\#(Self.record)]}"#) else {
            Issue.record("not a snapshot")
            return
        }
        #expect(snapshot.seq == 8 && snapshot.terminals.map(\.address) == ["t1"])
        #expect(try decode("terminal.output", "{}") == nil)
    }

    @Test func aBrokenChangeIsAnError() {
        #expect(throws: DecodingError.self) { try decode("event", #"{"seq":1,"type":"size","data":{"cols":"x"}}"#) }
    }
}
