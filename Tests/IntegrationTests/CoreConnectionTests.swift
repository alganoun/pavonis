import Foundation
import HerdrCore
import Synchronization
import Testing

@Suite(.enabled(if: TestCore.hc != nil, "needs the hc command")) struct CoreConnectionTests {
    @Test func showsTheScreenThenLiveOutput() async throws {
        try await TestCore.with { core in
            let address = try await core.run("printf 'first screen'; read line; printf \"got $line\"; sleep 60")
            let (connection, hello) = try await CoreConnection.connect(to: core.endpoint)
            #expect(hello.framed)
            let recorder = Recorder()
            let stream = try await connection.observe(address, handler: recorder.onEvent)
            try await eventually("first paint") { recorder.text.contains("first screen") }
            #expect(recorder.grids.first == Grid(cols: stream.terminal.cols, rows: stream.terminal.rows))
            try await core.hc("send", address, "hello")
            try await eventually("live output") { recorder.text.contains("got hello") }
            connection.disconnect()
        }
    }

    @Test func watchingNeverChangesTheSize() async throws {
        try await TestCore.with { core in
            let address = try await core.run("sleep 60")
            let (connection, _) = try await CoreConnection.connect(to: core.endpoint)
            let before = try #require(try await connection.listTerminals().first)
            let recorder = Recorder()
            let stream = try await connection.observe(address, handler: recorder.onEvent)
            try await eventually("grid") { !recorder.grids.isEmpty }
            stream.close()
            let after = try #require(try await connection.listTerminals().first)
            #expect(before.cols == after.cols && before.rows == after.rows)
            #expect(before.cols != 80, "the size sent by observe must differ for this test to prove anything")
            connection.disconnect()
        }
    }

    @Test func typesACommandAndReadsItsResult() async throws {
        try await withShell { stream, recorder in
            stream.send(keys: Data("echo typed-$((6 * 7))\r".utf8))
            try await eventually("result of the command") { recorder.text.contains("typed-42") }
            // Core skips a kind of frame that it does not know: only a real one tells that the kind is right.
            stream.reply(Data("echo replied-$((6 * 7))\r".utf8))
            try await eventually("result of the reply") { recorder.text.contains("replied-42") }
        }
    }

    @Test func resizingChangesTheSizeOfTheTerminal() async throws {
        try await withShell(size: Grid(cols: 101, rows: 31)) { stream, recorder in
            stream.send(keys: Data("stty size\r".utf8))
            try await eventually("size given when attaching") { recorder.text.contains("31 101") }
            stream.resize(to: Grid(cols: 123, rows: 45))
            stream.send(keys: Data("stty size\r".utf8))
            try await eventually("new size") { recorder.text.contains("45 123") }
        }
    }

    /// Types in a real shell, once it has shown its prompt.
    private func withShell(
        size: Grid = Grid(cols: 80, rows: 24), _ body: (InteractiveStream, Recorder) async throws -> Void
    ) async throws {
        try await TestCore.with { core in
            let address = try await core.run("PS1='ready> ' exec /bin/sh")
            let (connection, _) = try await CoreConnection.connect(to: core.endpoint)
            defer { connection.disconnect() }
            let recorder = Recorder()
            let stream = try await connection.attach(address, size: size, handler: recorder.onEvent)
            try await eventually("prompt") { recorder.text.contains("ready> ") }
            try await body(stream, recorder)
        }
    }

    /// Core stops at 256 KiB without credit, so going past it proves that credit is returned.
    @Test func longOutputKeepsFlowing() async throws {
        try await TestCore.with { core in
            let address = try await core.run(
                "read line; head -c 3000000 /dev/zero | tr '\\0' 'x'; printf END; sleep 60")
            let (connection, _) = try await CoreConnection.connect(to: core.endpoint)
            let recorder = Recorder()
            let holder = Mutex<ObservedStream?>(nil)
            let stream = try await connection.observe(address) { event in
                recorder.onEvent(event)
                if case .output(let data) = event { holder.withLock { $0 }?.consumed(data.count) }
            }
            holder.withLock { $0 = stream }
            try await core.hc("send", address, "go")
            try await eventually("end of a long output") { recorder.text.contains("END") }
            #expect(recorder.bytes.count > 1_000_000)
            connection.disconnect()
        }
    }

    @Test func closedStreamsStaySilentAndOthersGoOn() async throws {
        try await TestCore.with { core in
            let loop = "i=0; while :; do i=$((i+1)); printf \"%s-$i \" NAME; sleep 0.01; done"
            let one = try await core.run(loop.replacingOccurrences(of: "NAME", with: "one"))
            let two = try await core.run(loop.replacingOccurrences(of: "NAME", with: "two"))
            let (connection, _) = try await CoreConnection.connect(to: core.endpoint)
            for turn in 0..<100 {
                let recorder = Recorder()
                let (address, mine, other) = turn.isMultiple(of: 2) ? (one, "one-", "two-") : (two, "two-", "one-")
                let stream = try await connection.observe(address, handler: recorder.onEvent)
                try await eventually("output of \(address)") { recorder.text.contains(mine) }
                stream.close()
                let count = recorder.bytes.count
                #expect(!recorder.text.contains(other))
                if turn == 99 {
                    try await Task.sleep(for: .milliseconds(100))
                    #expect(recorder.bytes.count - count < 64, "a closed stream went on")
                }
            }
            connection.disconnect()
        }
    }

    @Test func followsSessionsAndDocuments() async throws {
        try await TestCore.with { core in
            let (connection, _) = try await CoreConnection.connect(to: core.endpoint)
            let state = Mutex(SessionState())
            let snapshot = try await connection.subscribe { event in state.withLock { $0.apply(event) } }
            #expect(snapshot.terminals.isEmpty)
            let spaces = try await connection.spaces()
            #expect(spaces.list == SpaceList() && spaces.version == 0)
            let address = try await core.run("printf '\\033]0;My title\\007'; read line")
            try await eventually("title") { state.withLock { $0.terminals[address]?.title == "My title" } }
            try await core.hc("send", address, "bye")
            try await eventually("end") { state.withLock { $0.terminals[address]?.isLive != true } }
            connection.disconnect()
        }
    }

    /// The event channel has the same 256 KiB limit as a terminal.
    @Test func manyEventsKeepFlowing() async throws {
        try await TestCore.with { core in
            let (connection, _) = try await CoreConnection.connect(to: core.endpoint)
            let state = Mutex(SessionState())
            let received = Mutex(0)
            _ = try await connection.subscribe { event in
                state.withLock { $0.apply(event) }
                if case .change(_, _, .title(let title)) = event { received.withLock { $0 += title.utf8.count } }
            }
            let padding = String(repeating: "x", count: 2000)
            let address = try await core.run(
                "i=0; while [ $i -lt 450 ]; do i=$((i+1)); printf \"\\033]0;\(padding) $i\\007\"; sleep 0.001; done; printf '\\033]0;last\\007'; sleep 60"
            )
            try await eventually("last title") { state.withLock { $0.terminals[address]?.title == "last" } }
            #expect(received.withLock { $0 } > 256 * 1024, "too few events to prove anything")
            connection.disconnect()
        }
    }

    @Test func reportsErrorsAndDisconnection() async throws {
        try await TestCore.with { core in
            let (connection, _) = try await CoreConnection.connect(to: core.endpoint)
            let error = await #expect(throws: CoreError.self) { _ = try await connection.observe("t99") { _ in } }
            guard case .remote("not_found", _) = error else { Issue.record("got \(String(describing: error))"); return }

            let address = try await core.run("sleep 60")
            let recorder = Recorder()
            _ = try await connection.observe(address, handler: recorder.onEvent)
            let gone = Mutex(false)
            connection.onDisconnect { gone.withLock { $0 = true } }
            connection.disconnect()
            try await eventually("disconnection") { gone.withLock { $0 } }
            #expect(recorder.isDisconnected)
            await #expect(throws: CoreError.disconnected) { _ = try await connection.listTerminals() }
        }
        await #expect(throws: CoreError.self) { _ = try await CoreConnection.connect(to: .named("pavonis-missing")) }
    }

    @Test func keepsSpacesAcrossARestartAndNeverReplacesWhatItCannotRead() async throws {
        try await TestCore.with { core in
            let (connection, _) = try await CoreConnection.connect(to: core.endpoint)
            let first = try await connection.editSpaces { $0.add(Space(id: "a", name: "A", folder: "/")) }
            #expect(first.version == 1)
            try await core.stop()
            try await core.start()
            let (again, _) = try await CoreConnection.connect(to: core.endpoint)
            #expect(try await again.spaces() == first)

            try await core.writeDocument(SpaceList.documentName, "from the future", version: Int(first.version))
            await #expect(throws: DecodingError.self) {
                try await again.editSpaces { $0.add(Space(name: "B", folder: "/")) }
            }
            #expect(try await core.documentVersion(SpaceList.documentName) == 2)
            again.disconnect()
        }
    }
}
