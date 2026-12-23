import AppKit
import Carbon.HIToolbox
import Files
import HerdrCore
import Programs
import SwiftTerm
import SwiftUI
import Testing

@testable import Pavonis

/// The files of a session in a window that is not shown, on a real core and a repository of its own.
extension AppModelTests {
    /// What was asked to go on the clipboard.
    final class Copied {
        var texts: [String] = []
    }

    /// A folder that is removed after the test, with a repository in it unless asked for none.
    struct Folder {
        let path: String
        var environment: [String: String] {
            [
                "PATH": "/usr/bin:/bin", "HOME": path, "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1",
                "GIT_AUTHOR_NAME": "Test", "GIT_AUTHOR_EMAIL": "test@example.com", "GIT_COMMITTER_NAME": "Test",
                "GIT_COMMITTER_EMAIL": "test@example.com",
            ]
        }

        func git(_ arguments: String...) async throws {
            let result = try await output(
                of: "/usr/bin/git", arguments, environment, folder: path, timeout: .seconds(30))
            try #require(result.status == 0, "git \(arguments): \(result.errors)")
        }

        func write(_ text: String, to file: String) throws {
            let full = "\(path)/\(file)"
            try FileManager.default.createDirectory(
                atPath: (full as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try text.write(toFile: full, atomically: true, encoding: .utf8)
        }

        func commit() async throws {
            try await git("add", "-A")
            try await git("commit", "-m", "Files")
        }
    }

    @MainActor struct FilesWindow {
        let model: AppModel
        let core: TestCore
        let folder: Folder
        let address: String
        let sidebar: SidebarState
        let window: HiddenWindow
        let copied: Copied

        var browser: FileBrowser { model.files(of: address) }
        var tree: FileKeys.Catcher? { window.firstResponder as? FileKeys.Catcher }

        func press(
            _ key: Int, _ characters: Int, _ modifiers: NSEvent.ModifierFlags = [], isARepeat: Bool = false
        ) throws {
            let text = String(try #require(Unicode.Scalar(characters)).description)
            window.sendEvent(
                try #require(
                    NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                        windowNumber: window.windowNumber, context: nil, characters: text,
                        charactersIgnoringModifiers: text, isARepeat: isARepeat, keyCode: UInt16(key))))
        }

        func down() throws { try press(kVK_DownArrow, NSDownArrowFunctionKey, [.function, .numericPad]) }
        func up() throws { try press(kVK_UpArrow, NSUpArrowFunctionKey, [.function, .numericPad]) }
        func left() throws { try press(kVK_LeftArrow, NSLeftArrowFunctionKey, [.function, .numericPad]) }
        func right() throws { try press(kVK_RightArrow, NSRightArrowFunctionKey, [.function, .numericPad]) }
        func end() throws { try press(kVK_End, NSEndFunctionKey, .function) }
        func home() throws { try press(kVK_Home, NSHomeFunctionKey, .function) }
        func enter() throws { try press(kVK_Return, 13) }
        func escape() throws { try press(kVK_Escape, 27) }
        func type(_ text: String) throws {
            for character in text.unicodeScalars { try press(kVK_ANSI_A, Int(character.value)) }
        }

        func draw() {
            window.layoutIfNeeded()
            window.displayIfNeeded()
        }

        func find<V: NSView>(_ type: V.Type, in view: NSView? = nil) -> V? {
            guard let view = view ?? window.contentView else { return nil }
            return view as? V ?? view.subviews.lazy.compactMap { find(type, in: $0) }.first
        }

        var code: CodeContainer? { find(CodeContainer.self) }
        /// The text of the file on screen.
        var text: String? { code?.text.string }

        var paths: [String] { browser.rows.map(\.path) }
        func row(_ path: String) -> FileRow? { browser.rows.first { $0.path == path } }

        func expect(_ what: Testing.Comment, _ condition: () -> Bool) async throws {
            try await eventually(what) {
                draw()
                return condition()
            }
        }

        /// Opens the page and waits until its tree is there, with the keys and what git says.
        func open(_ rows: Int) async throws {
            #expect(model.toggleFiles())
            try await expect("\(rows) rows with the keys, not \(paths)") {
                tree != nil && browser.rows.count == rows
            }
        }

        /// What is on the screen of the session.
        var screen: String {
            String(
                decoding: (model.host.container.shownView as? TerminalView)?.getBufferAsData() ?? Data(),
                as: UTF8.self)
        }
    }

