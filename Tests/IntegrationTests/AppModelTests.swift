import AppKit
import HerdrCore
import SwiftTerm
import Testing

@testable import Pavonis

/// Can be the key window without being shown, which would take the focus from the user.
final class HiddenWindow: NSWindow {
    var isKey = true {
        didSet {
            let name = isKey ? NSWindow.didBecomeKeyNotification : NSWindow.didResignKeyNotification
            NotificationCenter.default.post(name: name, object: self)
        }
    }
    override var isKeyWindow: Bool { isKey }

    /// Not deferred, it has a number, by which `NSApplication` hands it its events.
    init(showing container: NSView, isDeferred: Bool = true) {
        super.init(
            contentRect: CGRect(x: 0, y: 0, width: 1200, height: 800), styleMask: [.titled], backing: .buffered,
            defer: isDeferred)
        isReleasedWhenClosed = false
        contentView = container
    }
}

/// The app without its window, on a real core: what the sidebar lists and what the terminal shows.
@MainActor
@Suite(.enabled(if: TestCore.hc != nil, "needs the hc command"), .atOnce(8)) struct AppModelTests {
    /// The user's shell with a home that holds nothing of theirs. Their own files could ask a question, as Oh My Zsh does
    /// when it has an update, which would take the first key that a test types.
    private func withShellWithoutUserFiles(_ body: (LoginShell) async throws -> Void) async throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "pavonis-home-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        // Without this file, zsh asks a new user what to put in it.
        try Data("# Nothing\n".utf8).write(to: home.appending(path: ".zshrc"))
        var environment = ProcessInfo.processInfo.environment
        environment["HOME"] = home.path
        try await body(LoginShell(from: environment))
    }

    /// Runs the app's model for one test, with a shell that reads nothing of the user when the test gives none.
    /// SwiftTerm without Metal, as a pipeline may have no graphics card.
    func withModel(
        of core: TestCore, own: OwnCore? = nil, shell: LoginShell? = nil, lastFile: URL? = nil,
        tickets: SpaceTickets = SpaceTickets(), marks: ReadingMarks = ReadingMarks(),
        guides: ReviewGuides = ReviewGuides(), notes: ReviewNotes = ReviewNotes(),
        cloud: CloudFollowing = CloudFollowing(), conversations: Conversations = Conversations(),
        _ body: (AppModel) async throws -> Void
    ) async throws {
        guard let shell else {
            return try await withShellWithoutUserFiles { shell in
                try await withModel(
                    of: core, own: own, shell: shell, lastFile: lastFile, tickets: tickets, marks: marks,
                    guides: guides, notes: notes, cloud: cloud, conversations: conversations, body)
            }
        }
        let model = AppModel(
            endpoint: core.endpoint, core: own, shell: shell, lastFile: lastFile, tickets: tickets, marks: marks,
            guides: guides, notes: notes, cloud: cloud, conversations: conversations, metal: false)
        model.host.container.setFrameSize(CGSize(width: 1200, height: 800))
        let running = Task { await model.run() }
        let result: Result<Void, any Error>
        do { result = .success(try await body(model)) } catch { result = .failure(error) }
        running.cancel()
        await running.value
        try result.get()
    }

    func isOnline(_ model: AppModel) -> Bool { if case .online = model.link { true } else { false } }
    func isOffline(_ model: AppModel) -> Bool { if case .offline = model.link { true } else { false } }

    func view(of model: AppModel) -> TerminalView? { model.host.container.shownView as? TerminalView }

    func screen(of model: AppModel) -> String {
        String(decoding: view(of: model)?.getBufferAsData() ?? Data(), as: UTF8.self)
    }

    /// Ends in the same call as the keyboard.
    func type(_ text: String, in view: TerminalView?) throws { try #require(view).send(txt: text) }

    func show(_ address: String, in model: AppModel) async throws {
        try await eventually("\(address) in the list") { model.items[address] != nil }
        model.selection = address
        try await eventually("\(address) on screen") { model.host.phase == .live }
    }

    /// As "Back to read-only" in the menu does.
    func stopTyping(in model: AppModel) async throws {
        model.setAccess(.watching)
        try await eventually("a session to read") { model.host.phase == .live }
    }

    func startTyping(in model: AppModel) async throws {
        model.setAccess(.typing)
        #expect(model.host.access == .typing)
        try await eventually("a session to type in") { model.host.phase == .live }
    }

    /// The installed core, as if the app had brought it under this version.
    func withOwnCore(
        of core: TestCore, version: String? = nil, _ body: (OwnCore) async throws -> Void
    ) async throws {
        let hc = URL(filePath: try #require(TestCore.hc)).resolvingSymlinksInPath()
        let folder = FileManager.default.temporaryDirectory.appending(path: "pavonis-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let shipped = folder.appending(path: "Herdr Core.app")
        let files = FileManager.default
        try files.createDirectory(
            at: shipped.appending(path: "Contents/MacOS"), withIntermediateDirectories: true)
        try files.copyItem(at: hc, to: shipped.appending(path: "Contents/MacOS/herdr-core"))
        let real = try await core.hc("--version").split(separator: " ").last.map(String.init)
        let number = try #require(version ?? real).trimmingCharacters(in: .whitespacesAndNewlines)
        try PropertyListEncoder().encode(["CFBundleShortVersionString": number])
            .write(to: shipped.appending(path: "Contents/Info.plist"))
        try await body(
            OwnCore(shipped: shipped, folder: folder.appending(path: "cores"), endpoint: core.endpoint))
    }

    @Test func startsItsOwnCoreAndLeavesItRunning() async throws {
        try await TestCore.with(started: false) { core in
            try await withOwnCore(of: core) { own in
                try await withModel(of: core, own: own) { model in
                    try await eventually("online") { isOnline(model) }
                }
                let program = try await core.run("sleep 60")
                let pid = try await core.pid(of: program)
                try await withModel(of: core, own: own) { model in
                    try await eventually("the program of before") { model.items[program]?.isLive == true }
                }
                #expect(try await core.pid(of: program) == pid)
            }
        }
    }

    @Test func replacesAnOlderCoreWithoutEndingItsPrograms() async throws {
        try await TestCore.with { core in
            let program = try await core.run("sleep 60")
            let pid = try #require(try await core.pid(of: program))
            let before = try await core.pid()
            try await withOwnCore(of: core, version: "999.0.0") { own in
                try await withModel(of: core, own: own) { model in
                    try await eventually("online with the program") {
                        isOnline(model) && model.items[program]?.isLive == true
                    }
                }
            }
            #expect(try await core.pid() != before)
            #expect(try await core.pid(of: program) == pid)
        }
    }

    /// After a click, the window computes its layout before the main thread runs anything else.
    @Test func theScreenArrivesWhileTheMainThreadIsBusy() async throws {
        try await TestCore.with { core in
            let address = try await core.run("printf 'déjà vu'; read line")
            try await withModel(of: core) { model in
                // Shown once before, so that its text is surely in the core.
                try await show(address, in: model)
                try await eventually("the text") { screen(of: model).contains("déjà vu") }
                model.selection = nil

                model.selection = address
                usleep(500_000)
                await withCheckedContinuation { turn in DispatchQueue.main.async { turn.resume() } }
                #expect(screen(of: model).contains("déjà vu"))
            }
        }
    }

    @Test func showsTheSelectedSessionThenItsEnd() async throws {
        try await TestCore.with { core in
            let address = try await core.run("printf 'déjà vu'; read line; printf \"got $line\"; read line")
            try await withModel(of: core) { model in
                try await eventually("the session") { model.items[address] != nil }
                model.selection = address
                try await eventually("first screen") { screen(of: model).contains("déjà vu") }
                try await eventually("live") { model.host.phase == .live }
                #expect(model.host.grid != nil)

                try await core.hc("send", address, "hello")
                try await eventually("live output") { screen(of: model).contains("got hello") }
                try await core.hc("send", address, "bye")
                try await eventually("end") { model.host.phase == .ended && model.items[address]?.isLive != true }
            }
        }
    }

    /// The next session is asked for before the one before has answered.
    @Test func fastSwitchesEndOnTheRightSession() async throws {
        try await TestCore.with { core in
            let loop = "while :; do printf 'NAME '; sleep 0.01; done"
            let one = try await core.run(loop.replacingOccurrences(of: "NAME", with: "one"))
            let two = try await core.run(loop.replacingOccurrences(of: "NAME", with: "two"))
            try await withModel(of: core) { model in
                try await eventually("both sessions") { model.items.count == 2 }
                for turn in 0..<100 {
                    model.selection = turn.isMultiple(of: 2) ? one : two
                    // Some switches come at once, others while the screen before is being painted.
                    if !turn.isMultiple(of: 3) { try await Task.sleep(for: .milliseconds(turn % 7)) }
                    #expect(!screen(of: model).contains(turn.isMultiple(of: 2) ? "two" : "one"))
                }
                try await eventually("the last session") { screen(of: model).contains("two") }
                #expect(!screen(of: model).contains("one"))
            }
        }
    }

    @Test func aSmallerWindowShowsTheWholeScreenAgain() async throws {
        try await TestCore.with { core in
            let address = try await core.run("printf 'still here'; sleep 60")
            // Another viewer gives it a size that both windows can show whole.
            let grid = Grid(cols: 100, rows: 30)
            let (connection, _) = try await CoreConnection.connect(to: core.endpoint)
            defer { connection.disconnect() }
            _ = try await connection.attach(address, size: grid) { _ in }
            try await withModel(of: core) { model in
                try await eventually("the session") { model.items[address] != nil }
                model.selection = address
                try await eventually("first screen") {
                    model.host.grid == grid && screen(of: model).contains("still here")
                }
                let before = try #require(view(of: model)).font.pointSize

                let container = model.host.container
                container.setFrameSize(CGSize(width: 800, height: 560))
                try await eventually("a smaller text") { view(of: model).map { $0.font.pointSize < before } == true }
                #expect(screen(of: model).contains("still here"))
                let after = try #require(view(of: model))
                #expect(after.frame.width <= container.contentSize.width + 1)
                #expect(after.frame.height <= container.contentSize.height + 1)
                #expect(model.host.grid == grid, "watching must not change the size of the program")
            }
        }
    }

    /// What must not arrive is typed before something that does, on the same connection: had it been sent, it
    /// would be on the screen first. The terminal shows what it gets, even when no program reads it.
    @Test func typesOnlyInTheShownSessionAndNotWhenItIsOnlyRead() async throws {
        try await TestCore.with { core in
            let script = "while read line; do printf \"[NAME:$line]\"; done"
            let one = try await core.run(script.replacingOccurrences(of: "NAME", with: "one"))
            let two = try await core.run(script.replacingOccurrences(of: "NAME", with: "two"))
            try await withModel(of: core) { model in
                try await show(one, in: model)
                try await stopTyping(in: model)
                try type("watched\r", in: view(of: model))

                try await startTyping(in: model)
                try type("asked\r", in: view(of: model))
                try await eventually("typed keys") { screen(of: model).contains("[one:asked]") }
                #expect(!screen(of: model).contains("watched"))

                let left = view(of: model)
                model.selection = two
                // The one just left, and the new one before it is open.
                try type("switched\r", in: left)
                try type("switched\r", in: view(of: model))
                try await show(two, in: model)
                try type("switched\r", in: left)
                try type("end\r", in: view(of: model))
                try await eventually("keys in the second session") { screen(of: model).contains("[two:end]") }
                #expect(!screen(of: model).contains("switched"))

                try await show(one, in: model)
                try await startTyping(in: model)
                try type("end\r", in: view(of: model))
                try await eventually("keys in the first session") { screen(of: model).contains("[one:end]") }
                #expect(!screen(of: model).contains("switched"))

                model.setAccess(.watching)
                try type("stopped\r", in: view(of: model))
                try await eventually("watching again") { model.host.phase == .live }
                try type("stopped\r", in: view(of: model))
                try await startTyping(in: model)
                try type("last\r", in: view(of: model))
                try await eventually("the last keys") { screen(of: model).contains("[one:last]") }
                #expect(!screen(of: model).contains("stopped"))
            }
        }
    }

    /// The program set the mode of its arrows before the session was opened here.
    @Test func keysReachAShellAndFollowItsModes() async throws {
        func press(
            _ characters: String, _ plain: String? = nil, key: UInt16 = 0, _ modifiers: NSEvent.ModifierFlags = [],
            in view: TerminalView?
        ) throws {
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
                characters: characters, charactersIgnoringModifiers: plain ?? characters, isARepeat: false,
                keyCode: key)
            try #require(view).keyDown(with: #require(event))
        }

        try await TestCore.with { core in
            let shell = try await core.run("LC_ALL=en_US.UTF-8 PS1='ready> ' exec zsh -f")
            let keys = try await core.run("stty raw -echo; printf '\\033[?1hready'; cat -v")
            try await withModel(of: core) { model in
                try await show(shell, in: model)
                try await startTyping(in: model)
                let view = view(of: model)
                try await eventually("a prompt") { screen(of: model).contains("ready>") }
                for character in "echo " { try press(String(character), in: view) }
                // As the French layout gives them.
                try press("{", "(", key: 23, .option, in: view)
                for character in "é,ê" { try press(String(character), in: view) }
                try press("}", ")", key: 27, .option, in: view)
                try press("\r", key: 36, in: view)
                try await eventually("the line has run") { screen(of: model).contains("é ê") }

                try await show(keys, in: model)
                try await eventually("its modes") { screen(of: model).contains("ready") }
                try await startTyping(in: model)
                let up = try String(#require(UnicodeScalar(NSUpArrowFunctionKey)))
                try press("\u{3}", "c", key: 8, .control, in: self.view(of: model))
                try press(up, key: 126, [.function, .numericPad], in: self.view(of: model))
                try await eventually("the arrow in application mode") { screen(of: model).contains("^C^[OA") }
            }
        }
    }

    /// The programs asked for bracketed paste before the session was opened here.
    @Test func aPasteArrivesAsOneBlockAndOnlyWhenTyping() async throws {
        try await TestCore.with { core in
            let shell = try await core.run("PS1='ready> ' exec zsh -f")
            let keys = try await core.run("stty raw -echo; printf '\\033[?2004hready'; cat -v")
            try await withModel(of: core) { model in
                try await show(shell, in: model)
                try await eventually("a prompt") { screen(of: model).contains("ready>") }
                try await stopTyping(in: model)
                try #require(view(of: model)).pasteText("watched")
                try await startTyping(in: model)
                try #require(view(of: model)).pasteText("echo $((40+2))\necho $((50+5))")
                try await eventually("both lines") { screen(of: model).contains("50+5") }
                #expect(!screen(of: model).contains("42"), "the first line must wait for Return")
                try type("\r", in: view(of: model))
                try await eventually("both results") {
                    screen(of: model).contains("42") && screen(of: model).contains("55")
                }
                #expect(!screen(of: model).contains("watched"))

                try await show(keys, in: model)
                try await eventually("its modes") { screen(of: model).contains("ready") }
                try await startTyping(in: model)
                try #require(view(of: model)).pasteText("one,\u{1b}[201~two")
                try await eventually("the paste") { screen(of: model).contains("^[[200~one, [201~two^[[201~") }
            }
        }
    }

    /// Core answers most queries itself, but leaves this one (DECXCPR) to the terminal. It takes the size of
    /// whoever typed last, so a size that stays the same shows that the answer did not count as typing.
    @Test func answersQueriesOnlyWhenTypingAndNotAsKeys() async throws {
        try await TestCore.with { core in
            let address = try await core.run(
                """
                stty raw -echo
                while :; do
                  case $(dd bs=1 count=1 2>/dev/null) in q) tenths=10;; Q) tenths=250;; *) continue;; esac
                  stty min 0 time $tenths; printf '\\033[?6n'
                  answer=$(dd bs=32 count=1 2>/dev/null | tr -dc '0-9;R')
                  stty min 1 time 0; printf "<$answer>"
                done
                """)
            let (connection, _) = try await CoreConnection.connect(to: core.endpoint)
            defer { connection.disconnect() }
            let recorder = Recorder()
            _ = try await connection.observe(address, handler: recorder.onEvent)
            let (first, then) = (Grid(cols: 100, rows: 30), Grid(cols: 90, rows: 25))
            let other = try await connection.attach(address, size: first) { _ in }
            try await eventually("the first size") { recorder.grids.last == first }
            let before = recorder.grids

            try await withModel(of: core) { model in
                try await show(address, in: model)
                other.send(keys: Data("q".utf8))
                try await eventually("the program gave up") { recorder.text.contains("<>") }

                try await startTyping(in: model)
                let window = try #require(model.host.grid)
                other.resize(to: then)
                // The program goes on as soon as the answer is there, but gives a busy Mac 25 s for it.
                other.send(keys: Data("Q".utf8))
                try await eventually("an answer") { recorder.text.contains("R>") }
                try type("x", in: view(of: model))
                try await eventually("a key changes the size") { recorder.grids.last == window }
                #expect(recorder.grids == before + [window, then, window], "an answer may not change the size")
            }
        }
    }

    /// Core makes the reports. Those of the terminal would come twice, and count as keys.
    @Test func tellsTheProgramOnceWhenItHasTheKeyboard() async throws {
        try await TestCore.with { core in
            let address = try await core.run(
                """
                stty raw -echo; printf '\\033[?1004hready'
                while :; do printf "<$(dd bs=3 count=1 2>/dev/null | tr -d '\\033[')>"; done
                """)
            let (connection, _) = try await CoreConnection.connect(to: core.endpoint)
            defer { connection.disconnect() }
            try await withModel(of: core) { model in
                let window = HiddenWindow(showing: model.host.container)
                try await show(address, in: model)
                try await eventually("its modes") { screen(of: model).contains("ready") }
                #expect(window.firstResponder === view(of: model))
                let mine = try #require(model.host.grid)
                try await eventually("focus") { screen(of: model).contains("<I>") }

                // The other window has the keyboard before this one knows that it lost it.
                let theirs = Grid(cols: 90, rows: 25)
                let other = try await connection.attach(address, size: theirs) { _ in }
                try await eventually("the size of the other") { model.host.grid == theirs }
                window.isKey = false
                try await eventually("no focus any more") { screen(of: model).contains("<O>") }
                other.send(keys: Data("abc".utf8))
                try await eventually("keys of the other") { screen(of: model).contains("<abc>") }
                #expect(model.host.grid == theirs, "losing the focus may not take the size")

                window.isKey = true
                try await eventually("the size of the window") { model.host.grid == mine }
                model.setAccess(.watching)
                try await eventually("the size of the other again") { model.host.grid == theirs }
                try await eventually("the end") { screen(of: model).contains("<I><O><abc><I><O>") }
            }
        }
    }

    @Test func watchesAgainAfterTheCoreRestarts() async throws {
        try await TestCore.with { core in
            let address = try await core.run("sleep 60", kept: true)
            try await withModel(of: core) { model in
                try await show(address, in: model)
                try await startTyping(in: model)
                try await core.stop()
                try await eventually("nothing to type in") { model.host.access == .watching }
                try await core.start()
                try await eventually("the session again") { model.host.phase == .live }
                #expect(model.selection == address && model.host.access == .watching)
            }
        }
    }

    /// A core that stops ends its programs one by one and says so before it goes, which takes a second here.
    @Test func aCoreThatStopsIsNotTheEndOfTheSession() async throws {
        try await TestCore.with { core in
            let ended = try await core.run("printf 'last words'; sleep 60")
            let kept = try await core.run("sleep 60", kept: true)
            _ = try await core.run("trap '' HUP TERM; while :; do sleep 1; done")
            for address in [ended, kept] {
                try await withModel(of: core) { model in
                    try await show(address, in: model)
                    // The kept one is a new shell by the second round.
                    if address == ended {
                        try await eventually("its text") { screen(of: model).contains("last words") }
                    }
                    async let stopped: Void = core.stop()
                    try await eventually("offline") {
                        #expect(model.host.phase != .ended && model.items[address]?.isLive == true)
                        return isOffline(model)
                    }
                    #expect(model.lostAt != nil)
                    try await stopped
                    model.host.container.setFrameSize(CGSize(width: 700, height: 500))
                    // Longer than the window waits before it opens a session again.
                    try await Task.sleep(for: .milliseconds(300))
                    if address == ended {
                        #expect(screen(of: model).contains("last words"), "the last screen stays")
                    }

                    try await core.start()
                    try await eventually("online") { isOnline(model) }
                    #expect(model.selection == address && model.lostAt == nil)
                    if address == kept {
                        try await eventually("the session again") { model.host.phase == .live }
                    } else {
                        #expect(model.items[address]?.isLive == false, "its program did end")
                    }
                }
            }
        }
    }

    @Test func nothingIsTypedInAProgramThatOutlivesTheOthersWhenTheCoreStops() async throws {
        try await TestCore.with { core in
            _ = try await core.run("sleep 60")
            let shown = try await core.run("trap '' HUP TERM; while :; do sleep 1; done")
            try await withModel(of: core) { model in
                try await show(shown, in: model)
                try await startTyping(in: model)
                async let stopped: Void = core.stop()
                try await eventually("the loss") { model.lostAt != nil }
                #expect(isOnline(model), "the core still answers")
                #expect(!model.host.takesKeys && !model.canWrite(in: shown))
                try await stopped
            }
        }
    }

    @Test func waitsForACoreThatStartsLater() async throws {
        try await TestCore.with(started: false) { core in
            try await withModel(of: core) { model in
                try await eventually("offline") { isOffline(model) }
                try await core.start()
                try await eventually("online") { isOnline(model) }
            }
        }
    }

    @Test func comesBackWhenTheCoreRestarts() async throws {
        try await TestCore.with { core in
            let address = try await core.run("sleep 60")
            try await withModel(of: core) { model in
                try await eventually("the session") { model.items[address] != nil }
                model.selection = address
                try await eventually("the terminal") { model.host.grid != nil }

                try await core.stop()
                try await eventually("offline") { isOffline(model) }
                try await core.start()
                try await eventually("online") { isOnline(model) }
                let new = try await core.run("printf 'after restart'; sleep 60")
                try await eventually("a new session") { model.items[new] != nil }
                model.selection = new
                try await eventually("its screen") { screen(of: model).contains("after restart") }
            }
        }
    }
}
