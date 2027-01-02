import AppKit
import HerdrCore
import SwiftTerm
import Testing

@testable import Pavonis

/// Who decides the size of a session when Pavonis types in it, alone or in turn with another viewer such as Herdr.
extension AppModelTests {
    /// Starts to type in a program once it has printed `ready`, with what tells the sizes it had, and lets a test open
    /// another viewer.
    private func withTyping(
        in script: String, ready: String = "ready",
        _ body: (TestCore, AppModel, Recorder, CoreConnection, String) async throws -> Void
    ) async throws {
        try await TestCore.with { core in
            let address = try await core.run(script)
            let (connection, _) = try await CoreConnection.connect(to: core.endpoint)
            defer { connection.disconnect() }
            let recorder = Recorder()
            let stream = try await connection.observe(address, handler: recorder.onEvent)
            defer { stream.close() }
            try await eventually("a program ready to read") { recorder.text.contains(ready) }
            try await withModel(of: core) { model in
                try await show(address, in: model)
                try await startTyping(in: model)
                try await eventually("the size of the window") { recorder.grids.last == model.host.grid }
                try await body(core, model, recorder, connection, address)
            }
        }
    }

    /// The grid of the core, whole in the window unless its text would be too small to read.
    private func expectReadableScreen(in model: AppModel, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let (view, room) = (try #require(view(of: model)), model.host.container.contentSize)
        let shown = view.terminalDimensions
        #expect(Grid(cols: shown.cols, rows: shown.rows) == model.host.grid, sourceLocation: sourceLocation)
        // Half a point more is kept for rounding.
        let isWhole = view.frame.width <= room.width + 0.5 && view.frame.height <= room.height + 0.5
        #expect(isWhole || view.font.pointSize == 10, sourceLocation: sourceLocation)
    }

    /// The normal font, and no room for another column or row.
    private func expectFilledWindow(in model: AppModel, sourceLocation: SourceLocation = #_sourceLocation) throws {
        try expectReadableScreen(in: model, sourceLocation: sourceLocation)
        let (view, room) = (try #require(view(of: model)), model.host.container.contentSize)
        let grid = try #require(model.host.grid)
        #expect(view.font.pointSize == 13, sourceLocation: sourceLocation)
        #expect(view.frame.width * CGFloat(grid.cols + 1) / CGFloat(grid.cols) > room.width)
        #expect(view.frame.height * CGFloat(grid.rows + 1) / CGFloat(grid.rows) > room.height)
    }

    private func rows(of text: String) -> [String] {
        var rows = text.split(separator: "\n", omittingEmptySubsequences: false).map { row in
            String(row.reversed().drop { " \r\0".contains($0) }.reversed())
        }
        while rows.last == "" { rows.removeLast() }
        return rows
    }

    private static let shell = "PS1='ready> ' exec /bin/sh"

    @Test func typingGivesTheProgramTheSizeOfTheWindow() async throws {
        try await withTyping(in: Self.shell) { _, model, recorder, _, _ in
            try expectFilledWindow(in: model)
            let before = recorder.grids
            try type("stty size\r", in: view(of: model))
            let grid = try #require(model.host.grid)
            try await eventually("the size the program sees") {
                screen(of: model).contains("\(grid.rows) \(grid.cols)")
            }

            let (container, opened) = (model.host.container, view(of: model))
            container.setFrameSize(CGSize(width: 1000, height: 700))
            container.setFrameSize(CGSize(width: 800, height: 520))
            container.setFrameSize(CGSize(width: 900, height: 600))
            try await eventually("the new size") { model.host.grid != grid }
            try expectFilledWindow(in: model)
            let smaller = try #require(model.host.grid)
            #expect(recorder.grids == before + [smaller], "only the last size counts")
            try type("clear; stty size\r", in: view(of: model))
            try await eventually("the new size the program sees") {
                screen(of: model).contains("\(smaller.rows) \(smaller.cols)")
            }

            container.setFrameSize(CGSize(width: 100, height: 80))
            try await eventually("a size one can work with") { model.host.grid == Grid(cols: 20, rows: 5) }
            try expectReadableScreen(in: model)
            #expect(view(of: model) === opened, "Core paints again by itself, so nothing is opened again")
        }
    }

    @Test func aWindowResizedWhileASessionOpensCounts() async throws {
        try await TestCore.with { core in
            let address = try await core.run(Self.shell)
            try await withModel(of: core) { model in
                try await show(address, in: model)
                model.setAccess(.typing)
                // Core is asked for a size at the next turn of the main thread, and answers later.
                await Task.yield()
                model.host.container.setFrameSize(CGSize(width: 700, height: 500))
                try await eventually("the size of the window") {
                    model.host.grid.map { $0.cols < 100 && $0.rows < 40 } == true
                }
                try expectFilledWindow(in: model)
            }
        }
    }

    @Test func typingCanBeStoppedWhileItOpens() async throws {
        try await withTyping(in: "stty -echo; printf ready; while read line; do printf \"[$line]\"; done") {
            _, model, recorder, connection, address in
            model.setAccess(.watching)
            try await eventually("watching") { model.host.phase == .live }
            let other = try await connection.attach(address, size: Grid(cols: 90, rows: 25)) { _ in }
            try await eventually("the size of the other") { model.host.grid == Grid(cols: 90, rows: 25) }
            let before = recorder.grids

            model.setAccess(.typing)
            #expect(!model.host.takesKeys, "Core has not answered yet")
            model.setAccess(.watching)
            #expect(model.host.access == .watching)
            try await eventually("watching again") { model.host.phase == .live }
            try type("lost\r", in: view(of: model))
            other.send(keys: Data("end\r".utf8))
            try await eventually("the keys of the other") { screen(of: model).contains("[end]") }
            #expect(!screen(of: model).contains("lost"))
            #expect(recorder.grids == before, "the session must keep its size")
        }
    }

    @Test func theLastOneToBeActiveDecides() async throws {
        try await withTyping(in: "stty -echo; printf ready; while read line; do printf \"[$line]\"; done") {
            _, model, recorder, connection, address in
            let (before, mine) = (recorder.grids, try #require(model.host.grid))
            let theirs = Grid(cols: 210, rows: 70)
            let other = try await connection.attach(address, size: theirs) { _ in }
            try await eventually("the size of the other") { model.host.grid == theirs }
            try expectReadableScreen(in: model)
            #expect(try #require(view(of: model)).font.pointSize < 13)
            #expect(model.host.access == .typing)

            other.send(keys: Data("theirs\r".utf8))
            try await eventually("what the other types") { screen(of: model).contains("[theirs]") }
            #expect(recorder.grids == before + [theirs], "showing a size may not change it")

            try type("mine\r", in: view(of: model))
            try await eventually("the size of the window") { model.host.grid == mine }
            try await eventually("what is typed here") { screen(of: model).contains("[theirs][mine]") }
            try expectFilledWindow(in: model)

            other.send(keys: Data("again\r".utf8))
            try await eventually("the size of the other again") { model.host.grid == theirs }
            model.setAccess(.watching)
            try await eventually("watching") { model.host.phase == .live }
            model.host.container.setFrameSize(CGSize(width: 700, height: 500))
            try type("lost\r", in: view(of: model))
            #expect(view(of: model)?.font.pointSize == 10)
            other.send(keys: Data("last\r".utf8))
            try await eventually("the last keys") { screen(of: model).contains("[again][last]") }
            #expect(recorder.grids == before + [theirs, mine, theirs], "who only watches sends nothing")
        }
    }

    /// Another window gives it its size. This one has the default size.
    @Test func aLargeWatchedSessionShowsTheEndOfItsOutput() async throws {
        let script = "i=1; while [ $i -le 300 ]; do echo line $i; i=$((i+1)); done; read go; echo more; read go"
        try await TestCore.with { core in
            let address = try await core.run(script)
            let (connection, _) = try await CoreConnection.connect(to: core.endpoint)
            defer { connection.disconnect() }
            _ = try await connection.attach(address, size: Grid(cols: 200, rows: 120)) { _ in }
            try await withModel(of: core) { model in
                let container = model.host.container
                container.setFrameSize(CGSize(width: 916, height: 664))
                try await show(address, in: model)
                try await eventually("the output") { screen(of: model).contains("line 300") }
                let view = try #require(view(of: model))
                #expect(model.host.grid == Grid(cols: 200, rows: 120))
                #expect(view.font.pointSize == 10)
                // The cursor is on the last row.
                let seen = container.scroll.contentView.bounds
                #expect(seen.minX == 0 && abs(seen.maxY - view.frame.height) <= 1)

                container.setFrameSize(CGSize(width: 800, height: 500))
                let smaller = container.scroll.contentView.bounds
                #expect(smaller.minX == 0 && abs(smaller.maxY - view.frame.height) <= 1)
                #expect(try await core.terminal(address).map { Grid(cols: $0.cols, rows: $0.rows) } == model.host.grid)
            }
        }
    }

    /// The first line that the user reads, above the screen of the core, whatever the width does to the lines.
    @Test(arguments: [true, false]) func anotherWidthKeepsThePlaceInTheOutput(isTyping: Bool) async throws {
        let long = String(repeating: "abcdefghij ", count: 8)
        let script = """
            stty -echo; printf ready; read go; i=1
            while [ $i -le 200 ]; do echo "line $i \(long)"; i=$((i+1)); done
            printf 'prompt\\nunder \(long)\\nunder \(long)\\nunder \(long)\\033[3A'; read go
            """
        try await withTyping(in: script) { core, model, _, connection, address in
            let container = model.host.container
            container.setFrameSize(CGSize(width: 960, height: 664))
            try await eventually("the first width") { model.host.grid.map { $0.cols > 105 && $0.cols < 120 } == true }
            if !isTyping {
                model.setAccess(.watching)
                // Another viewer gives it a size that has the normal font only in the first window.
                let theirs = Grid(cols: 105, rows: 30)
                _ = try await connection.attach(address, size: theirs) { _ in }
                try await eventually("watching") { model.host.phase == .live && model.host.grid == theirs }
            }
            // Only what comes while it is on screen is kept above it.
            try await core.hc("send", address, "go")
            try await eventually("the output") { screen(of: model).contains("under ") }
            let shown = try #require(view(of: model))
            @MainActor func firstLine() -> String? {
                shown.terminalContentSnapshot(region: .viewport)?.rows.first
                    .map { $0.text.split(separator: " ").prefix(2).joined(separator: " ") }
            }
            shown.scrollUp(lines: 100)
            let line = try #require(firstLine())
            #expect(line.hasPrefix("line ") && line != "line 200")

            for width in [620.0, 960] {
                let (grid, points) = (model.host.grid, shown.font.pointSize)
                container.setFrameSize(CGSize(width: width, height: 664))
                try await eventually("the width \(width)") {
                    isTyping ? model.host.grid != grid : shown.font.pointSize != points
                }
                // The core paints the screen again after it gave the size.
                try await eventuallyStays("the same line at \(width)") { firstLine() == line }
                #expect(view(of: model) === shown)
                #expect(isTyping || model.host.grid == grid, "who only watches changes no size")
            }
        }
    }

    /// The program draws only when its size changes: a screen broken by a turn would stay so.
    @Test func takingTurnsLeavesARightScreen() async throws {
        let program = """
            stty -echo
            draw() {
              set -- $(stty size); printf '\\033[2J'; row=1
              while [ $row -le $1 ]; do printf "\\033[$row;1H$row of $1x$2\\033[$row;$2H|"; row=$((row+1)); done
            }
            printf '\\033[?1049h'; trap draw WINCH; draw
            while :; do sleep 0.01; done
            """
        try await withTyping(in: program, ready: "1 of") { core, model, _, connection, address in
            let (mine, theirs) = (try #require(model.host.grid), Grid(cols: 170, rows: 60))
            let other = try await connection.attach(address, size: theirs) { _ in }
            for (turns, last) in [(1, theirs), (12, mine), (13, theirs), (20, mine)] {
                for turn in 1...turns {
                    let isMine = (turns - turn).isMultiple(of: 2) == (last == mine)
                    if turn == turns {
                        // Each types on its own connection, and Core reads them in any order: the last key counts as
                        // the last one only once those before have arrived.
                        _ = try await connection.listTerminals()
                        try await model.rename(address, to: "")
                    }
                    if isMine { try type("x", in: view(of: model)) } else { other.send(keys: Data("x".utf8)) }
                    try await Task.sleep(for: .milliseconds(turn * 7 % 30))
                }
                let drawn = (1...last.rows).map { row in
                    let start = "\(row) of \(last.rows)x\(last.cols)"
                    return start + String(repeating: " ", count: last.cols - 1 - start.count) + "|"
                }
                // Core may still be busy with the last keys while the screen shows the same size from a turn before.
                try await eventually("the screen after \(turns) turns") {
                    guard rows(of: screen(of: model)) == drawn else { return false }
                    let read = try await core.hc("read", address)
                    return rows(of: read) == drawn && rows(of: screen(of: model)) == drawn
                }
                try expectReadableScreen(in: model)
            }
        }
    }

    /// The terminal sends these reports by itself, when it takes the size that another viewer gave.
    @Test func sizeReportsDoNotTakeTheSize() async throws {
        let program = """
            stty raw -echo; printf '\\033[?2048hready'
            while :; do printf "<$(dd bs=512 count=1 2>/dev/null | tr -d '\\033[')>"; done
            """
        try await withTyping(in: program) { _, model, recorder, connection, address in
            let (before, mine) = (recorder.grids, try #require(model.host.grid))
            let theirs = Grid(cols: 90, rows: 25)
            try await eventually("a report of the size of the window") {
                recorder.text.contains("48;\(mine.rows);\(mine.cols);")
            }
            _ = try await connection.attach(address, size: theirs) { _ in }
            try await eventually("a report of the new size") { recorder.text.contains("48;25;90;") }
            #expect(recorder.grids == before + [theirs])
            let reported = Set(recorder.text.matches(of: /48;(\d+);(\d+);/).map { "\($0.1) \($0.2)" })
            #expect(reported == ["\(mine.rows) \(mine.cols)", "25 90"], "sizes tried on the way are nobody's business")
        }
    }

    /// Core keeps 4 MiB for a stream that does not read. The one that carries the keys never does.
    @Test func typingGoesOnAfterALongOutput() async throws {
        let program = """
            stty -echo; printf ready; read line; head -c 5000000 /dev/zero | tr '\\0' 'x'; printf END
            while read line; do printf "[$line]"; done
            """
        try await withTyping(in: program) { _, model, _, _, _ in
            try type("go\r", in: view(of: model))
            try await eventually("the end of the output") { screen(of: model).contains("END") }
            try type("still here\r", in: view(of: model))
            try await eventually("what is typed") { screen(of: model).contains("[still here]") }
        }
    }
}
