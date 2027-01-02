import AppKit
import Carbon.HIToolbox
import GitLab
import HerdrCore
import SwiftUI
import Testing

@testable import Pavonis

/// The search over everything, in a window that is not shown, on a real core.
extension AppModelTests {
    /// Opens the search and waits until its field has the keys.
    private func openSearch(_ sidebar: SidebarState, in window: NSWindow, draw: () -> Void) async throws -> Search {
        sidebar.selector.toggleSearch()
        try await eventually("the field of the search") {
            draw()
            return window.firstResponder is NSTextView
        }
        return try #require(sidebar.selector.search)
    }

    @Test func aFileIsFoundFromTheTerminalAndShownInItsFolder() async throws {
        let project = ["README.md": "# Atelier\n", "src/payments/refund.ts": "export const fee = 1;\n"]
        try await withFiles(project) { files in
            try await startTyping(in: files.model)
            var search = try await openSearch(files.sidebar, in: files.window, draw: files.draw)
            try files.type("refu")
            try await files.expect("the file is found") { search.target == .file("src/payments/refund.ts") }
            #expect(search.text == "refu")
            try files.enter()
            #expect(!files.sidebar.selector.isOpen && files.model.page == .files)
            try await files.expect("the file and its tree, with the keys") {
                files.text == "export const fee = 1;\n" && files.tree != nil
                    && files.paths.contains("src/payments/refund.ts")
            }
            #expect(files.browser.selection == "src/payments/refund.ts")

            // Again, once the page knows the folder: Return comes before the answer to the last letter.
            #expect(files.model.toggleFiles())
            search = try await openSearch(files.sidebar, in: files.window, draw: files.draw)
            try await files.expect("the files are read") { search.fileCount == 2 }
            try files.type("read")
            try files.enter()
            try await files.expect("the other file") { files.text == "# Atelier\n" && files.tree != nil }

            // Esc gives the keys back to the page, then to the terminal, and no letter reached the session.
            _ = try await openSearch(files.sidebar, in: files.window, draw: files.draw)
            try files.escape()
            #expect(!files.sidebar.selector.isOpen)
            try await files.expect("the tree again") { files.tree != nil }
            #expect(files.model.toggleFiles())
            files.draw()
            #expect(!files.screen.contains("got") && !files.screen.contains("refu"))
        }
    }

    @Test func anotherSessionShownUnderTheSearchBringsItsOwnFiles() async throws {
        try await withFiles(["here.ts": "export {};\n"]) { files in
            let folder = Folder(path: files.folder.path + "/other")
            try FileManager.default.createDirectory(atPath: folder.path, withIntermediateDirectories: true)
            try await folder.git("init", "-q", "-b", "main")
            try folder.write("export const there = 1;\n", to: "there.ts")
            let other = try await files.core.run("cd '\(folder.path)' && exec sleep 600")
            try await eventually("its folder") { files.model.items[other]?.path == folder.path }

            let search = try await openSearch(files.sidebar, in: files.window, draw: files.draw)
            try files.type("here")
            try await files.expect("the file of the first session") { search.target == .file("here.ts") }
            files.model.show(session: other)
            try await files.expect("the file of the second one") { search.target == .file("there.ts") }
            try files.enter()
            try await files.expect("it is shown") { files.model.files(of: other).selection == "there.ts" }
            #expect(files.model.page == .files && !files.sidebar.selector.isOpen)
        }
    }

