import AppKit
import Carbon.HIToolbox
import HerdrCore
import Testing

@testable import Pavonis

/// A keyboard layout of macOS, read without selecting it: the user's own stays in use.
@MainActor
private struct KeyboardLayout {
    static let all: [KeyboardLayout] = {
        let sources = TISCreateInputSourceList(nil, true)?.takeRetainedValue() as? [TISInputSource] ?? []
        return sources.compactMap { KeyboardLayout($0) }
    }()
    static let french = all.first { $0.id == "com.apple.keylayout.French" }

    static let textKeys =
        (kVK_ANSI_A...kVK_ANSI_Grave).filter { ![kVK_Return, kVK_Tab, kVK_Space].contains($0) }
        + [kVK_JIS_Yen, kVK_JIS_Underscore]
    enum Shape: UInt32, CaseIterable { case ansi = 40, iso, jis }

    let id: String
    private let data: Data

    private init?(_ source: TISInputSource) {
        guard let id = TISGetInputSourceProperty(source, kTISPropertyInputSourceID),
            let layout = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        self.id = Unmanaged<CFString>.fromOpaque(id).takeUnretainedValue() as String
        data = Unmanaged<CFData>.fromOpaque(layout).takeUnretainedValue() as Data
    }

    func text(_ key: Int, _ modifiers: NSEvent.ModifierFlags, shape: UInt32 = UInt32(LMGetKbdType())) -> String {
        let flags: [(NSEvent.ModifierFlags, Int)] = [(.shift, shiftKey), (.option, optionKey), (.control, controlKey)]
        let state = flags.reduce(0) { modifiers.contains($1.0) ? $0 | $1.1 : $0 }
        var (dead, length, text) = (UInt32(0), 0, [UniChar](repeating: 0, count: 8))
        let status = data.withUnsafeBytes {
            UCKeyTranslate(
                $0.bindMemory(to: UCKeyboardLayout.self).baseAddress, UInt16(key), UInt16(kUCKeyActionDown),
                UInt32(state >> 8), shape, 0, &dead, text.count, &length, &text)
        }
        return status == noErr ? String(utf16CodeUnits: text, count: length) : ""
    }

    func press(
        _ key: Int, _ modifiers: NSEvent.ModifierFlags, shape: UInt32 = UInt32(LMGetKbdType())
    ) -> NSEvent? {
        let event = keyDown(
            key, modifiers, text(key, modifiers, shape: shape),
            ignoringModifiers: text(key, modifiers.intersection(.shift), shape: shape))
        LayoutEvent.text = { text(key, $0, shape: shape) }
        if let event { object_setClass(event, LayoutEvent.self) }
        return event
    }
}

/// AppKit asks the layout in use, not the tested one, for the text of other modifiers.
private final class LayoutEvent: NSEvent {
    nonisolated(unsafe) static var text: (NSEvent.ModifierFlags) -> String = { _ in "" }
    override func characters(byApplyingModifiers modifiers: NSEvent.ModifierFlags) -> String? { Self.text(modifiers) }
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
    private let engine = TerminalEngine(metal: false)

    init() { engine.fit(Grid(cols: 80, rows: 24), in: CGSize(width: 900, height: 600)) }

    private func keys(from action: () throws -> Void) rethrows -> String {
        var typed = Data()
        engine.onInput = { if case .keys(let data) = $0 { typed += data } else { Issue.record("not a key: \($0)") } }
        try action()
        return String(decoding: typed, as: UTF8.self)
    }

    private func keys(from event: NSEvent) -> String {
        keys { if let event = engine.prepare(event) { engine.view.keyDown(with: event) } }
    }

