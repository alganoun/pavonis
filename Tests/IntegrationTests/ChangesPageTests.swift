import AppKit
import Carbon.HIToolbox
import Files
import Git
import HerdrCore
import SwiftUI
import Testing

@testable import Pavonis

extension AppModelTests.FilesWindow {
    var review: BranchReview { model.review(of: address) }
    var diff: DiffContainer? { find(DiffContainer.self) }
    var diffText: String? { diff?.text.string }
    var chosen: BranchReview.Shown? { review.shown }

    /// Waits until this file is chosen and its diff is on screen.
    func expectShown(_ path: String) async throws {
        try await expect("\(path), not \(String(describing: chosen))") {
            chosen == .file(path) && review.diff?.shown == .file(path) && diff?.diff == review.diff
        }
    }

    /// The paths of the list of the files.
    var changed: [String] { review.changes?.files.map(\.path) ?? [] }

    /// Waits until the folder is known to be in a repository, without which there is no page.
    func expectRepository() async throws {
        try await expect("the branch of the folder") { model.branch != nil }
    }

    /// Opens the page and waits until it has its list, with the keys, and a diff on screen.
    func openChanges() async throws {
        try await expectRepository()
        #expect(model.toggleChanges())
        try await expect("the list with the keys and a diff, not \(changed)") { tree != nil && diff != nil }
    }

    /// The row of the diff that is at the top of what is in sight.
    var topLine: String? {
        guard let diff, let text = diff.diff?.text else { return nil }
        let row = diff.topRow.row
        return (text.string as NSString).substring(
            with: NSRange(location: text.starts[row], length: text.starts[row + 1] - text.starts[row] - 1))
    }

    /// What is in the title bar, without the spaces and what macOS puts there.
    var titleItems: [NSToolbarItem] {
        (window.toolbar?.items ?? []).filter { ($0.view?.frame.width ?? 0) > 0 }
    }

    /// Waits until the title bar has `count` things. Its buttons cannot be clicked while the window is not shown.
    func expectTitleBar(of count: Int, _ what: Testing.Comment) async throws {
        try await expect(what) { titleItems.count == count }
    }

    /// Every item of the title bar is in sight: macOS puts what does not fit in a menu.
    func expectWholeTitleBar(_ what: Testing.Comment) async throws {
        // It moves what does not fit one moment later.
        for _ in 0..<3 {
            draw()
            try await Task.sleep(for: .milliseconds(100))
        }
        draw()
        let isWhole = titleItems.allSatisfy { $0.isVisible }
        #expect(isWhole, what)
        #expect(window.toolbar?.visibleItems?.count == window.toolbar?.items.count, what)
    }
}

/// The page of the changes of a session, in a window that is not shown, on a real core and a repository of its own.
extension AppModelTests {
    private static let shop = [
        "README.md": "# Atelier\n", ".gitignore": "build/\n",
        "src/refund.ts": "export const fee = 1;\n", "src/types.ts": "export type Payment = {\n  id: string;\n};\n",
    ]

    /// A branch with one commit, and one change that is not committed.
    private static func branch(_ folder: Folder) async throws {
        try await folder.git("checkout", "-q", "-b", "feat/refund")
        try folder.write("export const fee = 2;\n", to: "src/refund.ts")
        try await folder.git("commit", "-q", "-am", "Raise the fee")
        try folder.write("# Atelier\n\nOpen.\n", to: "README.md")
    }

