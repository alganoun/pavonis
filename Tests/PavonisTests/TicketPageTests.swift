import AppKit
import FakeGitLab
import Foundation
import GitLab
import Testing

@testable import Pavonis

/// What the page of a ticket does with its links, its keys and its copy menu.
@MainActor
@Suite struct TicketPageTests {
    private enum Expected: Equatable { case page(OpenPage), web, nowhere }

    private func link(_ address: String, listed: Set<OpenPage> = [.ticket(12), .request(328)]) throws -> Expected {
        let url = try #require(URL(string: address))
        let project = try #require(URL(string: "https://gitlab.example/Atelier/web"))
        return switch PageLink(url, project: project, isListed: listed.contains) {
        case .page(let page): .page(page)
        case .web(url): .web
        case .web, .nowhere: .nowhere
        }
    }

    @Test(arguments: [
        "https://gitlab.example/Atelier/web/-/issues/12", "https://GITLAB.example/atelier/WEB/-/work_items/12",
        "https://gitlab.example/atelier/web/issues/12", "https://gitlab.example/atelier/web/-/issues/12/",
        "https://gitlab.example/atelier/web/-/issues/12?sort=asc#note_1",
    ])
    func aTicketOfTheListOpensInPavonis(_ address: String) throws {
        #expect(try link(address) == .page(.ticket(12)))
    }

    @Test(arguments: [
        "https://gitlab.example/atelier/web/-/merge_requests/328",
        "https://gitlab.example/atelier/web/merge_requests/328/",
        "https://gitlab.example/atelier/web/-/merge_requests/328#note_1",
    ])
    func aMergeRequestOfTheListOpensInPavonis(_ address: String) throws {
        #expect(try link(address) == .page(.request(328)))
    }

    @Test(arguments: [
        "https://gitlab.example/atelier/web/-/issues/13", "https://gitlab.example/atelier/web/-/merge_requests/12",
        "https://gitlab.example/atelier/mobile/-/issues/12", "https://gitlab.example/atelier/web-2/-/issues/12",
        "https://gitlab.example/atelier/web/-/issues/12/designs", "https://elsewhere.example/atelier/web/-/issues/12",
        "https://gitlab.example:8443/atelier/web/-/issues/12", "https://gitlab.example/atelier/web",
        "https://gitlab.example/atelier/web/-/issues/99999999999999999999",
    ])
    func anyOtherPageOfTheWebGoesToTheBrowser(_ address: String) throws {
        #expect(try link(address) == .web)
    }

    @Test(arguments: ["file:///etc/passwd", "javascript:alert(1)", "mailto:a@b.example", "docs/a.md"])
    func theRestGoesNowhere(_ address: String) throws {
        #expect(try link(address) == .nowhere)
    }

    private func key(_ code: Int, _ character: Int, _ modifiers: NSEvent.ModifierFlags = []) throws -> PageKey? {
        let text = String(try #require(Unicode.Scalar(character)).description)
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
            characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: UInt16(code))
        return PageKey(try #require(event))
    }

    @Test func theKeysOfThePage() throws {
        let arrow: NSEvent.ModifierFlags = [.function, .numericPad]
        #expect(try key(53, 27) == .back)
        #expect(try key(126, NSUpArrowFunctionKey, arrow) == .lineUp)
        #expect(try key(125, NSDownArrowFunctionKey, arrow) == .lineDown)
        #expect(try key(116, NSPageUpFunctionKey, .function) == .pageUp)
        #expect(try key(121, NSPageDownFunctionKey, .function) == .pageDown)
        #expect(try key(115, NSHomeFunctionKey, .function) == .top)
        #expect(try key(119, NSEndFunctionKey, .function) == .bottom)
        #expect(try key(49, 32) == .pageDown && key(49, 32, .shift) == .pageUp)
        // Return, a letter and the shortcuts are not for the page.
        #expect(try key(36, 13) == nil && key(0, 97) == nil && key(8, 99, .command) == nil)
        #expect(try key(125, NSDownArrowFunctionKey, arrow.union(.command)) == nil)
        #expect(try key(125, NSDownArrowFunctionKey, arrow.union(.shift)) == nil)
        #expect(try key(49, 32, .control) == nil)
    }

    @Test func theKeysScrollNoFurtherThanThePageGoes() {
        let scroll = PageScroll()
        let step = Theme.Page.arrowStep
        scroll.place = .init(offset: 0, height: 500, content: 1500)
        #expect(scroll.offset(after: .lineDown) == step && scroll.offset(after: .lineUp) == 0)
        #expect(scroll.offset(after: .pageDown) == 500 - step && scroll.offset(after: .bottom) == 1000)
        #expect(scroll.offset(after: .back) == nil)
        scroll.place.offset = 990
        #expect(scroll.offset(after: .lineDown) == 1000 && scroll.offset(after: .pageUp) == 990 - (500 - step))
        #expect(scroll.offset(after: .top) == 0)
        // A page that is all in sight does not move.
        scroll.place = .init(offset: 0, height: 500, content: 300)
        #expect(scroll.offset(after: .pageDown) == 0 && scroll.offset(after: .bottom) == 0)
    }

    @Test func theCopyMenuGivesTheLinkOrTheNumber() async throws {
        try await FakeGitLab.with { server in
            let reader = try GitLabReader(project: server.project, token: server.token, session: server.session)
            let issues = try await reader.tickets(now: FakeGitLab.now).issues
            var copied: [String] = []
            let issue = try #require(issues.first { $0.iid == 1842 })
            let actions = TicketActions(
                address: issue.webUrl, number: OpenPage.ticket(issue.iid).name, openPage: { _ in },
                copy: { copied.append($0) })
            #expect(TicketCopy.allCases.map(\.title) == ["Copier le lien", "Copier le numéro"])
            for choice in TicketCopy.allCases { actions.take(choice) }
            #expect(copied == ["https://gitlab.example/atelier/web/-/issues/1842", "#1842"])
        }
    }
}