    /// A session that says what it is sent, in a folder that holds these files, and the window.
    func withFiles(
        _ files: [String: String], isRepository: Bool = true, shell: LoginShell = LoginShell(),
        marks: ReadingMarks = ReadingMarks(), guides: ReviewGuides = ReviewGuides(),
        notes: ReviewNotes = ReviewNotes(),
        program: String = "echo ready; while read line; do echo \"got $line\"; done",
        prepare: (Folder) async throws -> Void = { _ in }, _ body: (FilesWindow) async throws -> Void
    ) async throws {
        let temporary = FolderEvents.realPath(NSTemporaryDirectory()) + "/pavonis-page-\(UUID().uuidString)"
        let folder = Folder(path: temporary)
        try FileManager.default.createDirectory(atPath: temporary, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: temporary) }
        try await write(files, in: folder)
        if isRepository {
            try await folder.git("init", "-q", "-b", "main")
            try await folder.commit()
        }
        try await prepare(folder)
        try await TestCore.with { core in
            let address = try await core.run("cd '\(temporary)' && \(program)")
            try await withModel(of: core, shell: shell, marks: marks, guides: guides, notes: notes) { model in
                try await show(address, in: model)
                try await eventually("the folder of the session") { model.items[address]?.path == temporary }
                let (sidebar, copied) = (SidebarState(model: model), Copied())
                let view = MainView(model: model, dialogs: Dialogs(), sidebar: sidebar, openPage: { _ in }) {
                    copied.texts.append($0)
                }
                let window = HiddenWindow(showing: NSHostingView(rootView: view), isDeferred: false)
                window.setContentSize(CGSize(width: 1160, height: 740))
                try await body(
                    FilesWindow(
                        model: model, core: core, folder: folder, address: address, sidebar: sidebar, window: window,
                        copied: copied))
            }
        }
    }

    /// Away from the main actor, which the other tests share: ten thousand files take seconds.
    @concurrent private nonisolated func write(_ files: [String: String], in folder: Folder) async throws {
        for (file, text) in files { try folder.write(text, to: file) }
    }

    private static let project = [
        "README.md": "# Atelier\n", "package.json": "{}\n", ".gitignore": "build/\n",
        "src/payments/refund.ts": "export const fee = 1;\n", "src/payments/types.ts": "export type Payment = {};\n",
        "src/routes/index.ts": "export {};\n", "tests/refund.spec.ts": "import { fee } from \"../src\";\n",
    ]

    @Test func thePageOpensOnTheFolderAndTheKeysWalkTheTree() async throws {
        try await withFiles(Self.project) { files in
            try await files.open(5)
            #expect(files.paths == ["src", "tests", ".gitignore", "package.json", "README.md"])
            #expect(files.browser.root == files.folder.path && files.browser.content == .none)

            try files.down()
            try files.right()
            try await files.expect("src opens") { files.paths.contains("src/payments") }
            try files.right()
            #expect(files.browser.selection == "src/payments")
            try files.enter()
            try await files.expect("payments opens") { files.paths.contains("src/payments/refund.ts") }
            try files.down()
            try await files.expect("the file") { files.text == "export const fee = 1;\n" }
            #expect(files.code?.document?.language == "TypeScript")
            try files.down()
            try await files.expect("the next one") { files.text == "export type Payment = {};\n" }
            // To the folder that holds it, which closes.
            try files.left()
            #expect(files.browser.selection == "src/payments")
            try files.left()
            #expect(!files.paths.contains("src/payments/refund.ts"))
            try files.end()
            try await files.expect("the last one") { files.text == "# Atelier\n" }
            try files.home()
            #expect(files.browser.selection == "src")
            #expect(files.text == "# Atelier\n", "a folder is only selected")
        }
    }

