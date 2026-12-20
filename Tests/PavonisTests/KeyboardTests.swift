import AppKit
import Carbon.HIToolbox
import HerdrCore
import Testing

@testable import Pavonis

/// A keyboard layout of macOS, read without selecting it: the user's own stays in use.
@MainActor
private struct KeyboardLayout {
    static let french = KeyboardLayout("com.apple.keylayout.French")
    private let data: Data

    private init?(_ id: String) {
        let filter = [kTISPropertyInputSourceID as String: id] as CFDictionary
        guard let sources = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource],
            let layout = sources.first.flatMap({ TISGetInputSourceProperty($0, kTISPropertyUnicodeKeyLayoutData) })
        else { return nil }
        data = Unmanaged<CFData>.fromOpaque(layout).takeUnretainedValue() as Data
    }

    private func characters(_ key: Int, _ modifiers: NSEvent.ModifierFlags) -> String {
        let flags: [(NSEvent.ModifierFlags, Int)] = [(.shift, shiftKey), (.option, optionKey), (.control, controlKey)]
        let state = flags.reduce(0) { modifiers.contains($1.0) ? $0 | $1.1 : $0 }
        var (dead, length, text) = (UInt32(0), 0, [UniChar](repeating: 0, count: 4))
        let status = data.withUnsafeBytes {
            UCKeyTranslate(
                $0.bindMemory(to: UCKeyboardLayout.self).baseAddress, UInt16(key), UInt16(kUCKeyActionDown),
                UInt32(state >> 8), UInt32(LMGetKbdType()), 0, &dead, text.count, &length, &text)
        }
        return status == noErr ? String(utf16CodeUnits: text, count: length) : ""
    }

    func press(_ key: Int, _ modifiers: NSEvent.ModifierFlags) -> NSEvent? {
        let plain = characters(key, modifiers.intersection(.shift))
        return keyDown(key, modifiers, characters(key, modifiers), ignoringModifiers: plain)
    }
}

private func keyDown(
    _ key: Int, _ modifiers: NSEvent.ModifierFlags, _ characters: String, ignoringModifiers: String
) -> NSEvent? {
    NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
        characters: characters, charactersIgnoringModifiers: ignoringModifiers, isARepeat: false, keyCode: UInt16(key))
}

@MainActor
@Suite struct KeyboardTests {
    private let engine = SwiftTermEngine(metal: false)

    init() { engine.fit(Grid(cols: 80, rows: 24), in: CGSize(width: 900, height: 600)) }

    private func keys(from action: () throws -> Void) rethrows -> String {
        var typed = Data()
        engine.onInput = { if case .keys(let data) = $0 { typed += data } else { Issue.record("not a key: \($0)") } }
        try action()
        return String(decoding: typed, as: UTF8.self)
    }

