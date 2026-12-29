# Measurements

The protocol of the next ones is in [plan.md](plan.md#speed-and-memory).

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
The [performance scenarios](#the-performance-scenarios) measure more, with three runs of each.

## The performance scenarios

28 December 2026, MacBook Pro M5 Pro on mains power, macOS 27.3, release build of 51e22e8, core 0.1.23, SwiftTerm 1.99.6, 120 Hz. The window is
1180 x 760, with a grid of 109 x 35 to type in and of 200 x 120 to watch. `scripts/performance.py` runs the nine scenarios in turn, three times,
in about 30 minutes, on a core and settings of its own. It writes this table, each run and a picture of it in `build/performance/`.

| Scenario | Measure | Target | Run 1 | Run 2 | Run 3 |
|---|---|---|---|---|---|
| Rest, 1 session | CPU | < 0.5 % | 0.50 % | 0.43 % | 0.42 % |
|  | Memory | < 100 MB | 156 MB | 157 MB | 156 MB |
|  | Wake-ups |  | 37.1/s | 36.3/s | 36.3/s |
|  | Frames drawn |  | 1.43/s | 1.43/s | 1.42/s |
| Rest, 10 sessions | CPU | < 0.5 % | 0.49 % | 0.44 % | 0.45 % |
|  | Memory | < 100 MB | 161 MB | 161 MB | 161 MB |
|  | Wake-ups |  | 36.9/s | 35.7/s | 36.6/s |
|  | Frames drawn |  | 1.43/s | 1.42/s | 1.43/s |
| Rest, 30 sessions | CPU | < 0.5 % | 0.48 % | 0.42 % | 0.44 % |
|  | Memory | < 100 MB | 166 MB | 165 MB | 165 MB |
|  | Wake-ups |  | 36.4/s | 36.3/s | 36.2/s |
|  | Frames drawn |  | 1.42/s | 1.42/s | 1.43/s |
| Output, the shown session | Key to its echo in the terminal, p95 |  | 3.5 ms | 3.1 ms | 4.0 ms |
|  | Key to a frame sure to show it, median |  | 16.6 ms | 15.1 ms | 16.4 ms |
|  | Key to a frame sure to show it, p95 | < 25 ms | 20.0 ms | 19.5 ms | 20.4 ms |
|  | Key to a frame sure to show it, slowest |  | 29.4 ms | 28.6 ms | 28.0 ms |
|  | Dropped frames |  | 1.67 % | 1.30 % | 0.44 % |
|  | Between two frames, p95 |  | 8.97 ms | 8.97 ms | 9.13 ms |
|  | Between two frames, longest |  | 26.5 ms | 25.8 ms | 23.7 ms |
|  | CPU |  | 22.66 % | 21.81 % | 20.34 % |
|  | Memory | < 100 MB | 169 MB | 169 MB | 169 MB |
|  | Wake-ups |  | 242.9/s | 243.5/s | 247.8/s |
| Output, and 9 hidden ones | Key to its echo in the terminal, p95 |  | 5.0 ms | 4.1 ms | 4.2 ms |
|  | Key to a frame sure to show it, median |  | 16.6 ms | 16.3 ms | 16.1 ms |
|  | Key to a frame sure to show it, p95 | < 25 ms | 23.3 ms | 21.8 ms | 21.7 ms |
|  | Key to a frame sure to show it, slowest |  | 32.3 ms | 37.1 ms | 29.8 ms |
|  | Dropped frames |  | 0.86 % | 1.22 % | 1.01 % |
|  | Between two frames, p95 |  | 9.06 ms | 9.08 ms | 9.03 ms |
|  | Between two frames, longest |  | 25.1 ms | 26.8 ms | 26.4 ms |
|  | CPU |  | 19.28 % | 21.89 % | 22.68 % |
|  | Memory | < 100 MB | 175 MB | 174 MB | 174 MB |
|  | Wake-ups |  | 242.2/s | 244.1/s | 243.4/s |
| Output, and 29 hidden ones | Key to its echo in the terminal, p95 |  | 4.8 ms | 4.3 ms | 4.2 ms |
|  | Key to a frame sure to show it, median |  | 16.8 ms | 16.6 ms | 16.7 ms |
|  | Key to a frame sure to show it, p95 | < 25 ms | 25.7 ms | 20.8 ms | 20.6 ms |
|  | Key to a frame sure to show it, slowest |  | 28.3 ms | 29.4 ms | 29.4 ms |
|  | Dropped frames |  | 1.60 % | 1.30 % | 1.56 % |
|  | Between two frames, p95 |  | 8.93 ms | 8.97 ms | 8.98 ms |
|  | Between two frames, longest |  | 25.5 ms | 26.6 ms | 26.2 ms |
|  | CPU |  | 23.49 % | 23.23 % | 23.37 % |
|  | Memory | < 100 MB | 178 MB | 177 MB | 179 MB |
|  | Wake-ups |  | 243.4/s | 244.6/s | 243.5/s |
| Navigation, 30 sessions | Click to its text in the terminal, p95 |  | 50.6 ms | 50.6 ms | 51.1 ms |
|  | Click to its frame, median |  | 49.3 ms | 49.3 ms | 49.3 ms |
|  | Click to its frame, p95 | < 50 ms | 55.5 ms | 55.1 ms | 55.4 ms |
|  | Click to its frame, slowest |  | 61.6 ms | 56.2 ms | 57.7 ms |
|  | Wrong selections of 100 | 0 | 0 | 0 | 0 |
|  | Memory | < 100 MB | 195 MB | 196 MB | 197 MB |
| Hidden window, 30 silent sessions | CPU | < 0.5 % | 0.03 % | 0.03 % | 0.03 % |
|  | Memory | < 100 MB | 71 MB | 72 MB | 71 MB |
|  | GPU |  | 0.00 % | 0.00 % | 0.00 % |
|  | Frames drawn while hidden | 0 | 0 | 0 | 0 |
|  | Until it is in sight again |  | 46 ms | 55 ms | 60 ms |
|  | Until its first new frame |  | 50 ms | 63 ms | 68 ms |
| Hidden window, 30 sessions write | CPU |  | 1.37 % | 1.39 % | 1.34 % |
|  | Memory | < 100 MB | 84 MB | 83 MB | 83 MB |
|  | GPU |  | 0.00 % | 0.00 % | 0.00 % |
|  | Frames drawn while hidden | 0 | 0 | 0 | 0 |
|  | Until it is in sight again |  | 50 ms | 56 ms | 51 ms |
|  | Until its first new frame |  | 57 ms | 66 ms | 57 ms |

How to read them:

- **CPU at rest** is at its limit: the run shown as 0.50 % is 0.503 %, just over the target, and the eight others are under it.
- **Rest** is a session open to type in, in a window that believes it is active, so its cursor blinks: that is all the 1.4 frames a second. In one
  run of 25 s with a window that was not active, there was no frame, 0.03 % of CPU, 0.5 wake-ups a second and 53 MB.
- **Memory** goes over its target as soon as the terminal draws. In one run at 156 MB, `footprint` gave 90 MB to the graphics card. macOS takes
  them back when nothing is drawn: the hidden window has 71 MB.
- **Output** is about 180 lines a second in the shown session, and at most 60 in each hidden one. A frame counts as dropped when a refresh of the
  display has none. A few may come from the program, which can be late for a refresh.
- **A key** is timed to the second frame that the graphics card ends after the echo came, since the first may have been started before. So it is up to
  one refresh too long, and the run at 25.7 ms does not prove a miss. The display then shows the frame at its next refresh, which is not counted.
- **A click** is timed to the first frame that ends after the terminal has the screen. It was found later that this frame is empty, and that the session comes
  about 10 ms later: [its figures](#from-a-key-or-a-click-to-the-frame-that-shows-it) replace these. The older
  `--switch-with` starts later, once the session is asked for, and stops earlier, once the terminal has the screen. On this build it gives 24.4 to
  24.7 ms (p95 of three runs), against 15.8 ms on 18 December. Neither that growth nor the rest of the 55 ms was explained. In a profile, the main
  thread worked for about 14 ms of each click and waited for the rest.
- **The hidden window** draws nothing. With 30 sessions that write, it still reads the one that was shown, which is the 1.4 % of CPU.

The load of the Mac was between 1.9 and 6.4 during the runs, as other programs were open. Not measured: the memory and the CPU of the core, a real
trackpad, battery power, another display, and what the graphics card does for the window outside Pavonis.

## From a key or a click to the frame that shows it

28 December 2026, MacBook Pro M5 Pro on battery, macOS 27.3, release build of a7595e0, core 0.1.23, SwiftTerm 1.99.6, 120 Hz.
`scripts/latency.py --runs 5 --control`. Each run types 200 keys in a session that only answers them, then clicks 100 times among 30 silent sessions.

| Wait | Measure | Target | Run 1 | Run 2 | Run 3 | Run 4 | Run 5 |
|---|---|---|---|---|---|---|---|
| **Key to its echo** | median |  | 8.0 ms | 7.3 ms | 7.3 ms | 7.5 ms | 6.7 ms |
|  | p95 | < 25 ms | 11.7 ms | 11.3 ms | 11.4 ms | 11.1 ms | 10.9 ms |
| Key to the core | median |  | 0.5 ms | 0.5 ms | 0.5 ms | 0.5 ms | 0.4 ms |
|  | p95 |  | 0.6 ms | 0.6 ms | 0.6 ms | 0.6 ms | 0.6 ms |
| Core and program | median |  | 0.4 ms | 0.4 ms | 0.4 ms | 0.4 ms | 0.3 ms |
|  | p95 |  | 0.6 ms | 0.6 ms | 0.5 ms | 0.5 ms | 0.5 ms |
| Until the terminal takes it | median |  | 0.0 ms | 0.0 ms | 0.0 ms | 0.0 ms | 0.0 ms |
|  | p95 |  | 0.1 ms | 0.1 ms | 0.1 ms | 0.1 ms | 0.0 ms |
| Decoding | median |  | 0.1 ms | 0.1 ms | 0.1 ms | 0.1 ms | 0.0 ms |
|  | p95 |  | 0.1 ms | 0.1 ms | 0.1 ms | 0.1 ms | 0.1 ms |
| Until a frame starts | median |  | 4.5 ms | 4.0 ms | 4.1 ms | 4.1 ms | 4.0 ms |
|  | p95 |  | 8.0 ms | 8.1 ms | 8.1 ms | 8.0 ms | 7.9 ms |
| Drawing it | median |  | 2.5 ms | 2.3 ms | 2.3 ms | 2.2 ms | 1.9 ms |
|  | p95 |  | 3.2 ms | 2.7 ms | 2.7 ms | 2.8 ms | 2.7 ms |
| **Click to its session** | median |  | 54.8 ms | 60.0 ms | 50.1 ms | 51.0 ms | 36.2 ms |
|  | p95 | < 50 ms | 62.7 ms | 68.3 ms | 67.2 ms | 69.8 ms | 66.8 ms |
| Click to the selection | median |  | 2.3 ms | 2.4 ms | 1.8 ms | 2.1 ms | 1.2 ms |
|  | p95 |  | 4.1 ms | 3.7 ms | 3.2 ms | 3.8 ms | 3.9 ms |
| Until the first bytes | median |  | 35.8 ms | 37.0 ms | 30.2 ms | 33.6 ms | 17.9 ms |
|  | p95 |  | 38.8 ms | 41.5 ms | 40.4 ms | 42.6 ms | 40.7 ms |
| Until the terminal takes them | median |  | 1.2 ms | 1.5 ms | 1.3 ms | 1.1 ms | 0.9 ms |
|  | p95 |  | 2.0 ms | 2.1 ms | 1.9 ms | 1.9 ms | 1.9 ms |
| Decoding | median |  | 0.1 ms | 0.1 ms | 0.0 ms | 0.0 ms | 0.0 ms |
|  | p95 |  | 0.1 ms | 0.1 ms | 0.1 ms | 0.1 ms | 0.1 ms |
| Until a frame starts | median |  | 2.9 ms | 2.6 ms | 2.2 ms | 3.0 ms | 2.6 ms |
|  | p95 |  | 6.5 ms | 10.5 ms | 6.3 ms | 9.4 ms | 10.2 ms |
| Drawing it | median |  | 14.1 ms | 17.1 ms | 16.0 ms | 16.0 ms | 14.6 ms |
|  | p95 |  | 16.6 ms | 21.2 ms | 21.2 ms | 21.6 ms | 20.5 ms |

How to read them:

- **A key** is under its target in each run. Most of the time is spent waiting for the next refresh of the display.
- **A click** is over its target in each run, which [was fixed later](#a-click-after-the-early-request). The first bytes take the most: that step has the new view, its Metal layer and the answer of the core,
  which were not told apart. Then the terminal draws once while it is empty, the frame with the text is refused while the graphics card has that one, and it
  waits for a later refresh.
- **The median of a click moves** from 36 to 60 ms between runs. This was not explained.
- **The end** is when the graphics card has ended the frame. The display shows it at its next refresh, which is not counted.
- `scripts/performance.py` uses a clock in the window, without Instruments. For a key it gives about 13 ms at the median and 18 ms at p95, as it takes a
  frame that is sure to show the echo, often one too late.

Do the measures change the results?

- **Instruments**, by the clock of the window, median and range of the five runs:

  | Clock of the window | With Instruments | Without |
  |---|---|---|
  | Key to its echo, median | 12.3 ms (11.3 to 13.5) | 13.1 ms (10.6 to 13.3) |
  | Key to its echo, p95 | 17.7 ms (17.2 to 18.0) | 17.8 ms (16.9 to 17.9) |
  | Click to its session, median | 51.0 ms (36.2 to 60.0) | 45.1 ms (31.1 to 59.4) |
  | Click to its session, p95 | 67.2 ms (62.7 to 69.8) | 60.2 ms (47.4 to 67.2) |

  Nothing for a key. For a click the runs differ more between them than the two sides do, so a few milliseconds cannot be ruled out.
- **The signposts**, against the app of `main` without them, six runs of each in turn, without Instruments and with the clock of the performance scenarios:

  | | Without signposts | With |
  |---|---|---|
  | Key while the session writes, median | 15.0 ms (14.2 to 15.5) | 15.3 ms (13.9 to 15.9) |
  | Key while the session writes, p95 | 19.7 ms (18.6 to 20.3) | 19.2 ms (18.0 to 20.6) |
  | Click, median | 47.7 ms (46.5 to 51.3) | 47.9 ms (28.1 to 51.0) |
  | Click, p95 | 55.8 ms (54.1 to 65.4) | 54.2 ms (44.9 to 67.7) |

  No difference that can be seen. One signpost takes about 0.3 µs.

**One key was lost**, in about 10,000 typed for this ticket. The window got it, and it never left for the core. The recording does not say why. The window was
not the active app, and other windows were opening over it. The check now says who had the keys when it happens. It did not happen again.

## A click after the early request

29 December 2026, MacBook Pro M5 Pro on mains, macOS 27.3, release build, core 0.1.23, SwiftTerm 1.99.6, 120 Hz.
`scripts/latency.py --runs 5 --control`, 100 clicks among 30 silent sessions in each run, 0 wrong sessions of 1,000 with the control runs.

| Wait | Measure | Target | Run 1 | Run 2 | Run 3 | Run 4 | Run 5 |
|---|---|---|---|---|---|---|---|
| **Key to its echo** | median |  | 7.4 ms | 6.6 ms | 7.4 ms | 7.1 ms | 7.9 ms |
|  | p95 | < 25 ms | 11.5 ms | 11.1 ms | 11.3 ms | 10.9 ms | 11.4 ms |
| **Click to its session** | median |  | 42.0 ms | 19.5 ms | 27.3 ms | 21.9 ms | 30.2 ms |
|  | p95 | < 50 ms | 46.4 ms | 22.2 ms | 31.7 ms | 26.7 ms | 33.7 ms |
| Click to the selection | median |  | 2.4 ms | 0.8 ms | 1.3 ms | 1.2 ms | 1.5 ms |
|  | p95 |  | 4.2 ms | 3.1 ms | 2.9 ms | 2.9 ms | 3.2 ms |
| Until the first bytes | median |  | 1.6 ms | 0.6 ms | 1.0 ms | 0.8 ms | 1.1 ms |
|  | p95 |  | 1.8 ms | 0.7 ms | 1.3 ms | 1.2 ms | 1.3 ms |
| Until the terminal takes them | median |  | 4.7 ms | 1.4 ms | 2.3 ms | 2.5 ms | 2.5 ms |
|  | p95 |  | 5.0 ms | 1.7 ms | 3.2 ms | 3.2 ms | 3.6 ms |
| Decoding | median |  | 0.1 ms | 0.0 ms | 0.1 ms | 0.1 ms | 0.1 ms |
|  | p95 |  | 0.1 ms | 0.0 ms | 0.1 ms | 0.1 ms | 0.1 ms |
| Until a frame starts | median |  | 0.0 ms | 0.0 ms | 0.0 ms | 0.0 ms | 0.0 ms |
|  | p95 |  | 0.0 ms | 0.0 ms | 0.0 ms | 0.0 ms | 0.0 ms |
| Drawing it | median |  | 12.9 ms | 4.9 ms | 8.2 ms | 6.8 ms | 8.8 ms |
|  | p95 |  | 14.6 ms | 5.4 ms | 9.4 ms | 8.3 ms | 9.5 ms |
| Until the window has it | median |  | 20.0 ms | 11.4 ms | 14.5 ms | 10.2 ms | 16.1 ms |
|  | p95 |  | 22.4 ms | 12.9 ms | 16.5 ms | 14.6 ms | 17.2 ms |

**Where the time went.** The core answers in 0.6 ms (p95 of 100, asked over its socket without a window). But the request waited for the main thread,
which first computes the layout of the window: it left about 24 ms after the click. By then the display clock of the new terminal had started an empty
frame, and the one with the text had to wait for it. Now the request leaves at once from another thread, the answer comes while the terminal is made, and
the terminal draws it before the window computes its layout.

How to read them:

- **The end is a later one than before**: also when the window has taken in the new terminal, by the first tick of its display clock, which is up to one
  refresh too late. A frame that the graphics card has ended is not on screen before that.
- **Against the build before**, one run of each in turn, three times, both with this end: p95 of 62.5, 65.1 and 58.6 ms before, 45.0, 40.1 and 34.4 ms after.
- **On the pixels**, by pictures of the window taken without a pause during each click, about 8 ms each: with the early request, p95 went from 62 to 65 ms
  down to 50 to 53 ms, in three runs of each. These pictures slow the Mac and end late, so only the difference counts. The terminal was seen empty in 21 to
  29 pictures of a run, and never once it also drew early.
- **The runs still differ**, from 22 to 46 ms. Every step on the main thread is up to three times slower in the slow ones, also those that did not change,
  so it is the speed that macOS gives to the app. This was not looked into. What is left is work of the main thread: the list, SwiftUI, the layout.
- **`scripts/performance.py`** still gives a p95 of 56 to 66 ms. Its clock waits for a frame that starts after the window is ready, and the first one,
  which already has the text, comes before. Use `scripts/latency.py` for a click.

**Memory**, three runs of each build in turn, by `scripts/performance.py`:

| | Before | After |
|---|---|---|
| Rest, 1 session | 157 MB | 159 MB |
| Output, the shown session | 169 to 170 MB | 170 to 171 MB |
| Navigation, 30 sessions | 197 to 198 MB | 225 to 256 MB |

A terminal keeps up to three images. In the navigation, a grid of 200 x 120 that is larger than the window makes each one 32 MB. Before, the first image was
the small empty one. Now all have the full size, and a third one is often there when the memory is read.

The target of 100 MB is not met. The hidden window has 71 MB, and two images of that size take 63 MB more, so that grid cannot fit. Two images in place of
three were tried: 7 MB less while a session writes, nothing at rest nor in the navigation, and the median of a key about 1 ms longer. It was not kept.

## Search

24 December 2026, MacBook with an M5 Pro, macOS 27.3, release build, on a core of its own: 30 sessions, 3 spaces, 1,000 tickets, a folder of
10,004 files, no token of GitLab. `Pavonis --select <address> --search rembours` opens the search, types the word and removes it, 20 times.
Ten runs, seven of them with the shorter `rem`.

| | Median of a run | Slowest | Target |
|---|---|---|---|
| The first letter after each opening | 26.0 to 35.5 ms | 38.9 ms | < 50 ms |
| The other letters | 13.5 to 19.5 ms | 37.9 ms | < 50 ms |
| The very first letter since Pavonis opened, once for each run | 42.0 ms over the runs | 46.4 ms | < 50 ms |

The time goes from the key event to the moment when the window has drawn the results, not until the pixels show them.

The very first letter was measured again on 25 December, on the same Mac, on battery and with the display on. Ten launches of each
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
| End of a drag | leaves out the letter under the pointer | works |
| `less`, `top`, `vim`: keys, wheel, click, drag, screen given back | works | works |
| Claude Code: prompt, dead keys, question answered with the arrows, Escape | works | works |
| Ctrl+C in Claude Code | works | first one lost after a selection, seen twice |
| Two clients in turn on one session, each at its own size | works | works |

- The other client was `hc attach` in 90 x 25, not the Herdr window, which only opens the user's own core.
- `top` stood in for `htop`, and the wheel was a mouse's, not a trackpad.
- The test app stayed in the background and was made to believe that it was active.
- Claude Code takes the mouse and copies by itself what is selected in it. Hold Shift to select with Pavonis.
- A watched session can be too small to read.