    @Test func aFileThatChangesIsUpdatedAndMarkedUntilItIsCommitted() async throws {
        try await withFiles(Self.project) { files in
            try await files.open(5)
            files.browser.toggle("src")
            try await files.expect("src") { files.paths.contains("src/payments") }
            files.browser.toggle("src/payments")
            try await files.expect("payments") { files.paths.contains("src/payments/refund.ts") }
            files.browser.select("src/payments/refund.ts")
            try await files.expect("the file") { files.text != nil }

            try files.folder.write("export const fee = 2;\n", to: "src/payments/refund.ts")
            try await files.expect("the new text and its mark") {
                files.text == "export const fee = 2;\n" && files.row("src/payments/refund.ts")?.mark == .modified
            }
            try await files.folder.commit()
            try await files.expect("no mark") { files.row("src/payments/refund.ts")?.mark == nil }

            try files.folder.write("new\n", to: "src/payments/capture.ts")
            try await files.expect("a new file") { files.row("src/payments/capture.ts")?.mark == .untracked }

            try FileManager.default.removeItem(atPath: files.folder.path + "/src/payments")
            try await files.expect("removed") {
                files.browser.content == .problem("src/payments/refund.ts", .gone)
                    && files.row("src/payments/refund.ts")?.mark == .deleted && files.text == nil
            }
            try files.folder.write("export const fee = 3;\n", to: "src/payments/refund.ts")
            try await files.expect("back") { files.text == "export const fee = 3;\n" }

            // What git ignores is read where it is seen, and dimmed.
            try files.folder.write("x\n", to: "build/out.js")
            try await files.expect("build") { files.row("build")?.isIgnored == true }
        }
    }

    @Test func theFoldersWithChangesOpenAndTheReaderKeepsTheirLine() async throws {
        let lines = (1...500).map { "const line\($0) = \($0);" }
        let text = lines.joined(separator: "\n") + "\n"
        try await withFiles(
            ["src/long.ts": text, "README.md": "# Atelier\n"],
            prepare: { try $0.write(text + "// more\n", to: "src/long.ts") }
        ) { files in
            #expect(files.model.toggleFiles())
            try await files.expect("src opens by itself") { files.row("src/long.ts")?.mark == .modified }
            files.browser.select("src/long.ts")
            try await files.expect("the file") { files.text == text + "// more\n" }
            let code = try #require(files.code)
            let clip = try #require(code.text.enclosingScrollView?.contentView)

            // All lines have the same height, so the numbers are beside their lines.
            let layout = try #require(code.text.layoutManager)
            let start = (text as NSString).range(of: "const line201 ").location
            layout.ensureLayout(forCharacterRange: NSRange(location: 0, length: start + 1))
            let fragment = layout.lineFragmentRect(
                forGlyphAt: layout.glyphIndexForCharacter(at: start), effectiveRange: nil)
            #expect(abs(fragment.minY - 200 * Theme.Files.line) < 1 && abs(fragment.height - Theme.Files.line) < 0.1)

            clip.scroll(to: CGPoint(x: 0, y: 200 * Theme.Files.line + Theme.Files.codeTop + 3))
            files.draw()
            #expect(code.topLine.line == 200)
            let selected = (text as NSString).range(of: "line205")
            code.text.setSelectedRange(selected)
            let above = (1...10).map { "// above \($0)\n" }.joined()
            let edited = above + text + "// more\n// and more\n"
            try files.folder.write(edited, to: "src/long.ts")
            try await files.expect("the new text") { files.text == edited }
            #expect(code.topLine.line == 210)
            #expect(abs(code.topLine.past - 3) < 1)
            #expect((edited as NSString).substring(with: code.text.selectedRange()) == "line205")

            // And the place stays from one visit to the next.
            #expect(files.model.toggleFiles())
            try await files.expect("the terminal") { files.code == nil }
            #expect(files.model.toggleFiles())
            try await files.expect("the same place, not \(String(describing: files.code?.topLine))") {
                files.code?.topLine.line == 210
            }

            files.code?.text.copy(nil)
            #expect(files.copied.texts == ["line205"])
        }
    }

