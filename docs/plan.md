# Pavonis: the plan

What Pavonis is: [product.md](product.md). Why things are as they are: [decisions.md](decisions.md). The issues hold the
details; this page holds the state of each part.

## What works

| Part | Holds | How it was tried |
|---|---|---|
| Workspace | Real terminals, spaces, sessions, agents and their statuses, a core that Pavonis ships and starts | By hand and by tests on a real core, mostly with scripts in place of agents |
| GitLab tickets | List, board, page of a ticket, epics, an agent started from a ticket, changes sent when the user asks | On a fake server only |
| Code review | Files, changes, a guide, notes for the agent, merge requests and their merge | GitLab on a fake server only, guides and notes with scripts in place of agents |
| Cloud agents | Agents started with GitLab labels, and those of Cursor | On fake servers only: no real bot nor key of Cursor |
| Oversight | Activity of every space, inbox, search, quotas, and a session read as a conversation | Real programs on made-up models, and a fake GitLab |
| Sharing | A disk image, and updates from the app | `scripts/updates.sh`, on one Mac and a local server |

## What is left

- **English.** The main window, the menus, the settings of the look and the first launch have it, behind `--language en`. The pages of GitLab, the
  code review, the cloud agents and the conversations wait: `scripts/untranslated.txt` counts what is still only in French.
- **The memory** while the terminal draws is over 100 MB. See [the figures](measurements.md#a-click-after-the-early-request).
- **A certificate of Apple.** Without it, macOS asks for a confirmation in its settings at the first opening of a download.
- **A try on a real GitLab project**, with real bots and a real key of Cursor.
- **Checks by hand**: the mouse in the folder picker and the space menus, full screen, the shortcuts on a physical AZERTY keyboard, a
  physical trackpad, the icons in the Finder and the Dock, and a restart of the Mac.

## Speed and memory

The measures follow this protocol.

Same Mac, screen, grid and font; one client at a time; each scenario three times.

| Scenario | Protocol | Measure |
|---|---|---|
| Rest | 1, 10, 30 silent sessions, 60 s | CPU, memory, wake-ups |
| Sustained output | one visible, then 9 and 29 hidden sessions writing | key latency, memory, dropped frames |
| Navigation | 100 switches, from click to first correct image | median, p95, wrong selections |
| Background | window hidden for 60 s | CPU, GPU, time to show again |
| Resilience (`scripts/losses.py`) | 10 disconnections, 10 restarts | state restored, leftover channels |

Targets besides those above: key to visible echo under 25 ms p95, and 8.33 ms per frame at 120 Hz
with no render loop at rest. A lost key, a wrong session or a program closed by accident blocks the
rest, whatever the speed.

The three runs of 28 December 2026, by `scripts/performance.py`. [All the figures](measurements.md#the-performance-scenarios) say how they were taken.
The times of a click stop at an empty frame, about 10 ms too early. [The later ones](measurements.md#a-click-after-the-early-request) replace them: a p95
of 22 to 46 ms.

| Scenario | Measure | Target | Run 1 | Run 2 | Run 3 |
|---|---|---|---|---|---|
| Rest, 1 session | CPU | < 0.5 % | 0.50 % | 0.43 % | 0.42 % |
| Rest, 1 session | Memory | < 100 MB | 156 MB | 157 MB | 156 MB |
| Rest, 1 session | Wake-ups |  | 37.1/s | 36.3/s | 36.3/s |
| Rest, 10 sessions | CPU | < 0.5 % | 0.49 % | 0.44 % | 0.45 % |
| Rest, 10 sessions | Memory | < 100 MB | 161 MB | 161 MB | 161 MB |
| Rest, 10 sessions | Wake-ups |  | 36.9/s | 35.7/s | 36.6/s |
| Rest, 30 sessions | CPU | < 0.5 % | 0.48 % | 0.42 % | 0.44 % |
| Rest, 30 sessions | Memory | < 100 MB | 166 MB | 165 MB | 165 MB |
| Rest, 30 sessions | Wake-ups |  | 36.4/s | 36.3/s | 36.2/s |
| Output, the shown session | Key to its frame, p95, at most | < 25 ms | 20.0 ms | 19.5 ms | 20.4 ms |
| Output, the shown session | Memory | < 100 MB | 169 MB | 169 MB | 169 MB |
| Output, the shown session | Dropped frames |  | 1.67 % | 1.30 % | 0.44 % |
| Output, and 9 hidden ones | Key to its frame, p95, at most | < 25 ms | 23.3 ms | 21.8 ms | 21.7 ms |
| Output, and 9 hidden ones | Memory | < 100 MB | 175 MB | 174 MB | 174 MB |
| Output, and 9 hidden ones | Dropped frames |  | 0.86 % | 1.22 % | 1.01 % |
| Output, and 29 hidden ones | Key to its frame, p95, at most | < 25 ms | 25.7 ms | 20.8 ms | 20.6 ms |
| Output, and 29 hidden ones | Memory | < 100 MB | 178 MB | 177 MB | 179 MB |
| Output, and 29 hidden ones | Dropped frames |  | 1.60 % | 1.30 % | 1.56 % |
| Navigation, 30 sessions | Click to its frame, median |  | 49.3 ms | 49.3 ms | 49.3 ms |
| Navigation, 30 sessions | Click to its frame, p95 | < 50 ms | 55.5 ms | 55.1 ms | 55.4 ms |
| Navigation, 30 sessions | Wrong selections of 100 | 0 | 0 | 0 | 0 |
| Hidden, 30 silent sessions | CPU | < 0.5 % | 0.03 % | 0.03 % | 0.03 % |
| Hidden, 30 silent sessions | GPU |  | 0.00 % | 0.00 % | 0.00 % |
| Hidden, 30 silent sessions | Until its first new frame |  | 50 ms | 63 ms | 68 ms |
| Hidden, 30 sessions write | CPU |  | 1.37 % | 1.39 % | 1.34 % |
| Hidden, 30 sessions write | GPU |  | 0.00 % | 0.00 % | 0.00 % |
| Hidden, 30 sessions write | Until its first new frame |  | 57 ms | 66 ms | 57 ms |

## What a ticket holds

Goal, board, what is included and what is not, steps, what happens when it goes wrong, when it is done, how to prove it,
rules, and what it comes after. It fits in one session. The tickets of milestones 3 and 5 are short until the previous
milestone has been used.
