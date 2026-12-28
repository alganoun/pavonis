# Measurements

The protocol of the next ones is in [plan.md](plan.md#6--solid-and-shareable).

## Speed and memory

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
#20 and #21 measure the rest, with three runs of each scenario.

## Search

24 December 2026, MacBook with an M5 Pro, macOS 27.3, release build, on a core of its own: 30 sessions, 3 spaces, 1,000 tickets, a folder of
10,004 files, no token of GitLab. `Pavonis --select <address> --search rembours` opens the search, types the word and removes it, 20 times.
Ten runs, seven of them with the shorter `rem`.

| | Median of a run | Slowest | Target |
|---|---|---|---|
| The first letter after each opening | 26.0 to 35.5 ms | 38.9 ms | < 50 ms |
| The other letters | 13.5 to 19.5 ms | 37.9 ms | < 50 ms |
| The very first letter since Pavonis opened (#142), once for each run | 42.0 ms over the runs | 46.4 ms | < 50 ms |

The time goes from the key event to the moment when the window has drawn the results, not until the pixels show them.

The very first letter was measured again for #142 on 25 December, on the same Mac, on battery and with the display on. Ten launches of each
build, in turn:

| | Median | Range | Launches over 50 ms |
|---|---|---|---|
| Before | 47.2 ms | 28.0 to 58.6 ms | 4 of 10 |
| After | 42.0 ms | 27.5 to 46.4 ms | 0 of 10 |

The stacks of the main thread during that letter show two things that macOS loads once: its spelling, about 7 ms, and the first `Canvas`, the
status of a ticket, which waited 2 to 11 ms for the graphics card. Both are now loaded as the panel opens. Each one alone was not enough: two
launches of eight stayed over 50 ms with either, measured with the display off. The first opening takes about 10 ms more, 37 ms in place of
27, and the keys typed meanwhile wait for the field. What is left is SwiftUI making and drawing the rows, so the margin is thin: a slower or
busier Mac can go over 50 ms. A letter typed before the panel is drawn was not timed.

## Losing the core 20 times

28 December 2026, MacBook Pro M5 Pro, macOS 27.3, release build, core 0.1.23, on a core and a home folder of its own.
`scripts/losses.py` opens the real window through a relay, which cuts the connection, counts the channels and reads every key. The session
shown writes 20 lines a second, and is open to type in. Three full runs of about 41 s, which ended the same way.

| Rounds | What happens | The window afterwards |
|---|---|---|
| 1 to 10 | the connection is cut | types again in the same program |
| 11 to 15 | `server restart` | types again in the same program |
| 16 to 20 | `server stop`, then `server start` | watches the shell that took its place, without typing |

After each of the 20 rounds: the same session, the same rows in each space, the same sessions ended as in the core, one connection and three
channels (the events, the screen, the keys), and as many sockets as at the start. A letter typed during each loss never reached the relay, then or
later. The one typed after each return did, which proves that the relay sees keys.

| Allocated memory | Before | After | Growth in the other runs |
|---|---|---|---|
| Rounds 1 and 15 | 26.40 MB | 26.28 MB | -0.04 and 0.00 MB |
| Rounds 16 and 20 | 26.29 MB | 26.55 MB | 0.18 and 0.12 MB |
| Rounds 1 and 60, in one run of 60 cuts | 26.08 MB | 26.37 MB | |

The connection, the terminal and the four rows are there once each time, never twice. The memory that Activity Monitor shows says less: it was
between 162 and 187 MB, fell to 56 MB for a while and came back. Over 60 cuts it did not go on growing: 173 MB after the first and 175 MB after
the last. What fills it was not looked at.

The check was tried on a Pavonis broken on purpose. It failed for a channel left open, for old terminals kept in memory, and for a key kept
during the loss and sent afterwards. The rows are those that the window is given to draw, and one picture was looked at after the last round.
A Mac that sleeps, and more than four sessions, were not tried.

## Following cloud agents

23 December 2026, MacBook Pro M5 Pro, release build, one run of each, one repository with three agents on a fake GitLab, no
session open. The processor time is the one of `ps`, before and after.

| Window | Time | Polls | Processor time | CPU |
|---|---|---|---|---|
| Minimized | 390 s | 1, of 7 requests | 0.04 s | 0.01 % |
| Seen | 420 s | 6, of 4 requests | 0.10 s | 0.02 % |

The target is 0.5 %. macOS may delay a poll by a tenth of its interval to group it with other work, and did.

## From a key to its echo, beside a ticket

22 December 2026, MacBook with an M5 Pro, macOS 27.3, release build, SwiftTerm Metal, on a core and a fake GitLab of its own.
`Pavonis --select <address> --echo 200` types 200 letters in a session that sends each one back. Six runs of each, in turn.

| | Median of a run | p95 of a run | Slowest letter |
|---|---|---|---|
| Ticket hidden, GitLab answers | 1.39 to 1.67 ms | 1.72 to 1.95 ms | 18.0 ms |
| Ticket shown, GitLab answers | 1.39 to 1.66 ms | 1.67 to 2.02 ms | 17.9 ms |
| Ticket shown, GitLab takes the request and never answers | 1.39 to 1.66 ms | 1.71 to 1.88 ms | 17.9 ms |

GitLab was still being read at the end of each run of the last line. The time stops when the terminal has the letter, not when
the pixels show it, and includes the pause between two looks at the terminal, of 0.1 ms or more. A few letters of each run take
10 to 18 ms, with the ticket or without.

## Grid of the terminal

21 December 2026, SwiftTerm Metal, Retina screen, 13 points, in a window of 1160 x 740 with its sidebar.

| | Cell | Grid |
|---|---|---|
| SF Mono, 10 around the text | 8 x 16 | 109 x 38 (worked out) |
| JetBrains Mono, 21 on the sides, 20 above and 10 below | 8 x 18 | 106 x 34 (read from the core) |

The smallest window, 760 x 440, has 56 columns with its sidebar and 89 without (worked out).

## Typing in a real window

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
