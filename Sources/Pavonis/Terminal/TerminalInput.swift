import Foundation

/// What a terminal emits, told apart by where it comes from: the bytes can be the same.
enum TerminalInput: Equatable {
    /// What the user does: keys, pastes, the mouse.
    case keys(Data)
    /// What the terminal answers to the program by itself.
    case reply(Data)

    /// Core reports the focus to the program, from what we tell it, so SwiftTerm's own reports are dropped. It makes
    /// one when the focus changes, and one each time the output asks for them, as every paint of Core does again.
    /// Nothing but the bytes tells the second kind from an answer. They come whole, and no key or answer is the same.
    static func isFocusReport(_ data: Data) -> Bool { data == Data("\u{1b}[I".utf8) || data == Data("\u{1b}[O".utf8) }
}
