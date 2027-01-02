import AppKit
import HerdrCore
import SwiftTerm
import Testing

@testable import Pavonis

/// A key goes only to the session it was typed for, and never after a disconnection.
extension AppModelTests {
    private static let reader = "stty -echo; while read line; do printf \"<<$line>>\"; done"

    private final class Sidebar: NSView {
        override var acceptsFirstResponder: Bool { true }
    }

    /// The descriptors of this process that are connected to the core.
    private func sockets(to endpoint: Endpoint) -> Set<Int32> {
        let all = ((try? FileManager.default.contentsOfDirectory(atPath: "/dev/fd")) ?? []).compactMap(Int32.init)
        return Set(
            all.filter { fd in
                var address = sockaddr_un()
                var length = socklen_t(MemoryLayout<sockaddr_un>.size)
                let found = withUnsafeMutablePointer(to: &address) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getpeername(fd, $0, &length) }
                }
                let path = withUnsafePointer(to: address.sun_path) {
                    String(cString: UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self))
                }
                return found == 0 && path == endpoint.socketPath
            })
    }

    /// Cuts the app's own connection and nothing else, as a network failure would, then runs `during`.
    /// `known` are the descriptors of the test itself, taken before the model started.
    private func loseConnection(
        of model: AppModel, to core: TestCore, besides known: Set<Int32>, during: () throws -> Void = {}
    ) async throws {
        try await eventually("the connection of the app") { sockets(to: core.endpoint).subtracting(known).count == 1 }
        shutdown(try #require(sockets(to: core.endpoint).subtracting(known).first), SHUT_RDWR)
        try await eventually("offline") { isOffline(model) }
        #expect(!model.host.takesKeys)
        try during()
    }

    /// Core paints the screen again when a size changes, which repeats what the program printed: its own file
    /// tells what it read.
    @Test func noKeyReachesTheWrongSessionWhateverTheSpeed() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func read(_ name: String) -> [String] {
            let text = (try? String(contentsOf: folder.appending(path: name), encoding: .utf8)) ?? ""
            return text.split(separator: "\n").map(String.init)
        }

        try await TestCore.with { core in
            let names = ["one", "two"]
            var addresses: [String] = []
            for name in names {
                addresses.append(
                    try await core.run(
                        "stty -echo; : > '\(folder.path)/\(name)'; while read line; do echo \"$line\" >> '\(folder.path)/\(name)'; done"
                    ))
            }
            try await withModel(of: core) { model in
                try await eventually("both programs") {
                    names.allSatisfy {
                        !read($0).isEmpty || FileManager.default.fileExists(atPath: folder.appending(path: $0).path)
                    }
                }
                try await eventually("both sessions") { model.items.count == 2 }
                // Without a pause, in the view shown and in the one just left, both for the session shown.
                var left: TerminalView?
                var count = 0
                @MainActor func typeLine() {
                    guard let index = addresses.firstIndex(where: { $0 == model.selection }) else { return }
                    for view in [view(of: model), left] { view?.send(txt: "\(names[index])-\(count)\r") }
                    count += 1
                }
                let typing = Task { @MainActor in
                    while !Task.isCancelled {
                        typeLine()
                        try? await Task.sleep(for: .milliseconds(1))
                    }
                }
                for turn in 0..<100 {
                    left = view(of: model)
                    model.selection = addresses[turn % 2]
                    // Switches come at once, after the first screen, after a request to type, after its answer, or while
                    // keys go.
                    if turn % 5 > 0 {
                        try await eventually("the session") { model.host.phase == .live }
                        if turn % 3 == 0 {
                            try await stopTyping(in: model)
                            model.setAccess(.typing)
                        }
                        typeLine()
                    }
                    if turn % 5 > 1 { try await eventually("typing") { model.host.takesKeys } }
                    if turn % 5 == 4 {
                        let typed = count
                        try await eventually("keys typed") { count >= typed + 2 }
                    }
                    await Task.yield()
                }
                typing.cancel()
                await typing.value

                for (address, name) in zip(addresses, names) {
                    try await show(address, in: model)
                    try await startTyping(in: model)
                    try type("\(name)-end\r", in: view(of: model))
                }
                for name in names {
                    try await eventually("the end of \(name)") { read(name).last == "\(name)-end" }
                    let arrived = read(name).dropLast().map {
                        $0.hasPrefix("\(name)-") ? Int($0.dropFirst(name.count + 1)) : nil
                    }
                    let numbers = arrived.compactMap { $0 }
                    #expect(!arrived.isEmpty, "\(name) read something")
                    #expect(arrived.allSatisfy { $0 != nil }, "only whole lines meant for \(name)")
                    #expect(zip(numbers, numbers.dropFirst()).allSatisfy { $0 < $1 }, "in order, none twice")
                }
            }
        }
    }

    /// Keys typed all along are lost while Core is away, and do not come back once it does.
    /// A kept program comes back as a shell: what it receives is shown on its screen, with the keys.
    @Test func theProgramThatComesBackReceivesNothing() async throws {
        try await TestCore.with { core in
            let address = try await core.run(Self.reader, kept: true)
            try await withModel(of: core) { model in
                try await show(address, in: model)
                try await startTyping(in: model)
                let before = try #require(try await core.pid(of: address))

                var count = 0
                let typing = Task { @MainActor in
                    while !Task.isCancelled {
                        view(of: model)?.send(txt: "zq7-\(count)\r")
                        count += 1
                        try? await Task.sleep(for: .milliseconds(1))
                    }
                }
                try await eventually("keys arriving") { screen(of: model).contains("<<zq7-") }
                try await core.stop()
                try await eventually("watching") { model.host.access == .watching }
                try await core.start()
                try await eventually("the new program") {
                    guard model.host.phase == .live, let pid = try await core.pid(of: address) else { return false }
                    return pid != before
                }
                let typed = count
                try await eventually("keys typed on") { count >= typed + 20 }
                typing.cancel()
                await typing.value
                #expect(model.host.access == .watching)
                #expect(!screen(of: model).contains("zq7"), "the new program received something")

                try await startTyping(in: model)
                try type("zq7-again\r", in: view(of: model))
                try await eventually("the same keys") { screen(of: model).contains("zq7-again") }
                #expect(!screen(of: model).contains("zq7-0"))
            }
        }
    }

    @Test func theProgramKeepsRunningWhenTheAppIsClosed() async throws {
        try await TestCore.with { core in
            let address = try await core.run("i=0; while :; do printf \"count $i \"; i=$((i+1)); sleep 0.02; done")
            func count(_ screen: String) -> Int {
                screen.matches(of: /count (\d+)/).compactMap { Int($0.1) }.max() ?? 0
            }
            let before = try await core.pid(of: address)
            #expect(before != nil)
            var seen = 0
            try await withModel(of: core) { model in
                try await show(address, in: model)
                try await startTyping(in: model)
                try await eventually("a count") { count(screen(of: model)) > 5 }
                seen = count(screen(of: model))
            }
            try await withModel(of: core) { model in
                try await show(address, in: model)
                try await eventually("the count went on") { count(screen(of: model)) > seen }
            }
            #expect(try await core.pid(of: address) == before)
        }
    }

    /// Core goes on, so the program is the same one and may be typed in again, but only when asked for before.
    @Test func typingComesBackAfterALostConnectionWithoutTakingTheSize() async throws {
        try await TestCore.with { core in
            let address = try await core.run(Self.reader)
            let (connection, _) = try await CoreConnection.connect(to: core.endpoint)
            defer { connection.disconnect() }
            let recorder = Recorder()
            _ = try await connection.observe(address, handler: recorder.onEvent)
            let known = sockets(to: core.endpoint)

            try await withModel(of: core) { model in
                let (window, sidebar) = (HiddenWindow(showing: NSView()), Sidebar())
                window.contentView?.addSubview(model.host.container)
                window.contentView?.addSubview(sidebar)
                try await show(address, in: model)
                try await startTyping(in: model)
                #expect(window.firstResponder === view(of: model))
                let mine = try #require(model.host.grid)
                try await eventually("the size of the window") { recorder.grids.last == mine }
                let theirs = Grid(cols: 90, rows: 25)
                let other = try await connection.attach(address, size: theirs) { _ in }
                defer { other.close() }
                try await eventually("the size of the other") { model.host.grid == theirs }
                let before = recorder.grids

                try await loseConnection(of: model, to: core, besides: known) {
                    try type("lost\r", in: view(of: model))
                    #expect(window.makeFirstResponder(sidebar))
                }
                try await eventually("typing again") { model.host.takesKeys }
                #expect(window.firstResponder === sidebar, "the keyboard stays where the user put it")
                #expect(model.host.grid == theirs && recorder.grids == before, "the size stays with the other")
                try type("after\r", in: view(of: model))
                try await eventually("the keys typed after") { screen(of: model).contains("<<after>>") }
                #expect(!screen(of: model).contains("lost"))
                try await eventually("the size of the window again") { recorder.grids == before + [mine] }
            }
        }
    }

    enum Leaving: CaseIterable, Sendable { case anotherSession, readOnly, anotherSessionDuringTheOutage }

    /// The session that the user chose last comes back ready, and the one that they only read comes back to be read.
    @Test(arguments: Leaving.allCases) func whatIsTypedDuringAnOutageIsLost(_ leaving: Leaving) async throws {
        try await TestCore.with { core in
            let (one, two) = (try await core.run(Self.reader), try await core.run(Self.reader))
            let known = sockets(to: core.endpoint)
            try await withModel(of: core) { model in
                try await show(one, in: model)
                try await startTyping(in: model)
                switch leaving {
                case .anotherSession:
                    try await show(two, in: model)
                    try await show(one, in: model)
                case .readOnly:
                    model.setAccess(.watching)
                    try await eventually("watching") { model.host.phase == .live }
                case .anotherSessionDuringTheOutage: break
                }
                try await loseConnection(of: model, to: core, besides: known) {
                    try type("lost\r", in: view(of: model))
                    if leaving == .anotherSessionDuringTheOutage {
                        model.selection = two
                        model.selection = one
                    }
                }
                try await eventually("the session again") { isOnline(model) && model.host.phase == .live }
                #expect(model.host.takesKeys == (leaving != .readOnly))
                if leaving == .readOnly {
                    try type("lost\r", in: view(of: model))
                    try await startTyping(in: model)
                }
                try type("after\r", in: view(of: model))
                try await eventually("the keys typed after") { screen(of: model).contains("<<after>>") }
                #expect(!screen(of: model).contains("lost"))
            }
        }
    }
}
