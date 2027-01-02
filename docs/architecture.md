# How Pavonis is made

```
Pavonis.app ── HerdrCore (Swift) ── socket ── Herdr Core, session "pavonis" ── shells and agents
  window          connection                    runs from Application Support      outlive the app
```

- **Herdr Core** runs the programs, keeps their screens and stores the spaces. It belongs to launchd, not to the app.
- **`Sources/HerdrCore`** speaks to it: frames, requests, events, the spaces, and installing and starting it. No UI.
- **`Sources/Git`** reads the branch of a folder and its remote `origin` from git's own files and follows them, without the git program. `Repository` runs that program, to add and remove worktrees. `FileStatuses` asks it what changed, and `BranchChanges` what a folder changes since its base branch. No UI.
- **`Sources/Files`** lists one folder at a time, reads the text of a file, says when something changes on disk, and finds the
  parts of the code to color. No UI.
- **`Sources/AgentConversation`** makes a conversation of what an agent does. `Conversation` puts it in order, and `ConversationState` is what the page gets,
  with the question that it can answer and why it cannot read. Each program has a folder, the only place that knows its words. No UI.
  - `ClaudeCode`: `ClaudeHooks` adds the hooks to a command, `JournalEvent` is a line that they write, and `Transcript` says which conversation the
    terminal shows. `QuestionDesk` is where the hook of a permission waits for its answer, and `HeldQuestion` is what it asks.
  - `Codex`: the script `codex` starts a server for the session and `CodexLink` talks to it, over `CodexSocket`. `CodexThreads` says which conversation is
    on screen, and `CodexThread` reads it.
  - `OpenCode`: the plugin `tui.js` writes the session on screen in the journal, and `OpenCodeTranscript` reads it. `OpenCodeCommands` writes what the
    plugin has to do.
- **`Sources/Programs`** runs a program and gives what it printed.
- **`Sources/CloudAgents`** says what a cloud agent is and what a provider of them does. `GitLabLabelProvider` finds those that
  labels started, through `GitLabReader`, and starts or answers one through `GitLabWriter`, which it asks for before each change. `CursorProvider` follows, starts
  and answers the agents of Cursor for all the repositories at once, as one key lists them all. `CloudSettings` reads and writes the settings file. `PollingPace` says how often forges are asked. No UI. In the app, `CloudFollowing`
  follows the repositories of the settings file, reads one agent again when its page opens, and keeps the `AnswerDraft` of each. `CloudSettingsEditor` holds what is typed in the settings until it is saved. `CloudAdvice` has every sentence about what is wrong and what to do.
- **`Sources/Pavonis/Model`** holds what the window shows, for the main thread. `AppModel` is the only source of truth.
- **`Sources/Pavonis/Terminal`** draws one session with SwiftTerm. The bytes go straight from the connection to it, never
  through the model.
- **`Sources/Pavonis/UI`** is SwiftUI. Every color, size and spacing comes from `Theme.swift`.
- **`AppLanguage`** is the language of the texts. `translated(french:english:)` gives a text in it, and dates, sizes and lists use its `locale`.
- **`Activity`** sorts the agents of every space for the activity page. It is made from the sections and the items each time and keeps nothing.
- **`Appearance`** is the look that the user chose. `Theme` and `Typeface` read the shared one, so a view that uses them is drawn again when it changes.
- **`Search`** is the search over everything, for as long as its panel is open. `SearchSource` is a copy of what it looks in, so that each letter is
  answered away from the main thread. It uses the search of each kind: `SpaceSearch`, `TicketList` and `FileIndex`.
- **`Inbox`**, in `Sources/GitLab`, is what GitLab says that others expect from the user. `TicketList` makes one list of it for each reading. `SpaceTickets` keeps what is read, in `inbox.json`.
- **`Sources/pavonis-probe`** prints what the core says, or the user's cloud agents with `--cloud`, without a window.

