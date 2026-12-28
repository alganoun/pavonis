import AppKit
import HerdrCore
import SwiftUI
import Testing

@testable import AgentConversation
@testable import Pavonis

/// Codex and OpenCode as conversations, on a real core, with programs of the same names that say what they would.
extension AppModelTests {
    /// A home of its own, where the only agents are made up.
    private struct AgentHome {
        let home = "/private/tmp/pavonis-agents-\(UUID().uuidString.prefix(8))"
        var shell: LoginShell { LoginShell(path: "/bin/sh", from: ["HOME": home]) }
        /// As long as the real one, with a space: more than a socket takes.
        var journals: String {
            home + "/Application Support/Pavonis/Conversations/\(String(repeating: "x", count: 40))"
        }

        /// It writes what the plugin of Pavonis would, and does what it is asked in its file. `mute` says nothing.
        private static let openCode = #"""
            #!/bin/sh
            say() { [ -e "$HOME/mute" ] || printf '%s\n' "$1" >> "$PAVONIS_JOURNAL"; }
            says() { say "{\"session\":\"s\",\"message\":{\"id\":\"$1\",\"type\":\"user\",\"text\":\"$2\",\"time\":{\"created\":1000}}}"; }
            now() { say "{\"session\":\"s\",\"status\":\"$1\",\"permissions\":[$2],\"forms\":[]}"; }
            printf '%s' "$OPENCODE_CLI_CONFIG_CONTENT" > "$HOME/settings"
            commands="${PAVONIS_JOURNAL%.jsonl}.in"
            : > "$commands"
            say '{"shown":"s","version":"2.6.6"}'
            say '{"session":"s","again":true,"folder":"/w"}'
            says m1 "Bonjour"
            now idle
            echo ready
            (tail -f -n +1 "$commands" & echo $! > "$HOME/tail"; wait) | while read -r line; do
                id=$(printf '%s' "$line" | sed 's/.*"id":"\([^"]*\)".*/\1/')
                case $line in
                    *'"field"'*) if [ -e "$HOME/typed" ]; then say "{\"did\":\"$id\",\"error\":\"field\"}"; continue; fi;;
                    *'"answer":"once"'*) now idle; says m3 "Permis";;
                esac
                [ "$line" = "{\"id\":\"$id\"}" ] && echo stopped >> "$HOME/stops"
                say "{\"did\":\"$id\"}"
            done &
            while read -r name; do
                case $name in
                    blocked|working) printf '\033]7501;state=%s:app=opencode\007' "$name";;
                    ask)
                        say '{"session":"s","message":{"id":"m2","type":"assistant","time":{"created":2000}}}'
                        say '{"session":"s","of":"m2","index":0,"part":{"type":"tool","id":"t","name":"shell","state":{"status":"running","input":{"command":"touch x"}}}}'
                        now running '{"id":"p","source":{"id":"t"}}';;
                    frais) says m4 "Et les frais";;
                    change) say '{"failed":"x is not a function","version":"3.0.0"}';;
                esac
                printf '[%s]\n' "$name"
            done
            kill "$(cat "$HOME/tail")"
            """#

        func make() throws {
            let files = FileManager.default
            for folder in ["bin", "web"] {
                try files.createDirectory(atPath: "\(home)/\(folder)", withIntermediateDirectories: true)
            }
            try "export PATH=\"$HOME/bin:/usr/bin:/bin\"\n"
                .write(toFile: home + "/.profile", atomically: true, encoding: .utf8)
            let script = URL(filePath: #filePath).deletingLastPathComponent()
                .appending(path: "../../scripts/fake-codex.py").standardizedFileURL.path
            // In the place of the shell, so that a signal reaches it.
            let codex = """
                #!/bin/sh
                [ -e "$HOME/broken" ] && export FAKE_CODEX=broken
                exec /usr/bin/python3 '\(script)' "$@"
                """
            for (name, text) in ["codex": codex, "opencode": Self.openCode] {
                try text.write(toFile: home + "/bin/" + name, atomically: true, encoding: .utf8)
                try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: home + "/bin/" + name)
            }
        }

        func mark(_ name: String) throws { try "".write(toFile: "\(home)/\(name)", atomically: true, encoding: .utf8) }
    }

    private func withAgents(
        patience: Duration = .seconds(20), _ prepare: (AgentHome) throws -> Void = { _ in },
        _ body: (TestCore, AgentHome, AppModel, Space) async throws -> Void
    ) async throws {
        let home = AgentHome()
        try home.make()
        try prepare(home)
        defer { try? FileManager.default.removeItem(atPath: home.home) }
        try await TestCore.with { core in
            let conversations = Conversations(folder: URL(filePath: home.journals), patience: patience)
            try await withModel(of: core, shell: home.shell, conversations: conversations) { model in
                try await eventually("online") { isOnline(model) }
                let space = Space(name: "Atelier", folder: home.home + "/web")
                try await model.editSpaces { $0.add(space) }
                try await body(core, home, model, space)
            }
        }
    }

    private func start(_ argv: [String], in space: Space, _ model: AppModel) async throws -> SessionItem {
        let before = model.selection
        try await model.start(argv, in: space)
        try await eventually("it is shown") { model.selection != before && model.host.phase == .live }
        try await eventually("ready") { screen(of: model).contains("ready") }
        return try #require(model.selection.flatMap { model.items[$0] })
    }

    /// Whether the page has all of these words.
    private func says(_ page: ActivityWindow, _ words: String...) -> Bool {
        let text = spoken(in: page.window).joined(separator: "\n")
        return words.allSatisfy(text.contains)
    }

    @Test func aCodexSessionIsReadThroughAServerOfItsOwn() async throws {
        try await withAgents { core, home, model, space in
            let page = ActivityWindow(model)
            let codex = try await start(["codex", "-m", "x"], in: space, model)
            let address = codex.address
            let record = try #require(try await core.terminal(address))
            #expect(record.argv == [home.journals + "/codex", "codex", "-m", "x"])
            #expect(codex.program == "Codex")
            try await page.expect("its conversation") { model.hasConversation(address) }

            // Before the page is there, and in several pages of history.
            for word in ["un", "deux", "trois"] { try await core.hc("send", address, word) }
            #expect(model.toggleConversation())
            try await page.expect("the whole history, not \(spoken(in: page.window))") {
                says(page, "un", "Réponse à deux.", "Réponse à trois.", "Codex")
            }
            try await core.hc("send", address, "quatre")
            try await page.expect("what comes") { says(page, "Réponse à quatre.") }

            // Another conversation in the same terminal, empty until its first message, which comes from here.
            try await core.hc("send", address, "new")
            try await page.expect("the new one") { says(page, "Rien n’a encore été dit.") && !says(page, "quatre") }
            let feed = try #require(model.conversation(of: codex))
            try await feed.send("cinq")
            try await page.expect("its first message") { says(page, "Réponse à cinq.") && !says(page, "quatre") }

            // A Pavonis that comes later does not guess which of the two is on screen.
            let name = try #require(codex.journal)
            let late = CodexLink(
                socket: "\(home.journals)/\(name).sock", journal: URL(filePath: "\(home.journals)/\(name).jsonl"))
            let running = Task { await late.run() }
            var states = await late.watch().makeAsyncIterator()
            var seen = await states.next()
            while seen?.problem != .unsure { seen = await states.next() }
            #expect(seen?.conversation == nil)
            await #expect(throws: DeliveryProblem.noAnswer) { try await late.send("perdu") }
            try await core.hc("send", address, "six")
            while seen?.problem != nil || seen?.conversation?.items.count != 4 { seen = await states.next() }
            running.cancel()
            await running.value

            // A permission is allowed here, and the terminal goes on.
            try await core.hc("send", address, "ask")
            try await core.hc("send", address, "blocked")
            try await page.expect("the question") { says(page, "Autoriser : touch x ?", "Refuser") }
            let journal = try #require(codex.journal)
            let asked = try #require(model.conversations.pending(in: journal, feed))
            #expect(asked.question.details == "touch x")
            model.conversations.answer(asked, in: journal, feed, .allow)
            try await page.expect("the end of the question") { model.conversations.pending(in: journal, feed) == nil }
            #expect(feed.state.conversation?.isWorking == false)

            try await core.hc("send", "--force", address, "work")
            try await page.expect("a turn") { feed.state.conversation?.isWorking == true }
            try await core.hc("send", "--force", address, "working")
            try await page.expect("it works") { codex.status == .working }
            await model.stopAgent(of: address)
            try await page.expect("the stop") { says(page, "Interrompu") }

            // A command is for the terminal.
            model.type("/new", to: address)
            await model.sendMessage(to: address)
            #expect(model.message(to: address).step == .failed(.command))
            model.type("sept", to: address)
            await model.sendMessage(to: address)
            try await page.expect("the message, not \(model.message(to: address))") { says(page, "Réponse à sept.") }
            #expect(model.message(to: address).text.isEmpty)

            // A Codex that changed is said, with the way to its terminal.
            try await core.hc("send", "--force", address, "change")
            try await page.expect("why, not \(spoken(in: page.window))") {
                says(page, "Codex 9.9.9 ne répond pas comme prévu", "Voir le terminal")
            }

            // Its server ends with it, and nothing stays of it.
            let socket = "\(home.journals)/\(journal).sock"
            #expect(FileManager.default.fileExists(atPath: socket))
            try await core.hc("kill", address)
            try await eventually("the end of its server") { !FileManager.default.fileExists(atPath: socket) }
            try await eventually("it has ended") { !codex.isLive }
            try await model.startAgain(address)
            try await eventually("another one") { model.selection != address && model.selection != nil }
            let again = try #require(model.selection)
            let next = try #require(try await core.terminal(again))
            #expect(next.argv == record.argv && next.labels[SessionItem.journalLabel] != journal)
        }
    }

    @Test func aCodexWithoutItsServerIsInItsTerminalAndThePageSaysWhy() async throws {
        try await withAgents {
            try $0.mark("broken")
        } _: { core, _, model, space in
            let page = ActivityWindow(model)
            let codex = try await start(["codex"], in: space, model)
            try await core.hc("send", codex.address, "un")
            try await eventually("its terminal") { screen(of: model).contains("[un]") }
            try await page.expect("its button") { model.hasConversation(codex.address) }
            #expect(model.toggleConversation())
            try await page.expect("why") { says(page, "Le serveur de Codex n’a pas démarré.", "Voir le terminal") }
        }
    }

    @Test func aCodexThatIsNotThereIsStillAnErrorOfItsLaunch() async throws {
        try await withAgents {
            try FileManager.default.removeItem(atPath: $0.home + "/bin/codex")
        } _: {
            _, _, model, space in
            await #expect(throws: CoreError.self) { try await model.start(["codex"], in: space) }
        }
    }

    @Test func anOpenCodeSessionIsReadThroughItsPlugin() async throws {
        try await withAgents { core, home, model, space in
            let page = ActivityWindow(model)
            let openCode = try await start(["opencode"], in: space, model)
            let address = openCode.address
            #expect(try await core.terminal(address)?.argv == ["opencode"])
            let plugin = home.journals + "/opencode"
            let settings = try JSONDecoder().decode(
                [String: [String]].self, from: Data(contentsOf: URL(filePath: home.home + "/settings")))
            #expect(settings == ["plugins": [plugin]])
            #expect(FileManager.default.contents(atPath: plugin + "/tui.js") == OpenCodeLaunch.plugin)

            try await page.expect("its conversation") { model.hasConversation(address) }
            #expect(model.toggleConversation())
            try await page.expect("what was said") { says(page, "Bonjour") }

            try await core.hc("send", address, "ask")
            try await core.hc("send", address, "blocked")
            try await page.expect("the question, not \(spoken(in: page.window))") {
                says(page, "Autoriser : touch x ?", "OpenCode")
            }
            let (journal, feed) = (try #require(openCode.journal), try #require(model.conversation(of: openCode)))
            let asked = try #require(model.conversations.pending(in: journal, feed))
            model.conversations.answer(asked, in: journal, feed, .allow)
            try await page.expect("it goes on") { feed.state.question == nil && feed.answered == nil }

            // A message is typed in its terminal, unless something is there already.
            try await core.hc("send", "--force", address, "working")
            try await page.expect("it works") { openCode.status == .working }
            try home.mark("typed")
            model.type("frais", to: address)
            await model.sendMessage(to: address)
            #expect(model.message(to: address).step == .failed(.halfTyped))
            try FileManager.default.removeItem(atPath: home.home + "/typed")
            model.type("frais", to: address)
            await model.sendMessage(to: address)
            try await page.expect("the message, not \(model.message(to: address))") { says(page, "Et les frais") }

            try await core.hc("send", "--force", address, "change")
            try await page.expect("why") { says(page, "OpenCode 3.0.0 ne répond pas comme prévu", "Voir le terminal") }
        }
    }

    @Test func anOpenCodeThatSaysNothingIsSaid() async throws {
        try await withAgents(patience: .seconds(1)) {
            try $0.mark("mute")
        } _: { _, _, model, space in
            let page = ActivityWindow(model)
            let openCode = try await start(["opencode"], in: space, model)
            try await page.expect("its button") { model.hasConversation(openCode.address) }
            #expect(model.toggleConversation())
            try await page.expect("why") { says(page, "OpenCode n’a rien dit à Pavonis", "Voir le terminal") }
        }
    }

    // MARK: Notes on the changes

    /// Starts an agent in a repository, and writes a note on what it changes, on the page of the changes.
    private func startWithNote(
        _ program: String, _ home: AgentHome, in space: Space, _ model: AppModel, _ page: ActivityWindow
    ) async throws -> (SessionItem, BranchReview, ReviewNote) {
        let folder = Folder(path: home.home + "/web")
        try await folder.git("init", "-q", "-b", "main")
        try folder.write("one\n", to: "a.txt")
        try await folder.commit()
        try folder.write("two\n", to: "a.txt")
        let item = try await start([program], in: space, model)
        try await page.expect("its conversation and its branch") {
            model.hasConversation(item.address) && model.branch != nil
        }
        #expect(model.toggleChanges())
        let review = model.review(of: item.address)
        try await page.expect("the change") { review.changes?.files.count == 1 }
        let file = try #require(review.changes?.files.first)
        let line = ReviewGuide.Line(number: 1, isRemoved: false)
        let note = ReviewNote(
            id: UUID(), path: file.path, line: line, version: file.fingerprint, code: "two", text: "")
        review.open(note)
        review.type("Non.")
        try await page.expect("the note") { review.notesToSend.count == 1 }
        return (item, review, note)
    }

    @Test func notesReachCodexApartFromWhatIsHalfTyped() async throws {
        try await withAgents { core, home, model, space in
            let page = ActivityWindow(model)
            let (codex, review, note) = try await startWithNote("codex", home, in: space, model, page)
            let address = codex.address

            try await core.hc("send", address, "working")
            try await page.expect("it works") { codex.status == .working }

            // Its conversation was never on screen.
            try await core.hc("keys", address, "b", "r", "o", "u")
            try await eventually("half typed") { screen(of: model).contains("brou") }
            await model.continueReview(in: address)
            #expect(review.sending == .sent(1) && review.notes.isEmpty)
            #expect(!screen(of: model).contains("Voici"))
            try await core.hc("keys", address, "enter")
            try await eventually("what was typed, alone") { screen(of: model).contains("[brou]") }
            #expect(model.toggleConversation())
            try await page.expect("the notes, alone") { says(page, "Voici une note", "Réponse à brou.") }
            #expect(model.toggleChanges())
            try await page.expect("the changes again") { review.changes != nil }

            // It could answer a question.
            review.open(note)
            review.type("Non.")
            try await core.hc("send", address, "blocked")
            try await page.expect("it waits") { codex.status == .waiting }
            await model.continueReview(in: address)
            #expect(review.notesToSend.count == 1)
            try await page.expect("why") { says(page, "réponds d’abord à sa question") }
        }
    }

    @Test func notesReachOpenCodeOnlyWhenNothingIsTyped() async throws {
        try await withAgents { core, home, model, space in
            let page = ActivityWindow(model)
            let (openCode, review, note) = try await startWithNote("opencode", home, in: space, model, page)
            let address = openCode.address

            try await core.hc("send", address, "working")
            try await page.expect("it works") { openCode.status == .working }

            try home.mark("typed")
            await model.continueReview(in: address)
            #expect(review.notesToSend.count == 1 && !screen(of: model).contains("Voici"))
            try await page.expect("why") { says(page, "le champ du terminal n’est pas vide") }
            try FileManager.default.removeItem(atPath: home.home + "/typed")
            await model.continueReview(in: address)
            #expect(review.sending == .sent(1) && review.notes.isEmpty)
            try await eventually("the notes") { screen(of: model).contains("[Voici une note") }

            // It could answer a question.
            review.open(note)
            review.type("Non.")
            try await core.hc("send", address, "blocked")
            try await page.expect("it waits") { openCode.status == .waiting }
            await model.continueReview(in: address)
            #expect(review.notesToSend.count == 1)
            try await page.expect("why") { says(page, "réponds d’abord à sa question") }
        }
    }
}
