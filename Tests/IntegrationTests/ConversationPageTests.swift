import AppKit
import Carbon.HIToolbox
import HerdrCore
import SwiftUI
import Testing

@testable import AgentConversation
@testable import Pavonis

/// The conversation of a session in a window that is not shown, on a real core, with a script named `claude` that
/// writes what hooks would.
extension AppModelTests {
    /// A home of its own, where the only `claude` is a script.
    private struct ClaudeHome {
        /// Its path has no link, as the program sees it, and is short enough for the socket of the questions.
        let home = "/private/tmp/pavonis-conversation-\(UUID().uuidString.prefix(8))"
        var shell: LoginShell { LoginShell(path: "/bin/sh", from: ["HOME": home]) }
        var journals: String { home + "/Conversations" }

        /// It adds to its journal the file of each line that it reads, and can say that it waits or works. `hold` asks
        /// as Claude Code does, with the hook of its settings, and `field` draws the field where a message is typed.
        private static let script = #"""
            #!/bin/sh
            say() { [ -n "$PAVONIS_JOURNAL" ] && cat "$HOME/said/$1" >> "$PAVONIS_JOURNAL"; }
            say start
            echo ready
            while read -r name; do
                case $name in
                    blocked|working) printf '\033]7501;state=%s:app=claude-code\007' "$name";;
                    hold) ("$HOME/hold" < "$HOME/said/question" > "$HOME/answer.part"
                        mv "$HOME/answer.part" "$HOME/answer") & ;;
                    field) printf '\033[2J\033[H─────\n❯ \033[2mTry it\033[0m\n─────\033[2;3H';;
                    *) printf '%s\n' "$name" >> "$HOME/read"; say "$name" 2>/dev/null; printf '[%s]\n' "$name";;
                esac
            done
            """#

        func make() throws {
            let files = FileManager.default
            try files.createDirectory(atPath: home + "/bin", withIntermediateDirectories: true)
            try files.createDirectory(atPath: home + "/said", withIntermediateDirectories: true)
            try files.createDirectory(atPath: home + "/web", withIntermediateDirectories: true)
            try "export PATH=\"$HOME/bin:/usr/bin:/bin\"\n"
                .write(toFile: home + "/.profile", atomically: true, encoding: .utf8)
            try Self.script.write(toFile: home + "/bin/claude", atomically: true, encoding: .utf8)
            try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: home + "/bin/claude")
            try ("#!/bin/zsh -f\n" + ClaudeHooks.holdScript).write(
                toFile: home + "/hold", atomically: true, encoding: .utf8)
            try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: home + "/hold")
            try say("start", [("SessionStart", ["source": "startup"])])
        }

        /// What `hold` asks. Its answer goes in `answer`, which is empty when the terminal was first.
        func ask(_ tool: String, _ input: [String: Any]) throws {
            try? FileManager.default.removeItem(atPath: home + "/answer")
            let said: [String: Any] = ["session_id": "s", "tool_name": tool, "tool_input": input]
            try JSONSerialization.data(withJSONObject: said).write(to: URL(filePath: home + "/said/question"))
        }

        var answer: String? { try? String(contentsOfFile: home + "/answer", encoding: .utf8) }
        /// The messages that it got.
        var read: String { (try? String(contentsOfFile: home + "/read", encoding: .utf8)) ?? "" }

        /// What the script writes when it is sent `name`.
        func say(_ name: String, _ events: [(String, [String: Any])]) throws {
            let lines = try events.map { event, said in
                var object = said
                object["session_id"] = "s"
                object["hook_event_name"] = event
                let data = try JSONSerialization.data(withJSONObject: object)
                return "\(Date().timeIntervalSince1970) \(String(decoding: data, as: UTF8.self))\n"
            }
            try lines.joined().write(toFile: home + "/said/\(name)", atomically: true, encoding: .utf8)
        }

        func turn(_ name: String, asking prompt: String, answering text: String) throws {
            try say(
                name,
                [
                    ("UserPromptSubmit", ["prompt": prompt]),
                    ("MessageDisplay", ["message_id": name, "index": 0, "final": true, "delta": text]),
                    ("Stop", [:]),
                ])
        }
    }

    private func withClaude(_ body: (TestCore, ClaudeHome, Space) async throws -> Void) async throws {
        let home = ClaudeHome()
        try home.make()
        defer { try? FileManager.default.removeItem(atPath: home.home) }
        try await TestCore.with { core in
            try await body(core, home, Space(name: "Atelier", folder: home.home + "/web"))
        }
    }

    private func withClaudeModel(
        _ core: TestCore, _ home: ClaudeHome, _ body: (AppModel) async throws -> Void
    ) async throws {
        try await withModel(
            of: core, shell: home.shell, conversations: Conversations(folder: URL(filePath: home.journals)), body)
    }

    /// Starts `claude` and waits for its first line in the journal.
    private func startClaude(_ argv: [String] = ["claude"], in space: Space, _ model: AppModel) async throws -> String {
        try await eventually("online") { isOnline(model) }
        if model.spaces.isEmpty { try await model.editSpaces { $0.add(space) } }
        let before = model.selection
        try await model.start(argv, in: space)
        try await eventually("claude is shown") { model.selection != before && model.host.phase == .live }
        try await eventually("ready") { screen(of: model).contains("ready") }
        return try #require(model.selection)
    }

    /// Whether the page is longer than the window and shows its last line.
    private func isAtItsEnd(_ window: NSWindow) -> Bool {
        func scrolls(_ view: NSView) -> [NSScrollView] {
            view.subviews.flatMap { ([$0 as? NSScrollView].compactMap(\.self)) + scrolls($0) }
        }
        let long = scrolls(window.contentView ?? NSView()).filter {
            !$0.isHiddenOrHasHiddenAncestor && ($0.documentView?.frame.height ?? 0) > $0.contentSize.height + 200
        }
        return long.contains { abs($0.documentVisibleRect.maxY - ($0.documentView?.frame.height ?? 0)) < 2 }
    }

    /// What VoiceOver can read in the window: the labels, the values and the titles.
    func spoken(in window: NSWindow) -> [String] {
        // SwiftUI makes its tree of accessibility only for who asks for it, as VoiceOver does.
        NSApplication.shared.perform(
            NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true as NSNumber,
            with: "AXEnhancedUserInterface" as NSString)
        var found: [String] = []
        func walk(_ element: Any, depth: Int) {
            guard let element = element as? NSObject, depth < 60 else { return }
            for key in ["accessibilityLabel", "accessibilityValue", "accessibilityTitle"]
            where element.responds(to: NSSelectorFromString(key)) {
                if let text = element.value(forKey: key) as? String, !text.isEmpty { found.append(text) }
            }
            guard element.responds(to: NSSelectorFromString("accessibilityChildren")),
                let children = element.value(forKey: "accessibilityChildren") as? [Any]
            else { return }
            for child in children { walk(child, depth: depth + 1) }
        }
        if let content = window.contentView { walk(content, depth: 0) }
        return found
    }

    @Test func aClaudeCodeSessionIsReadAsAConversationOverItsTerminal() async throws {
        try await withClaude { core, home, space in
            try await withClaudeModel(core, home) { model in
                let page = ActivityWindow(model)
                let shell = try await core.run("cd '\(home.home)/web' && sleep 60")
                try await core.place(shell, in: space.id)
                try await eventually("online") { isOnline(model) }
                try await model.editSpaces { $0.add(space) }
                try await show(shell, in: model)
                try await page.expect("a title bar") { !page.titleItems.isEmpty }
                // It starts in the folder of the tests, a repository, which gives it « Modifications » until it has moved.
                try await eventually("the session in its folder") { model.items[shell]?.path == home.home + "/web" }
                let without = 5
                try await page.expectTitleBar("without the button", items: without)
                #expect(!model.toggleConversation() && model.page == .agents)

                let claude = try await startClaude(in: space, model)
                try await page.expect("its journal") { model.hasConversation(claude) }
                try await page.expectTitleBar("with the button", items: without + 1)

                let record = try #require(try await core.terminal(claude))
                let journal = try #require(model.items[claude]?.journal)
                #expect(record.argv == ["claude", "--settings", home.journals + "/hooks.json"])
                #expect(record.labels[SessionItem.journalLabel] == journal)
                #expect(FileManager.default.fileExists(atPath: home.journals + "/\(journal).jsonl"))
                let mode = try FileManager.default.attributesOfItem(atPath: home.journals)[.posixPermissions]
                #expect(mode as? Int == 0o700)

                let size = model.host.container.frame.size
                #expect(model.toggleConversation())
                #expect(model.page == .conversation && model.listed == .session(claude))
                try await page.expect("empty") { spoken(in: page.window).contains("Rien n’a encore été dit.") }
                try await page.expectTitleBar("on the conversation", items: without + 1)

                try home.turn("first", asking: "Exclus les frais", answering: "Je calcule le **plafond**.")
                try await core.hc("send", claude, "first")
                try await page.expect("the live lines, not \(spoken(in: page.window))") {
                    let text = spoken(in: page.window).joined(separator: "\n")
                    return text.contains("Exclus les frais") && text.contains("Je calcule le plafond.")
                }
                #expect(model.host.container.frame.size == size)
                // Nothing reaches the terminal under it, whatever asks for the keys.
                model.host.takeKeyboard()
                #expect(
                    page.window.firstResponder !== view(of: model) && model.host.container.isHiddenOrHasHiddenAncestor)
                let after = try #require(try await core.terminal(claude))
                #expect((after.cols, after.rows) == (record.cols, record.rows), "the terminal keeps its grid")

                // What comes next is in sight each time, not only once.
                let long = (1...30).map { "Ligne \($0).\n\n" }.joined()
                for name in ["second", "third"] {
                    try home.turn(name, asking: "La suite \(name)", answering: long)
                    try await core.hc("send", claude, name)
                    try await page.expect("the page at the end of the \(name)") {
                        spoken(in: page.window).contains("La suite \(name)") && isAtItsEnd(page.window)
                    }
                }

                // It waits: the page says what it asks, and leads to the terminal to answer.
                let question: [String: Any] = [
                    "questions": [["question": "Garder les frais ?", "options": [["label": "Oui, toujours"]]]]
                ]
                try home.say(
                    "ask",
                    [("PreToolUse", ["tool_name": "AskUserQuestion", "tool_use_id": "q", "tool_input": question])])
                try await core.hc("send", claude, "ask")
                try await core.hc("send", claude, "blocked")
                try await page.expect("the question, not \(spoken(in: page.window))") {
                    let text = spoken(in: page.window).joined(separator: "\n")
                    return text.contains("Garder les frais ?") && text.contains("Oui, toujours")
                        && text.contains("Répondre dans le terminal")
                }
                model.answer(claude)
                #expect(model.page == .agents && model.host.access == .typing && !model.host.container.isHidden)
                try await page.expect("the keys on the terminal") { page.window.firstResponder === view(of: model) }

                // Esc goes back, and ⇧⌘L both ways.
                #expect(model.toggleConversation())
                try await page.expect("the page has the keys") { page.keys != nil }
                try page.escape()
                #expect(model.page == .agents && model.selection == claude)
                #expect(model.toggleConversation() && model.toggleConversation() && model.page == .agents)

                // Another session is shown as its terminal.
                #expect(model.toggleConversation())
                model.listed = .session(shell)
                #expect(model.page == .agents && model.selection == shell)
            }
        }
    }

    @Test func aQuestionIsAnsweredFromEachSideInTurn() async throws {
        try await withClaude { core, home, space in
            try await withClaudeModel(core, home) { model in
                let page = ActivityWindow(model)
                let claude = try await startClaude(in: space, model)
                try await page.expect("its journal") { model.hasConversation(claude) }
                let journal = try #require(model.items[claude]?.journal)
                #expect(model.toggleConversation())
                @MainActor func held() -> Conversations.Asked? { model.conversations.question(in: journal, of: "s") }
                @MainActor func ask() async throws -> HeldQuestion {
                    try await core.hc("send", claude, "hold")
                    try await eventually("held") { held()?.isAnswered == false }
                    try await core.hc("send", claude, "blocked")
                    try await eventually("waits") { model.items[claude]?.status == .waiting }
                    return try #require(held()?.question)
                }

                // The questions are under a text that is longer than the page.
                try home.turn("long", asking: "Raconte", answering: (1...30).map { "Ligne \($0).\n\n" }.joined())
                try await core.hc("send", claude, "long")
                try await page.expect("the text") { spoken(in: page.window).contains("Raconte") }

                // From the page. The card stays until the agent goes on.
                try home.ask("Bash", ["command": "touch published", "description": "Publier"])
                let tool = try await ask()
                try await page.expect("the buttons, not \(spoken(in: page.window))") {
                    let text = spoken(in: page.window)
                    return ["Autoriser : Publier ?", "touch published", "Autoriser", "Refuser"].allSatisfy(
                        text.contains)
                }
                try await page.expect("the first question in sight") { isAtItsEnd(page.window) }
                #expect(home.answer == nil && model.conversations.answer(tool, .allow))
                try await eventually("allowed") { home.answer?.contains("\"allow\"") == true }
                #expect(held()?.isAnswered == true && !model.conversations.answer(tool, .refuse))
                try await page.expect("said") { spoken(in: page.window).contains("Réponse envoyée") }
                try await core.hc("send", "--force", claude, "working")
                try await eventually("gone") { held() == nil }

                // From the terminal: its hook ends without an answer.
                let question: [String: Any] = [
                    "question": "Garder ?", "options": [["label": "Oui"], ["label": "Non"]],
                ]
                try home.ask("AskUserQuestion", ["questions": [question]])
                let choice = try await ask()
                try await page.expect("the options") { spoken(in: page.window).contains("Garder ?") }
                // The page got shorter between the two, without the card of the first one.
                try await page.expect("the next question in sight") { isAtItsEnd(page.window) }
                try await core.hc("send", "--force", claude, "working")
                try await eventually("left") { home.answer == "" }
                #expect(held() == nil && !model.conversations.answer(choice, .choices(["Garder ?": ["Oui"]])))
                try await page.expect("no card") { !spoken(in: page.window).contains("Garder ?") }

                // Two at once: the page cannot know which one the terminal shows, so both are for the terminal.
                try home.ask("Read", ["file_path": "/a"])
                _ = try await ask()
                try home.ask("Read", ["file_path": "/b"])
                try await core.hc("send", "--force", claude, "hold")
                try await eventually("both left") { home.answer == "" && held() == nil }
                // The next one is for the page again, once the agent went on.
                try await core.hc("send", "--force", claude, "working")
                try await eventually("goes on") { model.items[claude]?.status == .working }
                try home.ask("Read", ["file_path": "/c"])
                let next = try await ask()
                #expect(model.conversations.answer(next, .allow))
                try await core.hc("send", "--force", claude, "working")
                try await eventually("gone again") { held() == nil }

                // One that the terminal does not show, as the agent does not wait, is given back to it.
                try home.ask("Bash", ["command": "ls"])
                try await core.hc("send", claude, "hold")
                try await eventually("given back") { home.answer == "" }
                #expect(held() == nil)
            }
        }
    }

    private func pressCommandReturn(in window: NSWindow) throws {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false,
            keyCode: UInt16(kVK_Return))
        #expect(window.performKeyEquivalent(with: try #require(event)))
    }

    @Test func aMessageIsSentOnlyAfterAnEmptyFieldAndTheAgentIsStopped() async throws {
        try await withClaude { core, home, space in
            try await withClaudeModel(core, home) { model in
                let page = ActivityWindow(model)
                let claude = try await startClaude(in: space, model)
                try await eventually("its journal") { model.hasConversation(claude) }
                #expect(model.toggleConversation())
                try await core.hc("send", claude, "working")
                try await eventually("an agent to read it") { model.items[claude]?.status == .working }

                // ⌘↩ goes to the field, then sends. Esc gives the keys back to the page.
                try await page.expect("the page has the keys") { page.keys != nil }
                try pressCommandReturn(in: page.window)
                try await page.expect("the field has the keys, not \(String(describing: page.window.firstResponder))") {
                    (page.window.firstResponder as? NSTextView)?.isEditable == true
                }
                (page.window.firstResponder as? NSTextView)?.insertText("brouillon", replacementRange: NSRange())
                try await page.expect("typed") { model.message(to: claude).text == "brouillon" }
                try pressCommandReturn(in: page.window)
                // Without the field of Claude Code, nobody knows what is typed there.
                try await page.expect("not sent") { model.message(to: claude).step == .failed(.halfTyped) }
                try page.escape()
                #expect(page.keys != nil && model.page == .conversation)

                model.type("  depuis la vue\n", to: claude)

                try await core.hc("send", claude, "field")
                try await eventually("the field") { model.host.hasEmptyPrompt }
                try await core.hc("keys", claude, "b", "r", "o", "u")
                try await eventually("half typed") { !model.host.hasEmptyPrompt }
                await model.sendMessage(to: claude)
                #expect(model.message(to: claude) == MessageDraft(text: "  depuis la vue\n", step: .failed(.halfTyped)))
                #expect(!home.read.contains("vue"))

                // The user sends it in the terminal.
                try await core.hc("keys", claude, "enter")
                try await eventually("sent") { home.read.hasSuffix("brou\n") }
                try await core.hc("send", claude, "field")
                try await eventually("the field again") { model.host.hasEmptyPrompt }
                await model.sendMessage(to: claude)
                #expect(model.message(to: claude) == MessageDraft())
                try await eventually("alone") { home.read.hasSuffix("brou\ndepuis la vue\n") }

                // It could answer a question.
                try await core.hc("send", claude, "blocked")
                try await eventually("waits") { model.items[claude]?.status == .waiting }
                model.type("Oui", to: claude)
                await model.sendMessage(to: claude)
                #expect(model.message(to: claude) == MessageDraft(text: "Oui", step: .failed(.waiting)))

                try await core.hc("send", "--force", claude, "working")
                try await eventually("works") { model.items[claude]?.status == .working }
                let stopping = Task { await model.stopAgent(of: claude) }
                try await eventually("Esc") { screen(of: model).contains("^[") }
                stopping.cancel()
            }
        }
    }

    @Test func aReopenedPavonisHasWhatWasWrittenMeanwhileAndARemovedSessionLosesItsJournal() async throws {
        try await withClaude { core, home, space in
            var claude = ""
            var journal = ""
            try await withClaudeModel(core, home) { model in
                claude = try await startClaude(in: space, model)
                try await eventually("its journal") { model.hasConversation(claude) }
                journal = home.journals + "/\(try #require(model.items[claude]?.journal)).jsonl"
            }
            // Files that are not journals, and what was left a while ago by a session that is gone.
            let old = [FileAttributeKey.modificationDate: Date(timeIntervalSinceNow: -120)]
            let left = home.journals + "/\(UUID().uuidString).jsonl"
            let recent = home.journals + "/\(UUID().uuidString).jsonl"
            let other = home.journals + "/notes.jsonl"
            for file in [left, recent, other] {
                try "{}\n".write(toFile: file, atomically: true, encoding: .utf8)
                if file != recent { try FileManager.default.setAttributes(old, ofItemAtPath: file) }
            }
            try home.turn("meanwhile", asking: "Et sans toi ?", answering: "Écrit sans Pavonis.")
            try await core.hc("send", claude, "meanwhile")
            try await eventually("written") {
                try String(contentsOfFile: journal, encoding: .utf8).contains("Et sans toi")
            }

            try await withClaudeModel(core, home) { model in
                let page = ActivityWindow(model)
                try await show(claude, in: model)
                try await eventually("its journal again") { model.hasConversation(claude) }
                #expect(!FileManager.default.fileExists(atPath: left))
                #expect([recent, other, journal].allSatisfy(FileManager.default.fileExists(atPath:)))
                #expect(model.toggleConversation())
                try await page.expect("what was written meanwhile") {
                    spoken(in: page.window).contains { $0.contains("Écrit sans Pavonis.") }
                }

                // Ended, it is still read. Removed, its journal goes with it.
                try await core.hc("kill", claude)
                try await eventually("ended") { model.items[claude]?.isLive == false }
                #expect(model.page == .conversation && model.hasConversation(claude))
                try await model.close(claude)
                try await eventually("its journal is gone") { !FileManager.default.fileExists(atPath: journal) }
                #expect(model.page == .agents && FileManager.default.fileExists(atPath: other))
            }
        }
    }

    @Test func aClaudeCodeWithSettingsOfItsOwnAndAStartedAgainOneKeepTheirArguments() async throws {
        try await withClaude { core, home, space in
            try await withClaudeModel(core, home) { model in
                let own = try await startClaude(["claude", "--settings", "{}"], in: space, model)
                let record = try #require(try await core.terminal(own))
                #expect(record.argv == ["claude", "--settings", "{}"])
                #expect(record.labels[SessionItem.journalLabel] == nil && model.items[own]?.journal == nil)
                #expect(!model.toggleConversation())

                let first = try await startClaude(in: space, model)
                try await eventually("its journal") { model.hasConversation(first) }
                let journal = try #require(model.items[first]?.journal)
                try await core.hc("kill", first)
                try await eventually("ended") { model.items[first]?.isLive == false }
                try await model.startAgain(first)
                try await eventually("another one") { model.selection != first && model.items[first] == nil }
                let again = try #require(model.selection)
                let second = try #require(try await core.terminal(again))
                #expect(second.argv == ["claude", "--settings", home.journals + "/hooks.json"])
                try await eventually("a journal of its own") { model.hasConversation(again) }
                #expect(model.items[again]?.journal != journal)
                try await eventually("the first one is gone") {
                    !FileManager.default.fileExists(atPath: home.journals + "/\(journal).jsonl")
                }
            }
        }
    }
}