`Sources/GitLab` reads and changes a project without UI. `GitLabReader` can only send a GET. `GitLabWriter` is the only
type that sends anything else, and there is none while `ProjectSettings.allowsWriting` is off. `TicketDraft` is a change
that is not sent yet. `TicketList` sorts and links its tickets once for each reading, then only
filters them. `SpaceTickets` keeps the last snapshot, the state of the current read, the filters, the open pages and the comments
read in each space. `MergeRequestDetails` is all that is read of one merge request, and `RequestReading` makes its diff. `MergeDraft` is a merge that is
not sent yet, and `PendingMerge` its steps: only the one that confirms can send. The page of a ticket and the panel beside a terminal show the same comments.
`TicketChoice` says which ticket a session is on.

`FileBrowser` holds the files page of one session: the open folders, the chosen file, the search and the place of the reader. It
reads and watches the disk only while the page is on screen. `CodeView` draws the file with an `NSTextView`.

`BranchReview` holds the page of the changes of one session, and reads only while it is on screen. `DiffText` turns the answer of
git into one text and its rows. `DiffView` draws them: the code is an `NSTextView`, with the numbers and signs under it and the
headings over it, so they are never copied. `ReadingMarks` keeps which version of each file was read, for all the sessions.

`ReviewGuide` is what an agent wrote of one version of a file, and `GuideRequest` all that it was given. `GuideWriter` runs the agent
and reads its answer. `ReviewGuides` keeps the guides and knows which are being written, for all the sessions. A guide has the language
that it was asked in, and is only shown in that one. Tests use scripts in
place of the agents: a real one uses the user's quota.

`ReviewNotes` keeps the notes on the lines, for all the sessions. `BranchReview` places them on the diff and makes one message of them,
and `AppModel.continueReview` gives it to the agent as a message is given. `TerminalRecord.takesMessages` says whether an agent is there to read it.

`AgentQuotas` keeps the quota of each agent program and says when to read it again. `QuotaReader` asks the program and reads its answer.
Only `PavonisApp` starts it, so that no test asks a real agent.

`Conversations` gives each launch of an agent its journal, says which ones have something, and removes those whose session is gone.
It also keeps the questions that wait for the page, and lets them go when the terminal was first. `MessageDraft` is what the user writes there:
`AppModel.deliver`, the only way to give a text to an agent, gives it to the core once `TerminalHost.hasEmptyPrompt`, or the plugin of OpenCode, says that nothing is typed in the terminal. Codex gets it
through its server. `ConversationFeed` reads one conversation while its page is on screen. `scripts/fake-claude.py` is a made-up model for the real Claude Code, and
`scripts/fake-openai.py` for the real Codex and OpenCode: the words of the message choose the answer, and their first lines say how to start them.
`scripts/fake-codex.py` is a made-up Codex, for the tests.

`Goal` is an epic or a milestone. `TicketList` gives the ones to show, with their tickets.
`Markdown` turns a description or a comment into blocks, which `MarkdownView` draws. Foundation parses the syntax. Tests use the made-up project in `Tests/FakeGitLab`. For a window check, run
`scripts/fake-gitlab.py 0` and use the local address it prints, the path `atelier/web` and a made-up value
in the secure field. Add `--tickets 1000` for a big project, or `--no-epics` for one that shows milestones. Enter 429 in the server terminal to simulate a rate limit, then a blank line to clear it, `500 todos events` to fail only these lists, or `running`, `failed` or `success` to change the pipeline of !328, `ready` or `draft` to say whether it can be merged, and `push` for a new commit. Add `--writes` to take changes, in memory only,
and `--agents` for tickets where several people started cloud agents, then `agent 1830 agent::working` to move one, with a text after the label for a comment of the bot.
Enter `notify Some text` for a new comment of Jules on #1842, which the inbox shows at the next reading.
`scripts/fake-cursor.py` is Cursor in the same way. Open Pavonis with `PAVONIS_CURSOR_API` set to the address that it prints. The key
is then looked for under that address in the Keychain, so the real one is not sent there. Enter `add Some title`, then `running` or
`finished Some text`, to have an agent live its life.

`Tests/FakeServer` is the HTTP server of the tests, for GitLab and for cloud agents. It answers in the process, through
`URLProtocol`, and nothing reaches the network.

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

- Events arrive on a channel of their own in framed mode, one JSON message per line, and that
  channel needs credit too: without it, updates stop for good after 256 KiB.
