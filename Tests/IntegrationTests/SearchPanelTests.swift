import AppKit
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
            #expect(tickets.model.currentSpace?.id == other.id && tickets.model.host.access == .watching)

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
            for _ in 0..<5 {
                tickets.draw()
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(sidebar.selector.showsSpaces && tickets.window.firstResponder is NSTextView)
            _ = try await openSearch(sidebar, in: tickets.window, draw: tickets.draw)
            for _ in 0..<5 {
                tickets.draw()
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(sidebar.selector.search != nil && tickets.window.firstResponder is NSTextView)
            try tickets.escape()
            try await tickets.expectPage([1789])
        }
    }
}