    @Test func noKeyReachesTheSessionAndEscGoesBackToIt() async throws {
        try await withFiles(Self.project) { files in
            let model = files.model
            try await eventually("ready") { files.screen.contains("ready") }
            try await startTyping(in: model)
            try await files.open(5)
            #expect(model.host.access == .watching && !model.host.takesKeys)
            try files.type("lost")
            try files.enter()
            // A click in the text takes the keys, and Esc leaves from there too.
            files.browser.select("README.md")
            try await files.expect("the file") { files.code != nil }
            files.window.makeFirstResponder(files.code?.text)
            try files.type("gone")
            try files.escape()
            try await files.expect("back") { model.page == .agents && files.code == nil }

            #expect(model.typeInShown())
            try await eventually("typing again") { model.host.takesKeys }
            try files.type("ok")
            try files.enter()
            try await eventually("the answer, in \(files.screen)") { files.screen.contains("got ok") }
            #expect(!files.screen.contains("lost") && !files.screen.contains("gone"))

            // Esc from the tree, and the folders that were open are still open.
            try await files.open(5)
            files.browser.toggle("src")
            try await files.expect("src") { files.paths.contains("src/payments") }
            try files.escape()
            try await files.expect("back") { model.page == .agents }
            try await files.open(7)
        }
    }

    @Test func anotherSessionGoesBackToTheTerminalAndSoDoesAClickOnItsRow() async throws {
        try await withFiles(Self.project) { files in
            let model = files.model
            let other = try await files.core.run("sleep 60")
            try await eventually("the other one") { model.items[other] != nil }
            try await files.open(5)
            #expect(model.listed == nil, "no row is lit")
            // What a list writes when it has no row.
            model.listed = nil
            #expect(model.page == .files && model.selection == files.address)
            // A click on the row of the shown session.
            model.listed = .session(files.address)
            #expect(model.page == .agents && model.listed == .session(files.address))
            try await files.expect("no page") { files.tree == nil }

            try await files.open(5)
            model.selection = other
            #expect(model.page == .agents)
            try await files.expect("no page") { files.tree == nil }
            model.listed = nil
            #expect(model.selection == nil && !model.toggleFiles(), "there is nothing to show the files of")
        }
    }

    @Test func aSearchFindsAFileAndReturnShowsItInTheTree() async throws {
        try await withFiles(Self.project, prepare: { try $0.write("x\n", to: "build/refund.js") }) { files in
            try await files.open(6)
            let event = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                    windowNumber: files.window.windowNumber, context: nil, characters: "f",
                    charactersIgnoringModifiers: "f", isARepeat: false, keyCode: UInt16(kVK_ANSI_F)))
            #expect(files.window.performKeyEquivalent(with: event))
            var field: NSTextView? { files.window.firstResponder as? NSTextView }
            try await files.expect("the field has the keys") { field?.isEditable == true }
            field?.insertText("refund", replacementRange: NSRange(location: NSNotFound, length: 0))
            try await files.expect("results") {
                files.browser.search?.results == ["src/payments/refund.ts", "tests/refund.spec.ts"]
            }
            // ↓ shows the next one, ↑ the first.
            try files.down()
            try await files.expect("the second") { files.text?.hasPrefix("import") == true }
            try files.up()
            try await files.expect("the first") { files.text == "export const fee = 1;\n" }
            try files.enter()
            try await files.expect("in the tree, with the keys") {
                files.browser.search == nil && files.tree != nil
                    && files.browser.selection == "src/payments/refund.ts"
                    && files.paths.contains("src/payments/refund.ts")
            }