    /// A key that has no text of its own, as AppKit describes it.
    private func press(_ key: Int, _ character: Int, _ modifiers: NSEvent.ModifierFlags = []) throws -> String {
        let text = try String(#require(UnicodeScalar(character)))
        let event = try #require(keyDown(key, modifiers, text, ignoringModifiers: text))
        return keys { engine.view.keyDown(with: event) }
    }

    /// Agents turn on the kitty keyboard protocol, in which SwiftTerm describes keys in another way.
    @Test(
        .enabled("no French layout here") { await KeyboardLayout.french != nil },
        arguments: ["", "\u{1b}[>1u"],
        [
            (kVK_ANSI_2, [], "é"), (kVK_ANSI_2, .shift, "2"), (kVK_ANSI_Q, [], "a"),
            (kVK_ANSI_5, .option, "{"), (kVK_ANSI_Minus, .option, "}"), (kVK_ANSI_5, [.option, .shift], "["),
            (kVK_ANSI_Minus, [.option, .shift], "]"), (kVK_ANSI_L, [.option, .shift], "|"),
            (kVK_ANSI_Period, [.option, .shift], "\\"), (kVK_ANSI_RightBracket, .option, "€"),
        ] as [(Int, NSEvent.ModifierFlags, String)])
    func optionTypesTheCharactersOfTheLayout(
        mode: String, key: (code: Int, modifiers: NSEvent.ModifierFlags, typed: String)
    ) throws {
        engine.feed(Data(mode.utf8)) { _ in }
        let event = try #require(KeyboardLayout.french?.press(key.code, key.modifiers))
        #expect(keys { engine.view.keyDown(with: event) } == key.typed)
    }

    @Test(
        .enabled("no French layout here") { await KeyboardLayout.french != nil },
        arguments: [(kVK_ANSI_C, "\u{3}"), (kVK_ANSI_D, "\u{4}"), (kVK_ANSI_W, "\u{1a}"), (kVK_ANSI_Q, "\u{1}")])
    func controlFollowsTheLetterNotItsPlace(key: Int, typed: String) throws {
        let event = try #require(KeyboardLayout.french?.press(key, .control))
        #expect(keys { engine.view.keyDown(with: event) } == typed)
    }

    /// AppKit shows the accent as marked text, then inserts the letter that carries it.
    @Test func aDeadKeyWaitsForItsLetter() throws {
        let client = try #require(engine.view as? any NSTextInputClient)
        let nowhere = NSRange(location: NSNotFound, length: 0)
        let accent = keys {
            client.setMarkedText("^", selectedRange: NSRange(location: 1, length: 0), replacementRange: nowhere)
        }
        #expect(accent == "" && client.hasMarkedText())
        #expect(keys { client.insertText("ê", replacementRange: nowhere) } == "ê")
        #expect(!client.hasMarkedText())
    }

    @Test func optionIsMetaOnKeysWithoutText() throws {
        #expect(try press(kVK_Delete, 0x7f, .option) == "\u{1b}\u{7f}")
        #expect(try press(kVK_Return, 0x0d, .option) == "\u{1b}\r")
        #expect(try press(kVK_LeftArrow, NSLeftArrowFunctionKey, [.option, .function, .numericPad]) == "\u{1b}b")
        #expect(try press(kVK_RightArrow, NSRightArrowFunctionKey, [.option, .function, .numericPad]) == "\u{1b}f")
        #expect(try press(kVK_Home, NSHomeFunctionKey, [.option, .function]) == "\u{1b}[1;3H")
    }

    @Test func sendsTheKeysThatHaveNoText() throws {
        #expect(try press(kVK_Return, 0x0d) == "\r")
        #expect(try press(kVK_Delete, 0x7f) == "\u{7f}")
        #expect(try press(kVK_Escape, 0x1b) == "\u{1b}")
        #expect(try press(kVK_Tab, 0x09) == "\t")
        #expect(try press(kVK_Tab, 0x19, .shift) == "\u{1b}[Z")
        let functionKeys = [
            (kVK_F1, "OP"), (kVK_F2, "OQ"), (kVK_F3, "OR"), (kVK_F4, "OS"), (kVK_F5, "[15~"), (kVK_F6, "[17~"),
            (kVK_F7, "[18~"), (kVK_F8, "[19~"), (kVK_F9, "[20~"), (kVK_F10, "[21~"), (kVK_F11, "[23~"),
            (kVK_F12, "[24~"),
        ]
        for (index, (key, sent)) in functionKeys.enumerated() {
            #expect(try press(key, NSF1FunctionKey + index, .function) == "\u{1b}" + sent)
        }
    }

    @Test func movesInTheModeTheProgramAskedFor() throws {
        let moves = [
            (kVK_UpArrow, NSUpArrowFunctionKey, "A"), (kVK_DownArrow, NSDownArrowFunctionKey, "B"),
            (kVK_RightArrow, NSRightArrowFunctionKey, "C"), (kVK_LeftArrow, NSLeftArrowFunctionKey, "D"),
            (kVK_Home, NSHomeFunctionKey, "H"), (kVK_End, NSEndFunctionKey, "F"),
        ]
        for (mode, prefix) in [("\u{1b}[?1h", "\u{1b}O"), ("\u{1b}[?1l", "\u{1b}[")] {
            engine.feed(Data(mode.utf8)) { _ in }
            for (key, character, letter) in moves {
                #expect(try press(key, character, .function) == prefix + letter)
            }
        }
    }

    /// In a shell they move in the history that the view keeps, and full-screen programs get them.
    @Test func pageKeysGoToFullScreenPrograms() throws {
        #expect(try press(kVK_PageUp, NSPageUpFunctionKey, .function) == "")
        engine.feed(Data("\u{1b}[?1049h".utf8)) { _ in }
        #expect(try press(kVK_PageUp, NSPageUpFunctionKey, .function) == "\u{1b}[5~")
        #expect(try press(kVK_PageDown, NSPageDownFunctionKey, .function) == "\u{1b}[6~")
    }
}