    @Test func aSessionOrATicketOfAnotherSpaceIsShownFromAnywhere() async throws {
        try await withTickets { tickets in
            let other = Space(name: "Mobile", folder: "/tmp")
            try await tickets.model.editSpaces { $0.add(other) }
            let session = try await tickets.core.run("printf '\\033]0;Calendrier\\007'; exec sleep 600")
            try await tickets.core.place(session, in: other.id)
            try await eventually("the session") { tickets.model.items[session]?.title == "Calendrier" }

            let sidebar = tickets.sidebar
            var search = try await openSearch(sidebar, in: tickets.window, draw: tickets.draw)
            for letter in "calen".unicodeScalars { try tickets.press(0, Int(letter.value)) }
            try await eventually("both are found") {
                search.answered == "calen" && search.groups.map(\.id) == [.sessions, .tickets]
            }
            #expect(search.target == .session(session))
            try tickets.enter()
            #expect(tickets.model.page == .agents && tickets.model.selection == session)
            #expect(tickets.model.currentSpace?.id == other.id)

            // The arrows go from one kind to the next.
            search = try await openSearch(sidebar, in: tickets.window, draw: tickets.draw)
            for letter in "calen".unicodeScalars { try tickets.press(0, Int(letter.value)) }
            try await eventually("found again") { search.answered == "calen" }
            try tickets.down()
            #expect(search.target == .ticket(1789, space: tickets.space.id))
            try tickets.enter()
            #expect(tickets.model.currentSpace?.id == tickets.space.id)
            try await tickets.expectPage([1789])

            // The panel of the spaces takes the place of the search, and the other way round.
            _ = try await openSearch(sidebar, in: tickets.window, draw: tickets.draw)
            sidebar.toggleSelector()
            try await eventuallyStays("the spaces with the keys") {
                tickets.draw()
                return sidebar.selector.showsSpaces && tickets.window.firstResponder is NSTextView
            }
            _ = try await openSearch(sidebar, in: tickets.window, draw: tickets.draw)
            try await eventuallyStays("the search with the keys") {
                tickets.draw()
                return sidebar.selector.search != nil && tickets.window.firstResponder is NSTextView
            }
            try tickets.escape()
            try await tickets.expectPage([1789])
        }
    }

