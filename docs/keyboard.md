# Keyboard

Keys go to the shown session only, and only while it is open for typing.

A session is open for typing as soon as it is chosen, at the size of the window. When another window uses it, such as Herdr, that window
keeps its size and the keys: the session is read-only here, and "Type here" under it takes it over. What is typed before a session is open
is lost, and never reaches the one before nor the one after. While another page is on screen, the session stays as it is and gets no key.

## Layouts

Every layout of macOS works: Pavonis sends the text that the layout gives. A test types every key of all of
them, on the ANSI, ISO and JIS shapes of keyboard, in a shell and in an agent.

- **Control follows the letter of the layout.** Ctrl+A is the key that types `a`, also on AZERTY or Dvorak.
- **Without Latin letters, Control goes by the place of the key**, unless the layout says otherwise. On a Russian
  or Arabic layout Ctrl+C is the key where a US keyboard has `C`.
- **Japanese, Chinese, Korean and other input methods** send only the text that was chosen.
- **The number pad always types what it shows**, with the comma of European keyboards, and its Enter is Return.
  Programs that ask for number pad codes do not get them: a Mac has no Num Lock to choose.

## Option

- **On a key that types text, Option types the character of the keyboard layout.** On a French layout
  that is how `{`, `[`, `|`, `\` and `€` are typed.
- **On a key without text, Option is Meta:** arrows, Home, End, Page Up and Down, Delete, Backspace,
  Return, Tab, Escape and F1 to F12. Option+Left and Right move by a word, Option+Backspace deletes one.

So Meta with a letter (Option+B, Option+F) does not exist: press Escape, then the letter.
Option+Space types what the layout says, a no-break space on many of them, as other terminals do.

## Shortcuts that Pavonis keeps

All need Command or the globe key, so no shell shortcut is lost. Those of the first table are ours, and are in the menus
"Pavonis", "File", "Go" and "Terminals". The others come from macOS and SwiftUI.

| Shortcut | Action |
|---|---|
| ⌘, | Open the [settings](#settings) |
| ⇧⌘P | Open or close the [search](#search) |
| ⇧⌘S | Open or close the [space selector](#space-selector) |
| ⇧⌘T | Go to the [tickets](#tickets) of the space, or back to the agents |
| ⇧⌘I | Show the [inbox](#inbox) of the space, or go back to the agents from it |
| ⇧⌘A | Show the [activity](#activity) of every space, or go back to the terminal |
| ⇧⌘E | Show the [files](#files) of the shown session, or go back to its terminal |
| ⇧⌘D | Show the [changes](#changes) of the shown session, or go back to its terminal |
| ⇧⌘L | Show the shown session of Claude Code, Codex or OpenCode as a [conversation](#conversation), or go back to its terminal |
| ⇧⌘R | Show the next agent that waits for an answer, in any space |
| ⌥⌘↑, ⌥⌘↓ | Show the previous or next session of the space. They go round at both ends |
| ⌥⌘→ | Type in the shown session, also when another window uses it |
| ⌃⌘T | Show or hide the ticket beside the shown terminal. The keys stay where they are |
| ⌥⌘← | Go to the list of sessions and cloud agents, where ↑ and ↓ choose |
| ⌘T | New terminal, in the space on screen |
| ⌘1 to ⌘9 | Show the first nine terminals of the space |

| Shortcut | Action |
|---|---|
| ⌘Q, ⌘H, ⌥⌘H, ⌘M | Quit, hide, hide the others, minimize |
| ⌘C, ⌘V, ⌘A | Copy, paste, select all |
| ⌘X, ⌘Z, ⇧⌘Z | Cut, undo, redo: nothing to do in a terminal |
| ⌥⌘S | Show or hide the sidebar |
| ⌘? | Help |
| ⌃⌘Space, 🌐E, 🌐D | Emoji, dictation |

So ⇧⌘R leads to the answer that an agent waits for, wherever the keyboard was. These shortcuts and a click in the list give the keys to the
session. ↑ and ↓ leave them in the list. ⌥⌘← leaves a session open to type in, and ⌥⌘→ comes back to it.
A shortcut of the menu "Go" that has nothing to do beeps, and never reaches the program.

Every other action is in the menu bar, which ⌃F2 opens and ⌘? searches: "Session" for the shown session, "Space" for the
space on screen.

⌘1 to ⌘9 go by the place of the key, so they need no Shift on an AZERTY keyboard. A program gets them instead when it asked
the kitty keyboard protocol for every key (flag 8) and its session is open for typing. No program says which keys it
uses, and Claude Code and Codex ask for less than that, so there the shortcuts work.

SwiftTerm, the terminal engine, keeps a few keys too:

- Page Up and Down, without modifiers, move in the history that the view keeps. Full-screen
  programs and those that use the application cursor mode get them.
- ⌥⌘O makes Option Meta on every key, until it is pressed again or the session is opened again.

macOS can take other keys before any app sees them, such as Ctrl+arrows for Mission Control.

## Space selector

⇧⌘S or the button at the top of the sidebar opens it, with the keyboard on its search field.
Typing keeps the spaces whose name contains the text, ignoring case and accents. These keys are only for the open
selector, and none of them reaches the terminal.

| Key | Action |
|---|---|
| ↑, ↓ | Move the choice, and go round at both ends |
| ↵ | Show the chosen space |
| Esc | Close it |

A terminal that opens meanwhile, as after ⌘T then ⇧⌘S, leaves the keys to the selector and gets them when it closes.

Closing it without a choice gives the keys back to where they were, such as a comment being written. A choice gives them to the session that it
shows. Keys of an input method stay with the method.

## Search

⇧⌘P or the magnifier at the top of the sidebar opens it from any page, with the keyboard on its field. It finds a session, a space, a ticket
or a file of the shown session. While it is open, no key reaches a session. Keys typed before its field is drawn wait for it, and a new
terminal waits for it to close.

| Key | Action |
|---|---|
| ↑, ↓ | Move the choice from one kind to the next, and go round at both ends |
| ↵ | Show the chosen result. A session gets the keys |
| Esc | Close it. The keys go back to where they were: a comment being written, the page or the session |

## Activity

The page has the keys as soon as it is on screen, and no key goes to a session until one is shown again. ↑, ↓, Space, Page Up, Page Down,
Home and End scroll, as on the page of a ticket. Esc goes back to the terminal.

"Answer" and "Resume" open the session to type in it. The other buttons only show it.

## Conversation

The page has the keys as soon as it is on screen, and no key goes to the session, even open to type in, until its terminal is shown again. ↑, ↓, Space,
Page Up, Page Down, Home and End scroll, as on the page of a ticket. Esc goes back to the terminal, and "Answer in the terminal"
opens it to type in it.

| Key | Action |
|---|---|
| ⌘↩ | Write to the agent, then send the message |
| ⌘. | Stop the agent while it works |
| Esc | In the message, give the keys back to the page. The text is kept |

## Inbox

The list has the keys as soon as it is on screen, and no key goes to a session until one is shown again.

| Key | Action |
|---|---|
| ↑, ↓ | Go to another entry, which reads it |
| ↵ | Open its ticket or its merge request, else its page in the browser |
| Esc | On that page, come back to the same entry |

## Tickets

The list or the board has the keys as soon as it is on screen, and no key goes to a session until one is shown again.

| Key | Action |
|---|---|
| ↑, ↓ | Move from ticket to ticket, over the titles and the folded groups |
| ↵ | Open the page of the ticket |

On the board, ↑ and ↓ move in a column and stop at its ends. ← and → go to the next column that is open and has tickets. The
board scrolls to keep the chosen ticket in sight.

On the page of a ticket:

| Key | Action |
|---|---|
| Esc | Go back, to the ticket that led here or to the same place in the list |
| ↑, ↓ | Scroll |
| Space, ⇧Space, Page Down, Page Up | Scroll by a screen |
| Home, End | Go to the top or the bottom |

The list of the merge requests and the page of each have the same keys. The "Diff" of that page has the keys as soon as it is on screen,
and Esc goes from it to "Overview".

When the project allows changes:

| Key | Action |
|---|---|
| ⌘↩ | Send the comment being written, else the change in the bar. After a failure or a warning, the bar needs a click |
| Esc | In the comment field, leave it. The text stays |

In the sheet "Prepare the merge":

| Key | Action |
|---|---|
| ↵ | "Continue", except in a message, where it adds a line |
| Esc | Go back from the confirmation, else close the sheet |

"Merge" has no key.

In the sheet "Choose a ticket", the search field has the keys. It takes a number or a part of the title.

| Key | Action |
|---|---|
| ↑, ↓ | Move the choice, and go round at both ends |
| ↵ | Give the chosen ticket to the session |
| Esc | Close it |

## Cloud agents

↑ and ↓ in the list of the sidebar go on from the sessions to the cloud agents, and the page of the chosen one shows at once.
The list keeps ↑ and ↓, and no key goes to a session until one is shown again.

| Key | Action |
|---|---|
| ↑, ↓ | Show the previous or next row of the list |
| Space, ⇧Space, Page Down, Page Up | Scroll the page by a screen |
| Home, End | Go to the top or the bottom of the page |
| Esc | Go back to the session |

In the field "Answer on GitLab" of an agent that waits:

| Key | Action |
|---|---|
| ⌘↩ | Publish the comment and start the agent again |
| Esc | Leave the field, and keep the text |

The field "Continue with Cursor" has the same keys: ⌘↩ sends the message, which starts the agent again. It does not take the focus
by itself, as an agent that ended asks for nothing.

In "Via Cursor", Return in the message is a new line.

The confirmation of the first cloud agent of a project has no key that starts it.

⇧⌘R, ⌥⌘↑ and ⌥⌘↓ go through local sessions only.

## Settings

⌘, or the gear at the bottom of the sidebar opens "Appearance". Each change applies at once. No key goes to a session until one is
shown again.

| Key | Action |
|---|---|
| Esc | Close the settings and go back |

As in every app, the keys reach the buttons and the menus of the page when "Keyboard navigation" is on in the settings of macOS.

## Settings of the cloud agents

"Add a repository" gives the keys to its first field. No key goes to a session until one is shown again.

| Key | Action |
|---|---|
| ⇥, ⇧⇥ | Go to the next or previous field |
| ↵ in a field, ⌘S | Save the repository and the typed secrets |
| Esc | Leave the field, else close the settings and go back. What is typed stays, but for the secrets |

## Files

The tree has the keys as soon as the page is on screen, and no key goes to the session until its terminal is shown again.

| Key | Action |
|---|---|
| ↑, ↓ | Move from row to row. A file shows at once |
| → | Open the folder, then go to its first row |
| ← | Close the folder, else go to the one that holds the row |
| ↵ | Open or close the folder |
| Page Up, Page Down, Home, End | Move by a screen, or to the first or last row |
| ⌘F | Search a file by its name |
| Esc | Go back to the terminal |

In the search, ↑ and ↓ move the choice, ↵ shows the file in the tree, and Esc closes the search.

A click in the text of the file gives it the keys, to select and copy.

## Changes

The list has the keys as soon as the page is on screen, and no key goes to the session until its terminal is shown again.

| Key | Action |
|---|---|
| ↑, ↓ | Show the previous or next file, or commit |
| ←, → | Go to the files, or to the commits |
| Page Up, Page Down, Home, End | Move by a screen, or to the first or last row |
| J, K | Show the next or previous file |
| V | Mark the file on screen as read, and show the next one that is left |
| N | In the diff, write a note on the line of the cursor, else on the first changed line in sight |
| Esc | Close the list of the notes, else go back to the terminal |

A click in the diff gives it the keys, to select and copy the code. J, K, V and Esc work from there too. They are the keys that
type these letters, on any layout. A held V marks one file only.

In a note, every key types. Esc and ⌘↩ close it and give the keys back to the diff. The text is kept.

## Without a session

These keys are for the card in the middle of the window, and only while the space selector is closed.

| Key | Action |
|---|---|
| ↵ | Create the first space, start the chosen agent, or try to start the core again |
| ←, → | Choose another agent |
| ⌘T | "Terminal only". ↵ does it too when no agent was found |

## Copy and paste

This is what SwiftTerm does.

- **Copying works in every session**, also one that is only watched. Pasting needs a session open for
  typing.
- **In a program that takes the mouse, as Claude Code does, hold Shift or Option to select.** Option
  selects a block. Each selection replaces the one before. In a session that is only watched, the mouse
  always selects.
- **Everywhere else, Shift extends the selection.**
- **A paste of several lines arrives as one block** if the program asked for bracketed paste, as zsh does.
  Otherwise each line end counts as Return, so a shell runs the lines one by one.
- **A pasted text cannot end its own block:** the Escape characters it holds are replaced by spaces.
- **Programs cannot read or write the clipboard.** Reading must stay refused. Writing (OSC 52) would let
  a program copy for the user, over SSH for instance: to decide again when someone needs it.
