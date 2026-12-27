import AppKit
import Foundation
import HerdrCore
import Observation
import SwiftTerm
import SwiftUI
import Synchronization
import Testing

@testable import Pavonis

@MainActor
@Suite struct AppearanceTests {
    /// Settings of their own, never those of the user.
    private func withSettings(_ body: (UserDefaults) throws -> Void) throws {
        let name = "pavonis-test-\(UUID().uuidString)"
        let settings = try #require(UserDefaults(suiteName: name))
        defer { settings.removePersistentDomain(forName: name) }
        try body(settings)
    }

    private func opened(with settings: UserDefaults) -> Appearance {
        let appearance = Appearance()
        appearance.follow(settings)
        return appearance
    }

    @Test func eachChoiceIsThereAfterARestart() throws {
        try withSettings { settings in
            let before = opened(with: settings)
            #expect(before.accent == .pierre && before.textFont == .geist)
            #expect(before.terminalFont == TerminalFont(face: .jetBrainsMono, size: 13))
            #expect(before.showsProgram && !before.showsIdleSubagents)

            before.accent = .iris
            before.textFont = .system
            before.terminalFont = TerminalFont(face: .menlo, size: 16)
            before.showsProgram = false
            before.showsIdleSubagents = true

            let after = opened(with: settings)
            #expect(after.accent == .iris && after.textFont == .system)
            #expect(after.terminalFont == TerminalFont(face: .menlo, size: 16))
            #expect(!after.showsProgram && after.showsIdleSubagents)
        }
    }

    /// Such as those of another version, or changed by hand.
    @Test func aChoiceThatCannotBeReadIsTheFirstOne() throws {
        try withSettings { settings in
            settings.set("rubis", forKey: "appearance.accent")
            settings.set("menlo", forKey: "appearance.terminalFace")
            settings.set(400, forKey: "appearance.terminalSize")
            settings.set("maybe", forKey: "appearance.showsProgram")
            let appearance = opened(with: settings)
            #expect(appearance.accent == .pierre)
            #expect(appearance.terminalFont == TerminalFont(face: .menlo, size: 13))
            #expect(appearance.showsProgram)
        }
    }

    /// Nothing here waits, so no other test sees these choices.
    @Test func whatIsOnScreenIsDrawnAgainWithTheChoice() {
        let shared = Appearance.shared
        defer { (shared.accent, shared.textFont) = (.pierre, .geist) }
        let changes = Mutex(0)
        func follow(_ draw: () -> Void) {
            withObservationTracking(draw) { changes.withLock { $0 += 1 } }
        }
        let (accent, font) = (Theme.accent, Typeface.text(13))
        follow { _ = Theme.accent }
        shared.accent = .sauge
        #expect(changes.withLock { $0 } == 1)
        #expect(Theme.accent != accent && Theme.accent == Theme.accent(.sauge))
        follow { _ = Typeface.text(13) }
        shared.textFont = .system
        #expect(changes.withLock { $0 } == 2)
        #expect(Typeface.text(13) != font && Typeface.nsText(13) == .systemFont(ofSize: 13))
    }

    @Test(arguments: TerminalFont.Face.allCases) func anotherTerminalFontKeepsTheScreen(face: TerminalFont.Face) throws
    {
        let engine = TerminalEngine(metal: false)
        let view = try #require(engine.view as? TerminalView)
        let (grid, room) = (Grid(cols: 40, rows: 10), CGSize(width: 900, height: 600))
        engine.fit(grid, in: room)
        engine.feed(Data("one\r\ntwo".utf8)) { _ in }
        engine.font = TerminalFont(face: face, size: 16)
        engine.fit(grid, in: room)
        #expect(view.font == Typeface.terminal(face, 16) && view.font.isFixedPitch)
        #expect(view.terminalDimensions.cols == 40 && view.terminalDimensions.rows == 10)
        #expect(String(decoding: view.getBufferAsData(), as: UTF8.self).hasPrefix("one\ntwo"))
        #expect(!engine.needsRefit(in: room))
    }
}