    /// Hands a key out as macOS does, through what watches the keys of the window. No window is the key one here, so
    /// `giveKeys` gives the window those that the panel does not hold.
    private func press(_ character: Unicode.Scalar, code: Int = kVK_ANSI_A, in window: NSWindow) throws {
        NSApplication.shared.sendEvent(
            try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, characters: String(character),
                    charactersIgnoringModifiers: String(character), isARepeat: false, keyCode: UInt16(code))))
    }

    /// Not with a monitor of the test: macOS calls them in any order, so it could come before the one of the app.
    private func giveKeys(to window: NSWindow, of model: AppModel) {
        let holdsKey = model.host.holdsKey
        model.host.holdsKey = { [weak window] event in
            if holdsKey?(event) != true, event.type == .keyDown { window?.sendEvent(event) }
            return true
        }
    }

    @Test func noKeyTypedForTheSearchReachesASession() async throws {
        let echo = "stty -echo; printf '\\033]0;%s\\007' NAME; while read line; do printf \"<<$line>>\"; done"
        try await withFiles(["a.ts": "\n"], program: echo.replacing("NAME", with: "Premier")) { files in
            let (model, selector) = (files.model, files.sidebar.selector)
            let other = try await files.core.run(echo.replacing("NAME", with: "Second"))
            try await eventually("both titles") {
                model.items[other]?.title == "Second" && model.items[files.address]?.title == "Premier"
            }
            giveKeys(to: files.window, of: model)
            @MainActor func type(_ text: String) throws {
                for letter in text.unicodeScalars { try press(letter, in: files.window) }
            }
            model.host.takeKeyboard()
            for round in 0..<100 {
                if model.selection != files.address {
                    try await show(files.address, in: model)
                    model.host.takeKeyboardForChoice()
                }
                try await files.expect("the terminal has the keys") {
                    model.host.takesKeys && files.window.firstResponder === view(of: model)
                }
                // Everything comes before the window has drawn the panel.
                selector.toggleSearch()
                if round.isMultiple(of: 2) {
                    try type("lost")
                    try press("\u{1b}", code: kVK_Escape, in: files.window)
                    try type("k")
                    try await files.expect("round \(round): closed") { !selector.isOpen }
                } else {
                    try type("secon")
                    try press("\r", code: kVK_Return, in: files.window)
                    // For the chosen one, which takes them once it is open.
                    try type("00")
                    try await files.expect("round \(round): the chosen one") { model.selection == other }
                }
            }
            try await show(files.address, in: model)
            try await startTyping(in: model)
            try await files.expect("the terminal has the keys") {
                model.host.takesKeys && files.window.firstResponder === view(of: model)
            }
            try press("\r", code: kVK_Return, in: files.window)
            try await eventually("what the session got") { files.screen.contains(">>") }
            let got = files.screen.replacing("\n", with: "").replacing("\0", with: "")
            #expect(got.contains("<<" + String(repeating: "k", count: 50) + ">>"), "\(got)")

            try await show(other, in: model)
            try await startTyping(in: model)
            try await files.expect("the other terminal has the keys") {
                model.host.takesKeys && files.window.firstResponder === view(of: model)
            }
            try press("\r", code: kVK_Return, in: files.window)
            try await eventually("what the other one got") { files.screen.contains(">>") }
            let gotOther = files.screen.replacing("\n", with: "").replacing("\0", with: "")
            #expect(gotOther.contains(/^<<0*>>/), "\(gotOther)")
        }
    }

    /// Repeats each line that it gets.
    private static let echo = "stty -echo; echo ready; while read line; do printf \"<<$line>>\"; done"

    @Test func noKeyTypedForTheSpacesReachesASession() async throws {
        try await withFiles(["a.ts": "\n"], program: Self.echo) { files in
            let (model, selector) = (files.model, files.sidebar.selector)
            giveKeys(to: files.window, of: model)
            @MainActor func type(_ text: String) throws {
                for letter in text.unicodeScalars { try press(letter, in: files.window) }
            }
            @MainActor func expectTerminal(_ what: Testing.Comment) async throws {
                try await files.expect(what) {
                    model.host.takesKeys && files.window.firstResponder === view(of: model)
                }
            }
            try await startTyping(in: model)
            model.host.takeKeyboard()
            for round in 0..<60 {
                try await expectTerminal("round \(round): the terminal has the keys")
                // Every other time, the session is still being opened to type in when the panel is asked for.
                let isOpening = !round.isMultiple(of: 2)
                if isOpening {
                    model.setAccess(.watching)
                    try await files.expect("only watched") { model.host.phase == .live }
                    model.setAccess(.typing)
                    #expect(model.host.phase == .opening)
                }
                selector.toggle()
                try type("lo")
                // In a third of the rounds, Esc comes before the field too.
                if !round.isMultiple(of: 3) {
                    try await files.expect("round \(round): the field has the first keys") {
                        (files.window.firstResponder as? NSTextView)?.string == "lo"
                    }
                }
                try type("st")
                try press("\u{1b}", code: kVK_Escape, in: files.window)
                try await files.expect("round \(round): closed") { !selector.isOpen }
                try await expectTerminal("round \(round): the terminal has the keys again")
                try type("k")
            }
            try press("\r", code: kVK_Return, in: files.window)
            try await eventually("what the session got") { files.screen.contains(">>") }
            let got = files.screen.replacing("\n", with: "").replacing("\0", with: "")
            #expect(got.contains("<<" + String(repeating: "k", count: 60) + ">>"), "\(got)")
        }
    }

    /// As with ⌘T, then the shortcut of a panel before the terminal is there.
    @Test func aNewTerminalLeavesTheKeysToAnOpenPanel() async throws {
        try await withFiles(["a.ts": "\n"]) { files in
            let (model, selector) = (files.model, files.sidebar.selector)
            try await startTyping(in: model)
            for toggle in [selector.toggle, selector.toggleSearch] {
                // The keys come back to the new terminal, not to the list that had them.
                files.sidebar.takeKeyboard()
                try await files.expect("the list") { files.window.firstResponder is NSTableView }
                toggle()
                try await files.expect("the field") { files.window.firstResponder is NSTextView }
                try files.type("ab")
                let before = model.selection
                try await model.start(["/bin/sh", "-c", Self.echo], in: nil)
                try await files.expect("the new terminal") {
                    model.selection != before && model.host.takesKeys && files.screen.contains("ready")
                }
                try files.type("cd")
                #expect(selector.isOpen)
                #expect((files.window.firstResponder as? NSTextView)?.string == "abcd")
                try files.escape()
                #expect(!selector.isOpen && files.window.firstResponder === view(of: model))
                try files.type("k")
                try files.enter()
                try await eventually("what the new terminal got") { files.screen.contains(">>") }
                #expect(files.screen.contains("<<k>>"), "\(files.screen)")
            }
        }
    }

    @Test func aPanelOpenedAgainAtOnceHasAnEmptyFieldWithTheKeys() async throws {
        try await withFiles(["a.ts": "\n"]) { files in
            try await startTyping(in: files.model)
            let selector = files.sidebar.selector
            for toggle in [selector.toggle, selector.toggleSearch] {
                toggle()
                try await files.expect("the field") { files.window.firstResponder is NSTextView }
                try files.type("abc")
                toggle()
                toggle()
                try await files.expect("an empty field with the keys") {
                    (files.window.firstResponder as? NSTextView)?.string == ""
                }
                toggle()
                // Closed before it was drawn, it does not take the keys later.
                toggle()
                toggle()
                try await eventuallyStays("the terminal with the keys") {
                    files.draw()
                    return !selector.isOpen && files.window.firstResponder === view(of: files.model)
                }
            }
        }
    }

    @Test func closingAPanelGivesTheKeysBackToTheCommentBeingWritten() async throws {
        try await withTickets(writing: true) { tickets in
            tickets.model.page = .tickets
            try await tickets.expectList(of: 14, "the list")
            tickets.model.tickets.open(1843, in: tickets.space.id)
            let field = try await tickets.expectField(1843)
            try await tickets.expectPage([1843])
            #expect(tickets.window.makeFirstResponder(field))
            for letter in "ab".unicodeScalars { try tickets.press(kVK_ANSI_A, Int(letter.value)) }
            field.setSelectedRange(NSRange(location: 1, length: 0))
            let selector = tickets.sidebar.selector
            for (toggle, letter) in [(selector.toggle, "1"), (selector.toggleSearch, "2")] {
                toggle()
                try await eventually("the field of the panel") {
                    tickets.draw()
                    return (tickets.window.firstResponder as? NSTextView)?.isFieldEditor == true
                }
                try tickets.escape()
                #expect(!selector.isOpen)
                // The page behind comes back to the keys only when nothing is being written.
                try await eventuallyStays("the field with the keys") {
                    tickets.draw()
                    return tickets.window.firstResponder === field
                }
                try tickets.press(kVK_ANSI_A, Int(try #require(letter.unicodeScalars.first).value))
            }
            #expect(tickets.model.tickets.entries[tickets.space.id]?.commentDrafts[1843]?.text == "a12b")
        }
    }

    @Test func aSessionThatEndsOrChangesItsNameLeavesTheOpenSearch() async throws {
        try await withFiles(["a.ts": "\n"]) { files in
            let model = files.model
            @MainActor func named(_ name: String) async throws -> String {
                let address = try await files.core.run("printf '\\033]0;\(name)\\007'; exec sleep 600")
                try await eventually("its title") { model.items[address]?.title == name }
                return address
            }
            let (one, two) = (try await named("Calendrier un"), try await named("Calendrier deux"))
            let search = try await openSearch(files.sidebar, in: files.window, draw: files.draw)
            try files.type("calen")
            // On no screen, so nothing asks it to look again.
            let old = Search(model: model)
            old.type("calen")
            @MainActor func found() -> [String] {
                search.groups.first { $0.id == .sessions }?.results.map(\.name) ?? []
            }
            try await files.expect("both") { Set(found()) == ["Calendrier un", "Calendrier deux"] }

            try await eventually("both in the one that is not drawn") {
                old.answered == "calen" && old.groups.first?.results.count == 2
            }

            old.point(.session(one))
            try await model.close(one)
            try await eventually("gone from the list") { model.items[one] == nil }
            // Before the window is drawn again: Return does not take another one in its place.
            #expect(old.target == .session(one))
            #expect(!old.takeTarget() && model.selection == files.address)
            try await files.expect("only the other one") { found() == ["Calendrier deux"] }

            try await model.rename(two, to: "Agenda")
            try await files.expect("none") { search.answered == "calen" && found() == [] }
            try await model.rename(two, to: "Calendrier trois")
            try await files.expect("under its new name") { found() == ["Calendrier trois"] }
        }
    }
}
