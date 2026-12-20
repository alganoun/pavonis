# Keyboard

Keys go to the shown session only, and only while it is open for typing.

## Option

- **On a key that types text, Option types the character of the keyboard layout.** On a French layout
  that is how `{`, `[`, `|`, `\` and `€` are typed.
- **On a key without text, Option is Meta:** arrows, Home, End, Page Up and Down, Delete, Backspace,
  Return, Tab, Escape and F1 to F12. Option+Left and Right move by a word, Option+Backspace deletes one.

So Meta with a letter (Option+B, Option+F) does not exist: press Escape, then the letter.
Option+Space types what the layout says, a no-break space on many of them, as other terminals do.

## Shortcuts that Pavonis keeps

All need Command or the globe key, so no shell shortcut is lost. They come from macOS and SwiftUI:
Pavonis adds none.

| Shortcut | Action |
|---|---|
| ⌘Q, ⌘H, ⌥⌘H, ⌘M | Quit, hide, hide the others, minimize |
| ⌘C, ⌘V, ⌘A | Copy, paste, select all |
| ⌘X, ⌘Z, ⇧⌘Z | Cut, undo, redo: nothing to do in a terminal |
| ⌥⌘S | Show or hide the sidebar |
| ⌘? | Help |
| ⌃⌘Space, 🌐E, 🌐D | Emoji, dictation |

The engines keep a few keys too:

- SwiftTerm: Page Up and Down, without modifiers, move in the history that the view keeps. Full-screen
  programs and those that use the application cursor mode get them.
- SwiftTerm: ⌥⌘O makes Option Meta on every key, until it is pressed again or the session is opened again.
- Ghostty: its own shortcuts are turned off. They came before the menus, so ⌘Q and Ctrl+Tab did nothing.

macOS can take other keys before any app sees them, such as Ctrl+arrows for Mission Control.

## Copy and paste

This is what SwiftTerm does, the default engine.

- **Copying works in every session**, also one that is only watched. Pasting needs a session open for
  typing.
- **In a program that takes the mouse, as Claude Code does, hold Shift or Option to select.** Option
  selects a block. In a session that is only watched, the mouse always selects.
- **A paste of several lines arrives as one block** if the program asked for bracketed paste, as zsh does.
  Otherwise each line end counts as Return, so a shell runs the lines one by one.
- **A pasted text cannot end its own block:** the Escape characters it holds are replaced by spaces.
- **Programs cannot read or write the clipboard.** Reading must stay refused. Writing (OSC 52) would let
  a program copy for the user, over SSH for instance: to decide again when someone needs it.
