# Pavonis: plan of the first prototype

**Question to settle:** can a native Swift client stay responsive with 30 Herdr Core sessions,
with a faithful terminal and comfortable typing?

**Demo to reach:** open Pavonis, without Herdr, choose a space, spot an agent that waits for an
answer, open its terminal and answer. Switch sessions with the keyboard, quit, open again and find
the session still running.

Based on the plan written by Codex ("Deck pour macOS"), updated with what lots 0 and 1 taught.

## Decisions

- **Pavonis is a standalone app with its own Herdr Core**, in the session `pavonis`. This replaces "open Pavonis next
  to Herdr", see [how it runs its core](#the-core-of-pavonis).
- **Mac only, in Swift 6** with SwiftUI and AppKit, for now. Windows or Linux would mean Rust.
- **Spaces belong to Pavonis**, in its own core. It neither reads nor writes those of Herdr, and imports nothing from
  it. This replaces "spaces come from Herdr", see [how it keeps them](#the-spaces).
- **SwiftTerm with Metal is the terminal engine.** Ghostty was compared with it and removed on
  20 December 2026, see [the reasons](#why-swiftterm).
- **Read-only is enforced by the type** `ObservedStream`, which has no way to send keys or a size.

## The core of Pavonis

Decided on 20 December 2026, after trying each case on core 0.1.23.

- **Shipped as released.** `scripts/bundle.sh` puts the signed `Herdr Core.app` of the pinned version in
  `Contents/Helpers`, and its licences in `Contents/Resources/Licenses`. It is for Apple silicon only.
- **Run from a copy**, in `~/Library/Application Support/Pavonis/Herdr Core/<version>`. A core whose file has moved
  keeps its programs but cannot start new ones, so it must not depend on where the app is. A version is never
  replaced or removed, as a running core may need it: each one leaves 7 MB.
- **Started when Pavonis opens and it is stopped**, also if it stops later. It belongs to launchd, not to Pavonis, so
  the programs go on when Pavonis quits or is replaced.
- **Environment.** Core reads the login shell by itself (`.zprofile`), not the files of interactive shells
  (`.zshrc`), where many people set `PATH`. Pavonis asks the user's shell for its `PATH` and Core adds the folders it
  lacks, after its own. Other variables set only in `.zshrc` are missing from a program started directly, not from a shell.
  Core keeps this environment until it stops.
- **A newer Pavonis brings a newer core:** it restarts the running one at once, with `server restart`. Programs do not
  notice: other processes hold them, and they keep their process and their screen. Other apps connected to this core
  have to connect again. If the restart fails, Pavonis goes on with the older core.
- **An older Pavonis finds a newer core:** it uses it as it is, since what a newer core saved may not suit an older one.
- **Only the session `pavonis` is started or restarted.** With `HC_SESSION`, Pavonis only connects.
- **A restart of the core** (`server restart`) ends no program: each keeps its process, and an open Pavonis connects
  again.
- **A restart of the Mac** ends the core and its programs. Nothing starts the core at login; Pavonis does when it opens.
  The spaces are kept, and each session is listed as ended (`stopped_by_restart`), ready to be started again. Measured
  by ending every process of the core at once, not by a real restart.
- **Shared with Herdr: Core's settings**, `~/.config/herdr-core/config.toml`, which every core reads, ours too. Nothing
  else: `scripts/standalone.sh` runs the demo on a home folder of its own and fails if Pavonis runs or opens anything
  that Herdr installs. Integration tests still need the `hc` command.

## The spaces

Decided on 20 December 2026, after trying it on core 0.1.23.

- **One document in the core**, `pavonis-spaces`: the id, the name and the folder of each space, in the order of the
  sidebar. Every window follows its changes, and it survives a restart of the app and of the core.
- **No write is lost.** Core refuses a write made from an old version. Pavonis then reads the new one and makes the same
  change to it: a change says "rename this space", never "here is the whole list".
- **A session says which space it is in**, with its label `pavonis.space`, the id of the space. So a list of sessions
  cannot be out of date, and a program can be started in its space in one step.
- **Deleting a space ends no program.** Its sessions go to "Hors espace", like those without the label.
- **One space is shown at a time.** A selector at the top of the sidebar changes it, with the mouse or the keyboard.
  Choosing a space shows its first session, to watch it, and never to type in it. A shown session is always in the
  space on screen: when it moves or its space is deleted, the sidebar follows it. With no session shown, the space
  stays until it is deleted, then the first one comes. "Hors espace" is a row of the selector, last, only while it has
  sessions.

## The sessions

Decided on 20 December 2026, after trying each case on core 0.1.23.

- **Started in the current space**: the one on screen, in its folder.
  A new terminal is the user's login shell (⌘T). A new agent is a command, Claude Code by default, split at spaces and
  started without a shell, so that Core says plainly when it is not found.
- **A new session opens to type in**, without "Écrire": the user has just started it.
- **Core finds the status of Claude Code by itself**, as for a session started by Herdr.
- **Environment.** A core started as Pavonis starts it (`server status`) gives its programs the variables of
  `.zprofile` and its PATH, not its own. So each program Pavonis starts gets every variable of a new terminal window,
  `.zshrc` included, except those of the shell and of its terminal (`PWD`, `SHLVL`, `TERM`...). Agents run without a
  shell and need them. The shell is asked once per launch of the app, from what macOS gives a terminal window, so
  nothing comes from the terminal that opened Pavonis.
- **A name given in Pavonis** is the label `pavonis.title`; it comes before the program's title. Empty, the title comes
  back.
- **Closing ends the program and removes the session.** Pavonis asks first unless the program says it is not working,
  or it is a shell with nothing running in it.
- **An ended session starts again** with the same command, folder, space and name, and the old one is removed.

## Status

- [x] Lot 0: access to the core
- [x] Lot 1: read a real terminal
- [ ] Lot 2: type in the terminal
- [ ] Lot 3: the Pavonis flow
- [ ] Lot 3b: a GitLab ticket next to its agent, read-only
- [ ] Lot 4: measure and decide

## What lots 0 and 1 found

- Events arrive on a channel of their own in framed mode, one JSON message per line, and that
  channel needs credit too: without it, updates stop for good after 256 KiB.
- A terminal must have the core's grid before it gets the first bytes. Ghostty resizes its parser
  on another thread, so output is held until the grids match.
- Another font size disturbs the screen, so after a window resize the session is opened again and
  the core repaints it.
- Without Xcode, SwiftUI's `@State` does not compile with the macOS 27 SDK (its macro plugin is
  missing), and there is no Instruments. Pavonis is built with Xcode since lot 3.

### What the tests check

Each integration test runs on a core of its own: spaces and sessions in the sidebar, first screen and
live output, 100 fast switches, a smaller window, a core that starts late or restarts. They use
SwiftTerm without Metal and no real window, so Metal, scrolling and the mouse are still checked by hand:
`Pavonis --select t7 --image out.png` saves a picture of one session.

The 49 integration tests run in parallel. On 21 December 2026, on a MacBook Pro M5 Pro with core 0.1.23, they passed ten
times in a row in 5.9 to 8.5 s, against 26 s before. They also passed 15 times with three whole suites at once, in 13
to 15 s. What a new test has to respect:

- **Never block the main actor.** Most tests share it, so one that waits for `hc` there stops all the others. That was
  the 26 s.
- **Wait with a clock that stops while the Mac sleeps** (`eventually`). With the other one, a Mac that fell asleep during
  the tests failed 27 of them on waking.
- **Wait until the program is ready before typing.** It prints `ready` once it has set its modes.
- **Two connections have no order between them.** Core may read the key typed last first.

### Measurements

18 December 2026, MacBook Pro M5 Pro, release build, one run per engine, core 0.1.23,
SwiftTerm 1.99.6, libghostty-spm 2.2.2026121401.

| | Target | SwiftTerm | SwiftTerm Metal | Ghostty |
|---|---|---|---|---|
| Session switch, p95 of 100 | < 50 ms | 24.6 ms | 15.8 ms | 27.1 ms |
| CPU at rest | < 0.5 % | 0.01 % | 0.02 % | 0.35 % |
| Memory of the app | < 100 MB | 55 MB | 70 MB | 178 MB |
| 60 small writes a second | | 15.3 % CPU | 8.6 % CPU | 8.1 % CPU |
| Throughput | | 201 MB/s | 282 MB/s | 254 MB/s |
| Switch p95, 31 sessions, 28 changing every second | < 50 ms | | 17.1 ms | 26.9 ms |
| CPU at rest, same 31 sessions | | | 2.7 % | 2.3 % |

A switch is timed until the engine has taken the first screen, not until the pixels are shown.
Lot 4 measures the rest, with three runs of each scenario.

### What typing in a real window showed

20 December 2026, commit cf13dca, core 0.1.23. A script sent real key, mouse and wheel events to a release
build, and read the result from the core and from pictures of the window.

| | SwiftTerm Metal | Ghostty |
|---|---|---|
| zsh: history, Ctrl+R, completion, a long line edited at both ends | works | works |
| A paste of several lines waits as one block, in zsh and in Claude Code | works | works |
| Copy: a word, a wrapped line, several lines, while output arrives | works | works |
| End of a drag | leaves out the letter under the pointer (#39) | works |
| `less`, `top`, `vim`: keys, wheel, click, drag, screen given back | works | works |
| Claude Code: prompt, dead keys, question answered with the arrows, Escape | works | works |
| Ctrl+C in Claude Code | works | first one lost after a selection, seen twice |
| Two clients in turn on one session, each at its own size | works | works |

- The other client was `hc attach` in 90 x 25, not the Herdr window, which only opens the user's own core.
- `top` stood in for `htop`, and the wheel was a mouse's, not a trackpad.
- The test app stayed in the background and was made to believe that it was active.
- Claude Code takes the mouse and copies by itself what is selected in it. Hold Shift to select with Pavonis.
- A watched session can be too small to read (#40).

### Why SwiftTerm

Both engines passed almost every try above, so the rest decided:

- **Speed and memory.** It switches sessions in 15.8 ms against 27.1 ms (p95), and the app takes 70 MB
  against 178 MB. The target is 100 MB.
- **Keys and answers are told apart.** Ghostty sends both the same way, so the mere answer of a terminal could
  pass for the user and take the size from another client.
- **No key is lost.** Ghostty lost a Return typed right after a dead key, and Ctrl+C after a selection in
  Claude Code.

Ghostty was better at one thing, the end of a drag. The throughput of both is far above what agents print.

## Lot 2: type in the terminal

- [x] Interactive mode on a test session chosen explicitly. Keys go to the active channel only;
      automatic replies use their own frame kind when the core supports it.
- [ ] Focus, resize, copy and paste, selection, French keyboard, dead keys, Option, Ctrl+C,
      multi-line paste. No shell shortcut is intercepted without an explicit choice.
- [x] Never send keys again after a disconnection.
- [x] Test zsh, a full-screen program and an agent, with Herdr open on the same session: the last
      active client decides the size.
- [x] Choose the engine and remove the other one.

**Done when** 100 fast switches between two test sessions send no key to the wrong one, and
closing then opening the app keeps the work running.

## Lot 3: the Pavonis flow

- [x] Space selector, closed and open: search, active agents, waiting answers, keyboard control.
- [ ] Agents and other sessions in two sections, in a stable order.
- [ ] Waiting, active, done, idle, error and no status are distinct. Silence is never read as waiting.
- [ ] No terminal, core unavailable and reconnecting states. Last valid selection restored per space.

**Done when** the demo works with the mouse, then with the keyboard.

## Lot 3b: a ticket next to its agent

- [ ] Open a GitLab ticket, read-only, beside the session that works on it. This is what Herdr does
      not do by itself, so it is shown before the final decision.

## Lot 4: measure and decide

Same Mac, screen, grid and font; one client at a time; each scenario three times.

| Scenario | Protocol | Measure |
|---|---|---|
| Rest | 1, 10, 30 silent sessions, 60 s | CPU, memory, wake-ups |
| Sustained output | one visible, then 9 and 29 hidden sessions writing | key latency, memory, dropped frames |
| Navigation | 100 switches, from click to first correct image | median, p95, wrong selections |
| Background | window hidden for 60 s | CPU, GPU, time to show again |
| Resilience | 10 disconnections, 10 restarts | state restored, leftover channels |

Targets besides those above: key to visible echo under 25 ms p95, and 8.33 ms per frame at 120 Hz
with no render loop at rest. A lost key, a wrong session or a program closed by accident blocks the
rest, whatever the speed.

## Later

Tickets in full, diffs, browser, quotas, tiled views, remote machines, distribution.