- A terminal must have the core's grid before it gets the first bytes. Ghostty resizes its parser
  on another thread, so output is held until the grids match.
- The core sends the screen of a session, never the lines above it. Those are only in the terminal view, so a session that is
  opened again loses them and the place of the reader. A new window size therefore changes the font of the same view.
- SwiftTerm wraps the lines again when its font changes, unless its frame is empty at that moment.
- When the width of a grid changes, SwiftTerm keeps the number of the first row in view, which is then another line. Pavonis
  counts the lines under it and puts the same one back.
- Without Xcode, SwiftUI's `@State` does not compile with the macOS 27 SDK (its macro plugin is
  missing), and there is no Instruments. Pavonis is built with Xcode.

- SwiftTerm draws a new terminal at the first refresh after the window has computed its layout, empty or not. So a session to watch is asked for
  before its terminal is made, and what came meanwhile is drawn at once.

## The tests

Each integration test runs on a core of its own: spaces and sessions in the sidebar, first screen and
live output, 100 fast switches, a smaller window, a core that starts late or restarts. They use
SwiftTerm without Metal and no real window, so Metal, scrolling and the mouse are still checked by hand:
`Pavonis --select t7 --image out.png` saves a picture of one session.

`scripts/losses.py` loses the core 20 times under the real window of `build/Pavonis.app`, and fails if a round leaves another state, a channel, a
key sent or memory behind. The window says what it shows (`--losses`), and a relay on the socket sees the rest.

`scripts/performance.py` runs the performance scenarios in the same window: `PerformanceCheck` measures them (`--measure`), and the script starts
the sessions and writes the table. Leave its window in sight during the 30 minutes. Both scripts take their app, home folder and core from
`scripts/alone.py`.

`Signposts` marks the two waits that the user feels, in the subsystem `dev.pavonis`. `Switch` goes from the selection of a session to its image,
with `First bytes` and `Decoding`. `Echo` goes from a key sent to the core to its echo, with `Echo bytes` and `Decoding`. `Frame` is each frame that the
graphics card ended. Any Pavonis has them: record it with the instrument os_signpost. `scripts/latency.py` does it for 200 keys and 100 clicks, and
makes figures of them. A click ends there once the window has taken in the new terminal. It turns on the signposts of SwiftTerm (`SWIFTTERM_PROFILE=1`), the only ones that say when a frame read the terminal.

Two traps of `xctrace`: given the program of an app, it opens the installed app of that name, and it passes on its own environment, `HC_` variables
too. The script goes through `/usr/bin/env -i` to avoid both.

The integration tests run in parallel, but at most eight of those of the app at once (`.atOnce(8)`). They share the main actor. When
all started together, about 400 waits in each run lasted more than 3 s. In those, the test looked again only every 1.6 s at the
median and 16 s at worst, and some ran out of time. On 28 December 2026, on a MacBook Pro M5 Pro with core 0.1.23, the 199 tests
passed three times in a row in 55 to 57 s, with four busy loops beside them. What a new test has to respect:

- **Never block the main actor.** Most tests share it, so one that waits for `hc` there stops all the others.
  It once made the suite three times as long.
- **Wait with a clock that stops while the Mac sleeps** (`eventually`). With the other one, a Mac that fell asleep during
  the tests failed 27 of them on waking.
- **Wait until the program is ready before typing.** It prints `ready` once it has set its modes.
- **Never start the shell with the files of the user.** Oh My Zsh asks a question when it has an update, and takes the first key that
  a test types. `withModel` gives the shell a home that holds nothing of the user.
- **Wait until the screen is right and stays so** (`eventuallyStays`), not for a fixed time. A title bar can have the right number of
  buttons for a moment, before one more comes.
- **Two connections have no order between them.** Core may read the key typed last first.
- **Check that a view has the keys in the same turn as the key is sent.** SwiftUI can make a page again just after it opened, and for
  a moment none of its views has them.
- **Key monitors have no order either.** macOS calls those of `NSEvent` in any order, so a test does not add its own beside the one
  of the app.
- **A hidden window is drawn by itself**, also when the test does not ask. A test about what is not drawn yet uses a model that no
  window shows.
