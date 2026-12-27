import AppKit
import HerdrCore
import SwiftUI
import Testing

@testable import Pavonis

/// The conversation of a session in a window that is not shown, on a real core, with a script named `claude` that
/// writes what hooks would.
extension AppModelTests {
    /// A home of its own, where the only `claude` is a script.
    private struct ClaudeHome {
        /// Its path has no link, as the program sees it.
        let home = "/private" + NSTemporaryDirectory() + "pavonis-conversation-\(UUID().uuidString.prefix(8))"
        var shell: LoginShell { LoginShell(path: "/bin/sh", from: ["HOME": home]) }
        var journals: String { home + "/Conversations" }

        /// It adds to its journal the file of each line that it reads, and can say that it waits or works.
        private static let script = #"""
            #!/bin/sh
            say() { [ -n "$PAVONIS_JOURNAL" ] && cat "$HOME/said/$1" >> "$PAVONIS_JOURNAL"; }
            say start
            echo ready
            while read -r name; do
                case $name in
                    blocked|working) printf '\033]7501;state=%s:app=claude-code\007' "$name";;
                    *) say "$name"; printf '[%s]\n' "$name";;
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
            try say("start", [("SessionStart", ["source": "startup"])])
        }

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
    private func spoken(in window: NSWindow) -> [String] {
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
                try await Task.sleep(for: .milliseconds(200))
                let without = page.titleItems.count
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