    @Test func thePageOpensOnTheFirstFileWithTheKeysOnTheList() async throws {
        try await withFiles(Self.shop, prepare: Self.branch) { files in
            try await files.expectRepository()
            // The two buttons of the sidebar, the title, « Modifications » and the full screen.
            try await files.expectTitleBar(of: 6, "« Modifications » in the header, not \(files.titleItems.count)")
            // What the button and ⇧⌘D do.
            #expect(files.model.toggleChanges())
            try await files.expect("the page, with its keys") { files.model.page == .changes && files.tree != nil }
            // SwiftUI makes the page again as the sidebar goes: for a moment, no list has the keys.
            try await files.expect("the first file, not \(String(describing: files.diffText)), with the keys") {
                files.tree != nil && files.diffText == "@@ -1 +1,3 @@\n# Atelier\n\nOpen.\n"
            }
            #expect(files.changed == ["README.md", "src/refund.ts"] && files.chosen == .file("README.md"))
            #expect(files.review.changes?.base.name == "main")
            #expect(files.review.changes?.commits.map(\.subject) == ["Raise the fee"])
            #expect(files.diff?.text.accessibilityLabel() == "Diff de README.md")
            // The page has the whole window.
            #expect(files.sidebar.columns == .detailOnly && files.model.listed == nil)

            try files.down()
            try await files.expect("the second one, committed") {
                files.diffText == "@@ -1 +1 @@\nexport const fee = 1;\nexport const fee = 2;\n"
            }
            #expect(files.diff?.diff?.text.rows.map(\.kind) == [.hunk, .removed, .added])
            try files.home()
            #expect(files.chosen == .file("README.md"))
            try files.end()
            #expect(files.chosen == .file("src/refund.ts"))
            try files.up()
            #expect(files.chosen == .file("README.md"))

            // What a selection of everything copies.
            try await files.expect("back on it") { files.diff?.text.accessibilityLabel() == "Diff de README.md" }
            let text = try #require(files.diff?.text)
            files.window.makeFirstResponder(text)
            text.selectAll(nil)
            text.copy(nil)
            #expect(files.copied.texts == ["# Atelier\n\nOpen.\n"])

            // What the arrow of the title bar does, and ⇧⌘D again.
            #expect(files.model.toggleChanges())
            try await files.expect("back, with the sidebar") {
                files.model.page == .agents && files.diff == nil && files.sidebar.columns == .all
            }
        }
    }

    @Test func aChangeOnDiskIsShownAndTheReaderKeepsTheirLine() async throws {
        let long = (1...400).map { "const line\($0) = \($0);\n" }.joined()
        try await withFiles(Self.shop, prepare: { try $0.write(long, to: "long.ts") }) { files in
            try await files.openChanges()
            try await files.expect("the long file") { files.diffText?.contains("const line400 ") == true }
            #expect(files.review.changes?.base.name == "HEAD")
            let diff = try #require(files.diff)
            let clip = try #require(diff.text.enclosingScrollView?.contentView)
            clip.scroll(to: CGPoint(x: 0, y: diff.tops[200] + 3))
            files.draw()
            #expect(files.topLine == "const line200 = 200;")
            // The numbers are left of the scroll view, and the wheel moves it from there too.
            let numbers = try #require(diff.hitTest(diff.convert(CGPoint(x: 30, y: 100), to: diff.superview)))
            let scroll = try #require(diff.text.enclosingScrollView)
            let isBeside = numbers !== diff.text && !numbers.isDescendant(of: scroll)
            #expect(isBeside)
            let wheel = try #require(
                CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: -3, wheel2: 0, wheel3: 0)
                    .flatMap(NSEvent.init(cgEvent:)))
            let height = clip.bounds.minY
            numbers.scrollWheel(with: wheel)
            try await files.expect("scrolled from \(height)") { clip.bounds.minY > height }
            clip.scroll(to: CGPoint(x: 0, y: diff.tops[200] + 3))
            files.draw()
            diff.text.setSelectedRange((diff.text.string as NSString).range(of: "line205"))

            try files.folder.write("// one\n// two\n" + long + "// last\n", to: "long.ts")
            try await files.expect("the new lines") { files.diffText?.hasSuffix("// last\n") == true }
            #expect(files.topLine == "const line200 = 200;")
            #expect(diff.topRow.row == 202 && abs(diff.topRow.past - 3) < 1)
            #expect((diff.text.string as NSString).substring(with: diff.text.selectedRange()) == "line205")

            // And the place stays from one visit to the next.
            #expect(files.model.toggleChanges())
            try await files.expect("the terminal") { files.diff == nil }
            #expect(files.model.toggleChanges())
            try await files.expect("the same place, not \(String(describing: files.topLine))") {
                files.topLine == "const line200 = 200;"
            }

