# How Pavonis is made

```
Pavonis.app ── HerdrCore (Swift) ── socket ── Herdr Core, session "pavonis" ── shells and agents
  window          connection                    runs from Application Support      outlive the app
```

Herdr Core runs the programs, keeps their screens and stores the spaces. It is a process of its own, not a part of the
app, so the programs go on when Pavonis quits.

## The parts

Only the app has an interface. The other parts know nothing of the window.

- **`HerdrCore`** speaks to the core: requests, events and the spaces. It also installs the core and starts it.
- **`Git`** reads the branch and the remote of a folder from git's own files. It runs the git program for the worktrees and for what changed.
- **`Files`** lists one folder at a time, reads a file, and says when something changes on disk.
- **`GitLab`** reads and changes a project. `GitLabReader` can only send a GET. `GitLabWriter` is the only type that sends anything else, and
  there is none while the changes are off for the project.
- **`CloudAgents`** has one provider for GitLab labels and one for Cursor. It gets a `GitLabWriter` before each change, or cannot make it.
- **`AgentConversation`** makes a conversation of what an agent does. Each program has a folder, the only place that knows its words:
  - `ClaudeCode` adds hooks to the command. They write a journal, and hold a question until it is answered.
  - `Codex` starts a server for the session and talks to it over a socket.
  - `OpenCode` has a plugin that writes the session on screen in the journal.
- **`Programs`** runs a program and gives what it printed.

## The app

- **`AppModel` is the only source of truth** for what the window shows. It lives on the main thread.
- **The bytes of a terminal go straight to SwiftTerm**, never through the model.
- **Every color, size and space comes from `Theme`**, and every font from `Typeface`. They read the look that the user chose.
- **A page reads only while it is on screen**: the files, the changes, a conversation, a ticket.
- **What is shown is made again from what was read**, and not kept twice: the activity, the lists of tickets, the epics.
- **The search works on a copy**, `SearchSource`, so that each letter is answered away from the main thread.
- **What is not sent yet has its own type**: `TicketDraft`, `MergeDraft`, `MessageDraft`, `AnswerDraft`. Only the step that the user confirms can send.
- **`AppModel.deliver` is the only way to give a text to an agent.** It sends it once the agent says that nothing is typed in its terminal.
- **The quotas are read by asking the real program.** Only `PavonisApp` starts that, so no test does.

## The two languages

![The first launch and the cards of a lost connection, in French and in English](design/languages.png)

- **A text is written `translated(french: "…", english: "…")`.** The compiler refuses a text with one language.
- **Each screen has its texts in a file of `Sources/Pavonis/UI/Texts`**, such as `FirstLaunchTexts`, and each text has a name. A view says
  `FirstLaunchTexts.createSpaceTitle`: it reads without its sentences, and a translation is reviewed in one place. What several screens share
  is in `CommonTexts`.
- **Not a String Catalog of Apple.** A translation that is missing there is only seen when the app runs, in the other language. What is
  lost: a third language would mean changing every text.
- **`scripts/lint.sh` finds what the compiler cannot see**: a text without its translation, a translated text outside
  of these files, and two languages that do not have the same values.
- **macOS chooses the language**, among those that `scripts/bundle.sh` declares: the one given to Pavonis alone in its settings, else the first
  language of the Mac that Pavonis has, else English. The menus that macOS adds and the windows of Sparkle follow it too. It is read once, when
  Pavonis opens. `-AppleLanguages "(en)"` gives another one to a single launch.
- **Outside the app, Pavonis is in French**: `swift run` and the tests declare no language, so the tests read the same texts on any Mac.
- **Dates, times, sizes and lists follow the language of Pavonis**, not the one of the Mac. English is the one of the United States.
- **A text that changes with a count is written `translatedPlural`**, with a singular and a plural. Zero is singular in French, and plural in English.
- **The reason that Herdr Core gives stays as it is**, in English, as it is where to look.
- **The same term has the same word everywhere**: [the list](words.md).

## What the core taught

- Events come on a channel of their own, one JSON message per line. That channel needs credit too: without it, updates stop for good after
  256 KiB.
- The core does not say who uses a session. A stream opened as `resumed` gets the size that it asks for only when no other window was active
  there, and the answer says which size the session has. So Pavonis asks that way, and leaves the session read-only when it got another size.
- A window counts as active after a key, a size or the focus. One that lost its connection and did nothing since does not.
- A session that no window has open goes back to the size that the core gives by default, 200 x 120.
- A terminal must have the grid of the core before it gets the first bytes.
- The core sends the screen of a session, never the lines above it. Those are only in the terminal view, so a session that is opened again
  loses them.
- SwiftTerm wraps the lines again when its font changes, unless its frame is empty at that moment.
- When the width of a grid changes, SwiftTerm keeps the number of the first row in view, which is then another line. Pavonis counts the lines
  under it and puts the same one back.
- SwiftTerm draws a new terminal at the first refresh after the layout, empty or not. So a session is asked for before its terminal is made,
  and what came meanwhile is drawn at once.