            files.browser.openSearch()
            try await files.expect("the field") { field?.isEditable == true }
            field?.insertText("zzz", replacementRange: NSRange(location: NSNotFound, length: 0))
            try await files.expect("nothing") { files.browser.search?.answered == "zzz" }
            #expect(files.browser.search?.results == [])
            try files.escape()
            try await files.expect("closed") { files.browser.search == nil && files.tree != nil }
        }
    }

    /// With scroll bars that are always there, as a Mac with a mouse has them.
    @Test(arguments: [CGSize(width: 600, height: 500), CGSize(width: 340, height: 300)])
    func aFileStartsAtItsTopAndHasOnlyTheBarsItNeeds(size: CGSize) throws {
        let line = "export const amount = Math.max(0, 42); // net\n"
        let path = try temporaryFile(String(repeating: line, count: 2_000))
        defer { try? FileManager.default.removeItem(atPath: path) }
        let view = CodeContainer()
        let scroll = try #require(view.text.enclosingScrollView)
        scroll.scrollerStyle = .legacy
        view.show(TextDocument(path: "a.ts", file: try TextFile.read(path)))
        let window = HiddenWindow(showing: view, isDeferred: false)
        window.setContentSize(size)
        for _ in 0..<3 {
            view.needsLayout = true
            window.layoutIfNeeded()
        }
        let lines = view.text.frame.width
        #expect(scroll.contentView.bounds.origin == .zero)
        #expect(view.numbers().first?.middle == Theme.Files.codeTop + Theme.Files.line / 2)
        #expect((scroll.horizontalScroller?.isHidden == false) == (lines > scroll.contentSize.width + 0.5))
        #expect((scroll.horizontalScroller?.isHidden == false) == (size.width < 400))
        // No number beside the bar at the bottom.
        let last = try #require(view.numbers().last)
        #expect(last.middle - Theme.Files.line / 2 < scroll.contentSize.height)
    }

    /// The longest file that has colors, and one of which only the start is shown.
    @Test func bigFilesOpenAndScrollWithoutAStop() async throws {
        let line = "export const amount = Math.max(0, 42); // net\n"
        let colored = String(repeating: line, count: 499_000 / line.utf8.count)
        let long = String(repeating: line, count: 3_000_000 / line.utf8.count)
        try await withFiles(["colored.ts": colored, "long.ts": long]) { files in
            try await files.open(2)
            for (name, lines) in [("colored.ts", colored), ("long.ts", long)] {
                let start = ContinuousClock.now
                files.browser.select(name)
                try await files.expect("\(name) on screen") { files.code?.document?.path == name }
                let shown = ContinuousClock.now - start
                let document = try #require(files.code?.document)
                #expect(document.file.isWhole == (name == "colored.ts"))
                #expect(document.tokens.isEmpty == (name == "long.ts"))
                #expect(document.copyable == (name == "colored.ts" ? lines : nil))
                let code = try #require(files.code)
                let count = code.text.string.utf8.count / line.utf8.count
                let scroll = try #require(code.text.enclosingScrollView)
                var slowest = Duration.zero
                for place in [count / 4, count / 2, count - 100] {
                    let before = ContinuousClock.now
                    scroll.contentView.scroll(to: CGPoint(x: 0, y: CGFloat(place) * Theme.Files.line))
                    scroll.reflectScrolledClipView(scroll.contentView)
                    files.draw()
                    // Asking for the line lays out what is not yet, which drawing in a hidden window does not.
                    let top = code.topLine.line
                    slowest = max(slowest, ContinuousClock.now - before)
                    // The numbers are those of the lines beside them.
                    #expect(abs(top - place) <= 1, "line \(top), not \(place)")
                }
                #expect(shown < .seconds(5) && slowest < .seconds(2))
                print("files: \(name) on screen in \(shown), slowest scroll and draw \(slowest)")

                try measureTheMainThread(document, line: line)
            }
        }
    }

    /// What the text view does on the main thread: to open a file, to jump to its end, and to show a change there.
    private func measureTheMainThread(_ document: TextDocument, line: String) throws {
        let view = CodeContainer()
        let window = HiddenWindow(showing: view, isDeferred: false)
        window.setContentSize(CGSize(width: 700, height: 600))
        func time(_ work: () -> Void) -> Duration {
            let start = ContinuousClock.now
            work()
            window.layoutIfNeeded()
            window.displayIfNeeded()
            return ContinuousClock.now - start
        }
        let open = time { view.show(document) }
        let count = document.file.text.utf8.count / line.utf8.count
        let scroll = try #require(view.text.enclosingScrollView)
        let jump = time {
            view.text.scrollRangeToVisible(NSRange(location: view.text.string.utf16.count, length: 0))
        }
        #expect(scroll.contentView.bounds.maxY > CGFloat(count) * Theme.Files.line - 1)
        var changed = document.file.text
        changed.insert(contentsOf: "// more\n", at: changed.index(changed.startIndex, offsetBy: changed.count / 2))
        let other = TextDocument(
            path: document.path,
            file: try TextFile.read(temporaryFile(changed), limit: changed.utf8.count))
        let top = view.topLine.line
        let update = time { view.show(other) }
        #expect(view.topLine.line == top + 1)
        #expect(open < .seconds(3) && jump < .seconds(3) && update < .seconds(3))
        print("files: \(document.path) main thread: open \(open), jump to the end \(jump), change \(update)")
    }

    private func temporaryFile(_ text: String) throws -> String {
        let path = NSTemporaryDirectory() + "pavonis-big-\(UUID().uuidString)"
        try text.write(toFile: path, atomically: true, encoding: .utf8)
        return path
    }

    @Test func theTreeKeepsItsPlaceAndGetsTheKeysBack() async throws {
        let many = Dictionary(uniqueKeysWithValues: (100...199).map { ("sub/file\($0).txt", "\($0)\n") })
        let long = "let long = \"\(String(repeating: "x", count: 300))\";\n"
        try await withFiles(many.merging(["long.ts": long]) { one, _ in one }, isRepository: false) { files in
            try await files.open(2)
            try files.down()
            try files.right()
            try await files.expect("sub") { files.browser.rows.count == 102 }
            try files.end()
            try await files.expect("the long line") { files.text == long }
            // No wrapping: it scrolls sideways.
            let code = try #require(files.code)
            let clip = try #require(code.text.enclosingScrollView?.contentView)
            try await files.expect("wider than the view") { code.text.frame.width > clip.bounds.width + 100 }

            var tree: NSScrollView? {
                files.window.contentView.flatMap { content in
                    func all(_ view: NSView) -> [NSScrollView] {
                        view.subviews.flatMap { ($0 as? NSScrollView).map { [$0] } ?? all($0) }
                    }
                    return all(content).first {
                        abs($0.convert($0.bounds, to: nil).maxX - content.bounds.maxX) < 2
                    }
                }
            }
            var place: CGFloat { tree?.contentView.bounds.minY ?? -1 }
            try await files.expect("scrolled to the last row") { place > 1000 }
            let kept = place
            #expect(files.model.toggleFiles())
            try await files.expect("the terminal") { files.tree == nil && files.code == nil }
            #expect(files.model.toggleFiles())
            try await files.expect("the same place, not \(place) for \(kept)") {
                files.tree != nil && abs(place - kept) < Theme.Files.row + Theme.Files.rowGap
            }

            // The space selector has the keys, then gives them back.
            files.sidebar.selector.toggle()
            try await files.expect("the field of the selector") { files.window.firstResponder is NSTextView }
            files.sidebar.selector.close()
            try await files.expect("the tree again") { files.tree != nil }
            // A click on a row takes them from the text.
            try await files.expect("the text") { files.code != nil }
            files.window.makeFirstResponder(files.code?.text)
            files.browser.click(try #require(files.row("sub/file150.txt")))
            try await files.expect("the tree has the keys") { files.tree != nil && files.text == "150\n" }

            try FileManager.default.removeItem(atPath: files.folder.path)
            try await files.expect("gone") { files.browser.rootProblem == .gone && files.browser.rows == [] }
            // Moved in already filled, so that only one change tells of it.
            let spare = files.folder.path + "-spare"
            try FileManager.default.createDirectory(atPath: spare, withIntermediateDirectories: false)
            try "back\n".write(toFile: spare + "/back.txt", atomically: false, encoding: .utf8)
            try FileManager.default.moveItem(atPath: spare, toPath: files.folder.path)
            try await files.expect("back") {
                files.browser.rows.map(\.path) == ["back.txt"] && files.browser.rootProblem == nil
            }
        }
    }

    @Test func aFolderOfTenThousandFilesOpensAtOnce() async throws {
        let many = Dictionary(uniqueKeysWithValues: (1...10_000).map { ("file\($0).txt", "\($0)\n") })
        try await withFiles(many) { files in
            let start = ContinuousClock.now
            #expect(files.model.toggleFiles())
            try await files.expect("the rows") { files.browser.rows.count == 10_000 && files.tree != nil }
            let shown = ContinuousClock.now - start
            // Alone, under 0.2 s. The other tests share the main actor.
            #expect(shown < .seconds(10))
            let before = ContinuousClock.now
            try files.end()
            try await files.expect("the last file") { files.text == "10000\n" }
            print("files: 10 000 rows on screen in \(shown), End to the last one in \(ContinuousClock.now - before)")
        }
    }
}