    /// A key that has no text of its own, as AppKit describes it.
    private func press(_ key: Int, _ character: Int, _ modifiers: NSEvent.ModifierFlags = []) throws -> String {
        let text = try String(#require(UnicodeScalar(character)))
        let event = try #require(keyDown(key, modifiers, text, ignoringModifiers: text))
        return keys(from: event)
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
        #expect(keys(from: event) == key.typed)
    }

    @Test(
        .enabled("no French layout here") { await KeyboardLayout.french != nil },
        arguments: [(kVK_ANSI_C, "\u{3}"), (kVK_ANSI_D, "\u{4}"), (kVK_ANSI_W, "\u{1a}"), (kVK_ANSI_Q, "\u{1}")])
    func controlFollowsTheLetterNotItsPlace(key: Int, typed: String) throws {
        let event = try #require(KeyboardLayout.french?.press(key, .control))
        #expect(keys(from: event) == typed)
    }

    @Test(arguments: ["", "\u{1b}[>5u"]) func everyKeyOfEveryLayoutTypesItsText(mode: String) throws {
        engine.feed(Data(mode.utf8)) { _ in }
        var wrong: [String] = []
        for layout in KeyboardLayout.all {
            for (shape, key) in KeyboardLayout.Shape.allCases.flatMap({ shape in
                KeyboardLayout.textKeys.map { (shape.rawValue, $0) }
            }) {
                for modifiers in [[], .shift, .option, [.option, .shift]] as [NSEvent.ModifierFlags] {
                    let text = layout.text(key, modifiers, shape: shape)
                    if text.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) { continue }
                    let event = try #require(layout.press(key, modifiers, shape: shape))
                    let typed = keys(from: event)
                    if typed != text {
                        wrong.append("\(layout.id) \(key) \(modifiers.rawValue): \(typed), not \(text)")
                    }
                }
            }
        }
        #expect(wrong.isEmpty, "\(wrong.count) wrong, such as \(wrong.prefix(5))")
    }

    @Test(arguments: [false, true]) func controlGivesTheLetterOfTheLayoutElseOfAUSKeyboard(isAgent: Bool) throws {
        if isAgent { engine.feed(Data("\u{1b}[>5u".utf8)) { _ in } }
        let us = try #require(KeyboardLayout.all.first { $0.id == "com.apple.keylayout.US" })
        func letter(_ text: String) -> UnicodeScalar? {
            let scalars = text.lowercased().unicodeScalars
            return scalars.count == 1 ? scalars.first.flatMap { ("a"..."z").contains($0) ? $0 : nil } : nil
        }
        var wrong: [String] = []
        for layout in KeyboardLayout.all {
            let isLatin = KeyboardLayout.textKeys.contains { letter(layout.text($0, [])) != nil }
            for key in KeyboardLayout.textKeys {
                let own = letter(layout.text(key, []))
                let control = layout.text(key, .control).unicodeScalars.first?.value ?? 0
                let given = (1...26).contains(control) ? UnicodeScalar(control + 0x60) : nil
                guard let wanted = own ?? (isLatin ? nil : (isAgent ? nil : given) ?? letter(us.text(key, []))) else {
                    continue
                }
                let event = try #require(layout.press(key, .control))
                let typed = keys(from: event)
                let isRight =
                    if isAgent {
                        typed.hasPrefix("\u{1b}[\(wanted.value)") || typed.hasSuffix(":\(wanted.value);5u")
                    } else { typed == String(UnicodeScalar(UInt8(wanted.value & 0x1f))) }
                if !isRight { wrong.append("\(layout.id) \(key): \(typed.debugDescription), not Ctrl+\(wanted)") }
            }
        }
        #expect(wrong.isEmpty, "\(wrong.count) wrong, such as \(wrong.prefix(5))")
    }

    @Test(arguments: ["", "\u{1b}=", "\u{1b}[>5u"]) func theNumberPadTypesWhatItShows(mode: String) throws {
        engine.feed(Data(mode.utf8)) { _ in }
        for (key, text) in [
            (kVK_ANSI_Keypad0, "0"), (kVK_ANSI_Keypad9, "9"), (kVK_ANSI_KeypadDecimal, ","), (kVK_ANSI_KeypadPlus, "+"),
            (kVK_ANSI_KeypadDivide, "/"), (kVK_ANSI_KeypadEquals, "="), (kVK_JIS_KeypadComma, ","),
        ] {
            let event = try #require(keyDown(key, .numericPad, text, ignoringModifiers: text))
            #expect(keys(from: event) == text)
        }
        #expect(try press(kVK_ANSI_KeypadEnter, 0x03, .numericPad) == "\r")
    }

    @Test(arguments: ["", "\u{1b}[>5u"]) func anInputMethodSendsOnlyTheChosenText(mode: String) throws {
        engine.feed(Data(mode.utf8)) { _ in }
        let client = try #require(engine.view as? any NSTextInputClient)
        let nowhere = NSRange(location: NSNotFound, length: 0)
        func compose(_ text: String) {
            let end = NSRange(location: text.utf16.count, length: 0)
            client.setMarkedText(text, selectedRange: end, replacementRange: nowhere)
        }
        #expect(keys { ["n", "に", "にほ", "にほん"].forEach(compose) } == "" && client.hasMarkedText())
        #expect(keys { client.insertText("日本", replacementRange: nowhere) } == "日本")
        #expect(keys { ["か", ""].forEach(compose) } == "" && !client.hasMarkedText())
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
