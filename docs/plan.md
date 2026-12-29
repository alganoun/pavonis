# Pavonis: the plan

What Pavonis is: [product.md](product.md). Why things are as they are: [decisions.md](decisions.md). The tickets hold the
details; this page holds the order.

**A milestone ends the same way each time:** the app is installed with `scripts/install.sh`, pictures of the real window are
put beside the boards, and the user tries it. Their remarks come before the next milestone.

## Done

Reading and typing in a real terminal (#1 to #9, #39, #43, #45), the standalone app with its own core, spaces and
sessions (#50 to #52), reliable tests (#56, #155), colors, icons and app icon (#11), the space selector (#12), the agent and
terminal sections (#13), the statuses in words and shape (#14), the sidebar rows of the mockup (#61), the header and
footer of a session (#62), the first launch (#64), a lost connection shown as such (#15), the last session of each
space (#16), the fonts and spacing of the boards (#63), large grids that stay readable (#40), the whole demo with the
keyboard (#17), and a standalone check that leaves the user's settings alone (#103). See the workspace checks below (#53).

GitLab projects with an offline cache (#65), their tickets as a list (#66) and as a board (#67), a
page for each ticket (#68), the epics or milestones with their progress (#69), the ticket of each session (#18), also beside
its terminal (#19), an agent started from a ticket in a git worktree of its own (#70), and changes sent to GitLab when the user
asks (#71). These were tried on a fake server only.

The files of a session's folder, with their colors and what git says of them (#72), and what its branch changes, file by file,
commit by commit or all at once (#73), with what is read and what is left (#74), and a guide of each file
written by an agent when the user asks (#75), and notes on lines, given to the agent of the session as one message (#76), and the
merge requests with their pipeline, approvals and files (#77), and their merge once the user has confirmed it (#78), both
tried on a fake server only. No real agent
has written a guide or read a note yet: they were tried on a fake model and on scripts.

The model of cloud agents and the protocol of their providers (#26), the agents started with GitLab labels, which
`pavonis-probe --cloud` lists (#27), and their rows in the sidebar, updated by themselves (#28). Then these rows as
on the boards, and the page of each agent, with its last comment, links, history and labels (#29). Then starting an agent
from a ticket and answering it (#30), and the same for Cursor, with the user's key (#31), the settings of all this in the
window (#79), and what to do when something is wrong (#80). #27 to #31, #79 and #80 were tried on fake servers
only: no real GitLab, bot, agent or Cursor key.

The activity of every space (#81), tried with scripts in place of agents: which question a real one gives was not looked at.

The inbox of the GitLab project of a space (#82), tried on a fake server only: which to-dos a real project gives, and how many, was not
looked at.

The search over the sessions, the spaces, the tickets and the files (#83), [measured](measurements.md#search) with made-up tickets.

The quota of Claude and Codex at the bottom of the sidebar (#84). The figures of Claude were those of `/usage` at the same moment. A
real Codex answered too, with nothing used yet.

The look of Pavonis (#85): the accent, the fonts, the size of the terminal, the width of the sidebar, the name of the program and the idle
sub-agents. Tried with scripts in place of agents.

The study of a conversation view (#86): [yes, beside the terminal](decisions.md#the-conversation-of-an-agent), Claude Code first. Tried outside the
app, with real programs and made-up models.

A Claude Code session read as a conversation (#146), tried with the real program, on a made-up model and on a small real one. The user has yet to say
if they read this way.

Answering Claude Code, writing to it and stopping it from its conversation (#147), tried with the real program on a made-up model. The user
has yet to try it with a real one.

Codex and OpenCode [read in the same page](decisions.md#codex-and-opencode) (#148), tried with the real programs on a made-up model. The user has yet to try them
with a real one.

Review notes are never sent with a half-typed text, nor to an agent that waits (#159), for Claude Code, Codex and OpenCode. Tried with scripts in
place of the agents.

Three states that the window showed wrong (#160): the line of GitLab after a token is added elsewhere, the statuses while the core is
stopped, and the project when only a list of the inbox fails. Tried with scripts in place of agents and on a fake server.

A disk image and updates from the app (#164), [decided so](decisions.md#updates). Tried by `scripts/updates.sh` from an older version to this
one, on this Mac and a local server. Open: a real Developer ID, where updates are hosted, and an update in `/Applications`.

Ten cut connections and ten restarts of the core in a row (#22), [measured](measurements.md#losing-the-core-20-times) on the real window: the same
session and rows each time, no channel left, no key sent and no memory kept.

The time from a key to its echo and from a click to its session (#20), [measured](measurements.md#from-a-key-or-a-click-to-the-frame-that-shows-it) with
signposts by `scripts/latency.py`. A key is well under its target. A click is over it, by more than #21 said.

The performance scenarios, three times each (#21), [measured](measurements.md#the-performance-scenarios) by `scripts/performance.py`. Two targets
are missed: the memory while the terminal draws, and the p95 of a click on a session. The CPU at rest is at its limit. See [the table](#6--solid-and-shareable).

## 1 · Workspace

In the background window on an isolated core (b5b3d53), a fake agent echoed the full text on all 20 tries.
Each time, the next action after pressing “Relancer” was to type a different word. With two agents showing different
statuses, the local `dot` check read green on the unselected row, then orange on the other row after switching sessions.
Neither check reproduced the reported fault.

The space search took the text in one trial. After Escape and Return the agent echoed an empty line. The search field
asks for focus on the next turn of the main queue. #115 tracks whether the terminal can still receive keys in that gap.

The standalone run on 775035e used a temporary `-agentCommand claude` override for the fake agent (#103).
The agent survived quitting the app and restarting the core. After simulated process loss, the space remained and
the session was marked finished.

Manual checks still open:

- Mouse and foreground window: folder picker and space menus (#106), search after cancelling a sheet (#108),
  sidebar hover, tooltips and AZERTY shortcuts (#109), full screen and back (#110).
- Real agents: typing after “Nouvel agent” in the installed app (#107), first launch with a keyboard (#111),
  and trackpad scrolling in a large grid with scroll bars always visible (#112).
- On the Mac: Finder and Dock icons (#113), and a restart by the owner only (#114).

## 2 · GitLab tickets

All tickets are done. The user has yet to try it, on a test project for the changes (#71).

## 3 · Code review

All tickets are done. The user has yet to try it, on a test project for the merge (#78).

## 4 · Cloud agents

All tickets are done. The user has yet to try it, on a test project for GitLab.

The user has yet to try Cursor (#31) with a real key, on a repository of their choice: it costs money.

## 5 · Oversight

All tickets are done. The user has yet to say if they read a session [as a conversation](decisions.md#its-page) and answer from it.

## 6 · Solid and shareable

#25 is left: sharing. `scripts/release.sh` makes the app to give, and the README says how to install it. Still open:

- The certificate of the user, then a first real notarization. The script was tried with stand-ins for the tools of Apple.
- Another person who installs and uses Pavonis with the README only.
- Whether the code is published. That is for the user to decide.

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
The times of a click stop at an empty frame, about 10 ms too early. [The ones of #20](measurements.md#from-a-key-or-a-click-to-the-frame-that-shows-it) replace them.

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