            // Back as it was: the file is no longer in the changes, and nothing is left to show.
            try FileManager.default.removeItem(atPath: files.folder.path + "/long.ts")
            try await files.expect("nothing") { files.diff == nil && files.chosen == nil && files.changed == [] }
            // Then another one comes, and it is shown.
            try files.folder.write("x\n", to: "other.txt")
            try await files.expect("the first one") { files.diffText == "@@ -0,0 +1 @@\nx\n" }
        }
    }

    @Test func newRenamedAndBinaryFilesThenACommitAndAllOfThem() async throws {
        try await withFiles(
            Self.shop,
            prepare: { folder in
                try await Self.branch(folder)
                try await folder.git("mv", "src/types.ts", "src/payment.ts")
                try folder.write("new\n", to: "new.txt")
                try folder.write("a\u{0}b", to: "logo.bin")
            }
        ) { files in
            try await files.openChanges()
            #expect(files.changed == ["README.md", "logo.bin", "new.txt", "src/payment.ts", "src/refund.ts"])
            try files.down()
            try await files.expect("binary") { files.diffText == "Fichier binaire\n" }
            try files.down()
            try await files.expect("new") { files.diffText == "@@ -0,0 +1 @@\nnew\n" }
            try files.down()
            try await files.expect("renamed") { files.diffText == "Renommé, contenu identique\n" }
            #expect(files.review.changes?.files[3].oldPath == "src/types.ts")

            // A file that is shown and goes away leaves its place to the next one.
            try files.up()
            try await files.expect("new again") { files.chosen == .file("new.txt") }
            try FileManager.default.removeItem(atPath: files.folder.path + "/new.txt")
            try await files.expect("the one at its place, not \(String(describing: files.chosen))") {
                files.chosen == .file("src/payment.ts") && files.diffText == "Renommé, contenu identique\n"
            }

            // All of them, each with its name, then the one from before.
            files.review.toggleAll()
            try await files.expect("all") {
                files.diff?.text.accessibilityLabel() == "Diff de tous les fichiers"
                    && files.diff?.diff?.text.rows.filter {
                        if case .file = $0.kind { true } else { false }
                    }.count == 4
            }
            files.review.toggleAll()
            try await files.expect("the one from before") { files.diffText == "Renommé, contenu identique\n" }

            // → goes to the commits, ↓ shows the first one.
            try files.right()
            #expect(files.review.tab == .commits)
            try files.down()
            let hash = try #require(files.review.changes?.commits.first?.id)
            try await files.expect("the commit") {
                files.chosen == .commit(hash)
                    && files.diffText == "src/refund.ts\n@@ -1 +1 @@\nexport const fee = 1;\nexport const fee = 2;\n"
            }
            #expect(files.diff?.text.accessibilityLabel() == "Diff du commit \(hash.prefix(7))")
            try files.left()
            #expect(files.review.tab == .files && files.chosen == .commit(hash))
        }
    }

    @Test func noKeyReachesTheSessionAndEscGivesBackTheTerminalAndTheSidebar() async throws {
        try await withFiles(Self.shop, prepare: Self.branch) { files in
            let model = files.model
            try await eventually("ready") { files.screen.contains("ready") }
            try await files.expectRepository()
            // The page is wider than the terminal was: the core is not told, as the session is only watched.
            let before = try #require(try await files.core.terminal(files.address))
            try await files.openChanges()
            try await Task.sleep(for: .milliseconds(300))
            let under = try #require(try await files.core.terminal(files.address))
            #expect(under.cols == before.cols && under.rows == before.rows)
            #expect(files.model.toggleChanges())
            try await files.expect("the terminal again") { files.diff == nil && files.sidebar.columns == .all }

            try await startTyping(in: model)
            try await files.openChanges()
            #expect(model.host.access == .watching && !model.host.takesKeys)
            try files.type("lost")
            // The keys of the review are those of the page too.
            try files.type("jkv")
            try files.enter()
            // A click in the diff takes the keys, and Esc leaves from there too.
            files.window.makeFirstResponder(files.diff?.text)
            try files.type("gone")
            try files.type("jkv")
            try files.escape()
            try await files.expect("back") {
                model.page == .agents && files.diff == nil && files.sidebar.columns == .all
            }

            try await eventually("watched again") { model.host.phase == .live }
            #expect(model.typeInShown())
            try await eventually("typing again") { model.host.takesKeys }
            try files.type("ok")
            try files.enter()
            try await eventually("the answer, in \(files.screen)") { files.screen.contains("got ok") }
            #expect(!files.screen.contains("lost") && !files.screen.contains("gone"))
            #expect(!files.screen.contains("jkv"))

            // Esc from the list, then another session closes the page.
            try await files.openChanges()
            try files.escape()
            try await files.expect("back") { model.page == .agents }
            let other = try await files.core.run("sleep 60")
            try await eventually("the other one") { model.items[other] != nil }
            try await files.openChanges()
            model.selection = other
            #expect(model.page == .agents)
            try await files.expect("no page") { files.diff == nil && files.sidebar.columns == .all }
        }
    }

    /// The sidebar that the user shows or hides while the page is there stays as they left it.
    @Test func thePageGivesBackOnlyTheSidebarThatItHid() async throws {
        let sidebar = SidebarState(model: AppModel(metal: false))
        sidebar.follow(.changes)
        #expect(sidebar.columns == .detailOnly)
        sidebar.follow(.agents)
        #expect(sidebar.columns == .all)
        sidebar.follow(.changes)
        sidebar.columns = .all
        sidebar.columns = .detailOnly
        sidebar.follow(.agents)
        #expect(sidebar.columns == .detailOnly)
        // Hidden before the page: hidden after it.
        sidebar.follow(.changes)
        sidebar.follow(.agents)
        #expect(sidebar.columns == .detailOnly)
    }

    @Test func whatGitIgnoresCausesNoReadAndNorDoesAReading() async throws {
        try await withFiles(
            Self.shop,
            prepare: { folder in
                try await Self.branch(folder)
                // There before the first read, which learns that git ignores it.
                try folder.write("old\n", to: "build/old.js")
            }
        ) { files in
            try await files.openChanges()
            // The reading itself changes nothing that would start another one.
            try await Task.sleep(for: .seconds(1))
            let reads = files.review.reads
            try await Task.sleep(for: .seconds(1))
            #expect(files.review.reads == reads && reads <= 2, "without a change")
            try files.folder.write("x\n", to: "build/deep/out.js")
            try await Task.sleep(for: .seconds(1))
            #expect(files.review.reads == reads, "an ignored file")
            try files.folder.write("y\n", to: "seen.txt")
            try await files.expect("a file that counts") { files.changed.contains("seen.txt") }
            #expect(files.review.reads > reads)
        }
    }

    @Test func aFolderWithoutGitHasNoPage() async throws {
        try await withFiles(["a.txt": "a\n"], isRepository: false) { files in
            // Without « Modifications ».
            try await files.expectTitleBar(of: 5, "no button, not \(files.titleItems.count)")
            #expect(!files.model.toggleChanges() && files.model.page == .agents)
            try await Self.expectProblem(.notARepository, in: files.folder.path, files.folder.environment)
        }
    }

    @Test func aRepositoryWithoutTheGitCommandSaysSo() async throws {
        try await withFiles(["a.txt": "a\n"]) { files in
            try await Self.expectProblem(.noGit, in: files.folder.path, ["PATH": files.folder.path])
        }
    }

    private static func expectProblem(
        _ problem: BranchReview.Problem, in folder: String, _ environment: [String: String]
    ) async throws {
        let review = BranchReview()
        let following = Task { await review.follow(folder: folder) { environment } }
        try await eventually("\(problem), not \(String(describing: review.problem))") { review.problem == problem }
        following.cancel()
        await following.value
    }

    /// Three changed files: one that is not committed, a new one and a committed one.
    private static func review(_ folder: Folder) async throws {
        try await branch(folder)
        try folder.write("new\n", to: "new.txt")
    }

    private static func progress(_ read: Int, _ again: Int = 0) -> BranchReview.Progress {
        BranchReview.Progress(read: read, again: again, total: 3)
    }

    @Test func jAndKGoThroughTheFilesAndVMarksThenGoesOnToWhatIsLeft() async throws {
        try await withFiles(Self.shop, prepare: Self.review) { files in
            try await files.openChanges()
            try await files.expectShown("README.md")
            #expect(files.review.progress == Self.progress(0))
            // Nothing before the first one, and nothing after the last one.
            try files.type("k")
            #expect(files.chosen == .file("README.md"))
            try files.type("j")
            try await files.expectShown("new.txt")
            try files.type("JJ")
            try await files.expectShown("src/refund.ts")
            try files.type("K")
            try await files.expectShown("new.txt")

            // Not with ⌘, and not while V is held down.
            try files.press(kVK_ANSI_V, Int(("v" as UnicodeScalar).value), .command)
            try files.press(kVK_ANSI_V, Int(("v" as UnicodeScalar).value), isARepeat: true)
            #expect(files.review.progress == Self.progress(0) && files.chosen == .file("new.txt"))
            try files.type("v")
            #expect(files.review.progress == Self.progress(1))
            // Not yet on screen: it must not be marked unseen.
            try files.type("v")
            #expect(files.review.progress == Self.progress(1) && files.chosen == .file("src/refund.ts"))
            try await files.expectShown("src/refund.ts")
            try files.type("v")
            // Round to the one that was left behind.
            try await files.expectShown("README.md")
            try files.type("v")
            #expect(files.review.progress == Self.progress(3) && files.chosen == .file("README.md"))
            try files.type("v")
            #expect(files.chosen == .file("README.md"))

            // A file that is read is only gone past.
            try files.type("j")
            try await files.expectShown("new.txt")
            files.review.unmark("src/refund.ts")
            try files.type("v")
            try await files.expectShown("src/refund.ts")

            // All the files are not one that can be marked, and J goes back to the last one that was shown.
            files.review.toggleAll()
            try await files.expect("all") { files.review.diff?.shown == .all }
            try files.type("v")
            #expect(files.review.progress == Self.progress(2) && files.chosen == .all)
            try files.type("j")
            try await files.expectShown("src/refund.ts")

            // From the commits, the keys go back to the files.
            try files.right()
            try files.down()
            try await files.expect("a commit") {
                if case .commit = files.review.diff?.shown { true } else { false }
            }
            try files.type("v")
            #expect(files.review.progress == Self.progress(2))
            try files.type("k")
            #expect(files.review.tab == .files)
            try await files.expectShown("src/refund.ts")

            // The files page has none of these keys.
            #expect(files.model.toggleChanges())
            #expect(files.model.toggleFiles())
            try await files.expect("the tree") { files.tree != nil && files.row("README.md") != nil }
            try files.type("kv")
            #expect(files.browser.selection == nil && files.chosen == .file("src/refund.ts"))
            #expect(files.review.progress == Self.progress(2))
        }
    }

    @Test func theKeysOfTheReviewWorkFromTheTextOfTheDiff() async throws {
        try await withFiles(Self.shop, prepare: Self.review) { files in
            try await files.openChanges()
            try await files.expectShown("README.md")
            let text = try #require(files.diff?.text)
            files.window.makeFirstResponder(text)
            try files.type("j")
            try await files.expectShown("new.txt")
            try files.type("k")
            try await files.expectShown("README.md")
            try files.type("v")
            try await files.expectShown("new.txt")
            #expect(files.review.progress == Self.progress(1) && files.window.firstResponder === files.diff?.text)
        }
    }

    @Test func aReviewIsFoundAgainAfterARestartAndACommitOnlyMarksWhatItChanged() async throws {
        let kept = FileManager.default.temporaryDirectory.appending(path: "pavonis-reviews-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: kept) }
        try await withFiles(Self.shop, marks: ReadingMarks(folder: kept), prepare: Self.review) { files in
            try await files.openChanges()
            try await files.expectShown("README.md")
            try files.type("v")
            try await files.expectShown("new.txt")
            try files.type("v")
            try await files.expectShown("src/refund.ts")
            #expect(files.review.readings == [.read, .read, .toRead])

            try await Self.expectAfterARestart(files, kept, "on the first file left to read") {
                $0.shown == .file("src/refund.ts") && $0.progress == Self.progress(2)
            }

            // A commit of what was read asks nothing, and one that changes a file asks for that one only.
            try await files.folder.commit()
            try await Self.expectAfterARestart(files, kept, "the same after a commit") {
                $0.progress == Self.progress(2)
            }
            try files.folder.write("# Atelier\n\nClosed.\n", to: "README.md")
            try await files.folder.commit()
            try await files.expect("one to read again, not \(files.review.readings)") {
                files.review.readings == [.toReadAgain, .read, .toRead]
            }
            try await Self.expectAfterARestart(files, kept, "on the file that changed") {
                $0.shown == .file("README.md") && $0.progress == Self.progress(1, 1)
            }
        }
    }

    /// What a new run of the app finds of the review.
    private static func expectAfterARestart(
        _ files: FilesWindow, _ kept: URL, _ what: Testing.Comment, _ check: (BranchReview) -> Bool
    ) async throws {
        let review = BranchReview(marks: ReadingMarks(folder: kept))
        let (folder, environment) = (files.folder.path, files.folder.environment)
        let following = Task { await review.follow(folder: folder) { environment } }
        try await eventually(what) { review.diff != nil }
        #expect(check(review), what)
        following.cancel()
        await following.value
    }

    @Test func aFileThatChangesWhileItIsShownIsMarkedAsItWasOnScreen() async throws {
        try await withFiles(Self.shop, prepare: Self.review) { files in
            try await files.openChanges()
            try await files.expectShown("README.md")
            // No wait in between: what is on screen is still the version from before.
            try files.folder.write("# Atelier\n\nClosed.\n", to: "README.md")
            try files.type("v")
            try await files.expect("to read again, not \(files.review.readings)") {
                files.review.readings.first == .toReadAgain
            }
            // It is the one from before that was marked.
            try files.folder.write("# Atelier\n\nOpen.\n", to: "README.md")
            try await files.expect("read, not \(files.review.readings)") { files.review.readings.first == .read }
        }
    }

    @Test func theBarOfTheReviewHoldsInTheSmallestWindow() async throws {
        try await withFiles(Self.shop, prepare: Self.review) { files in
            try await files.openChanges()
            try await files.expectShown("README.md")
            try files.type("v")
            try files.folder.write("# Atelier\n\nClosed.\n", to: "README.md")
            try await files.expect("to read again") { files.review.progress.again == 1 }
            let bar = NSHostingController(rootView: ReviewBar(review: files.review))
            let size = bar.sizeThatFits(in: CGSize(width: 760, height: 500))
            #expect(size.width <= 760 && size.height == Theme.Changes.reviewBar)
        }
    }

    @Test func voirLeDiffIsThereForAChangedFileAndOpensIt() async throws {
        try await withFiles(Self.shop, prepare: Self.branch) { files in
            try await files.expectRepository()
            #expect(files.model.toggleFiles())
            try await files.expect("the tree") { files.tree != nil && files.row("README.md")?.mark == .modified }
            files.browser.select(".gitignore")
            try await files.expect("a file that did not change") { files.text == "build/\n" }
            files.draw()
            let without = files.titleItems.count
            files.browser.select("README.md")
            try await files.expectTitleBar(of: without + 1, "« Voir le diff »")
            // What the button does.
            files.model.showChanges(of: "README.md")
            try await files.expect("its diff") {
                files.model.page == .changes && files.chosen == .file("README.md")
                    && files.diffText == "@@ -1 +1,3 @@\n# Atelier\n\nOpen.\n" && files.tree != nil
            }
            // Again, on another file than the one that was shown: the second of the list.
            #expect(files.model.toggleChanges())
            try await files.expect("back") { files.diff == nil }
            files.model.showChanges(of: "src/refund.ts")
            try await files.expect("asked for") {
                files.chosen == .file("src/refund.ts")
                    && files.diff?.text.accessibilityLabel() == "Diff de refund.ts"
            }
        }
    }

    /// macOS hides an item of the title bar that does not fit.
    @Test func theTitleBarsHoldInTheSmallestWindow() async throws {
        let name = "feat/1842-plafond-de-remboursement-des-frais-de-service-et-des-options"
        try await withFiles(
            Self.shop,
            prepare: { folder in
                try await Self.branch(folder)
                try await folder.git("branch", "-m", name)
            }
        ) { files in
            try await files.expectRepository()
            try await files.model.rename(files.address, to: String(repeating: "Remboursement partiel ", count: 6))
            try await files.expect("the name") { files.model.items[files.address]?.title.hasPrefix("Rembours") == true }
            // Narrower step by step, as a drag does: after one jump, macOS leaves in its menu even the title of the base.
            var from = 1160.0
            for width in [900.0, 760] {
                for step in stride(from: from, through: width, by: -20) {
                    files.window.setContentSize(CGSize(width: step, height: 500))
                    files.draw()
                    try await Task.sleep(for: .milliseconds(20))
                }
                from = width
                try await files.expectWholeTitleBar("the header of a session at \(width)")
                try await files.openChanges()
                try await files.expectWholeTitleBar("the page of the changes at \(width)")
                #expect(files.model.toggleChanges())
                try await files.expect("back") { files.model.page == .agents && files.sidebar.columns == .all }
                try await files.expectWholeTitleBar("the header once the page has given the sidebar back at \(width)")
                files.sidebar.columns = .detailOnly
                try await files.expectWholeTitleBar("the header without the sidebar at \(width)")
                files.sidebar.columns = .all
                #expect(files.model.toggleFiles())
                try await files.expect("the tree") { files.tree != nil && files.row("README.md") != nil }
                files.browser.select("README.md")
                try await files.expect("the file") { files.text != nil }
                try await files.expectWholeTitleBar("the files page at \(width)")
                #expect(files.model.toggleFiles())
            }
        }
    }
}
