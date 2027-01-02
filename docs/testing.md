# The tests

| Command | Checks |
|---|---|
| `swift test --skip IntegrationTests` | Each part alone. Herdr Core is not needed. |
| `swift test --filter IntegrationTests` | The connection and the app on real cores, one for each test |
| `scripts/lint.sh` | The shape of the code, and that each text is in French and in English |
| `scripts/standalone.sh` | The app in an empty home folder: it starts its core, and an agent goes through a quit of the app, a restart of the core and the end of every process. It fails if anything of Herdr's is used. |
| `scripts/updates.sh` | An older Pavonis refuses three bad updates, then installs the good one while a program runs. Its windows show for a moment. |
| `scripts/losses.py` | The core is lost 20 times under the real window: nothing is lost, typed twice or left behind |
| `scripts/performance.py` | The [speed targets](#speed-and-memory), in 30 minutes, with its window in sight |
| `scripts/latency.py` | From a key to its echo and from a click to its session, in 3 minutes |

`scripts/standalone.sh` and `scripts/updates.sh` are in English, or in French with `--language fr`. The first one takes another app as its last
argument, such as `build/release/Pavonis.app`. None of these scripts touches your core or your settings.

To run a part of the tests, give `--filter` a suite or a piece of a test's name:

```sh
swift test --filter CoreConnectionTests       # the connection alone, without the app
swift test --filter 'IntegrationTests.*Paste' # every integration test with Paste in its name
```

`scripts/latency.py` records with Instruments, which macOS must allow once: `sudo DevToolsSecurity -enable`. Its recordings are in
`build/latency/`. The signposts that it reads are in the subsystem `dev.pavonis`, in any Pavonis.

The integration tests use SwiftTerm without Metal and no real window. So Metal, scrolling and the mouse are checked by hand:
`Pavonis --select t7 --image out.png` saves a picture of one session.

## Write a test

- **Never block the main actor.** Most tests share it, so one that waits for `hc` there stops all the others.
- **Wait until something is right** (`eventually`), **or right and staying so** (`eventuallyStays`), never for a fixed time. Both use a clock
  that stops while the Mac sleeps.
- **Wait until the program is ready before typing.** The programs of the tests print `ready`.
- **Never start the shell with the files of the user.** They may ask a question, which takes the first key. `withModel` gives the shell an empty home.
- **Two connections have no order between them.** The core may read the key typed last first.
- **Check that a view has the keys in the same turn as the key is sent.** SwiftUI can make a page again just after it opened.
- **Do not add a key monitor** beside the one of the app: macOS calls them in any order.
- **A hidden window is drawn by itself.** To test what is not drawn yet, use a model that no window shows.
- **Never ask a real agent.** It would use the user's quota. Scripts take the place of the agents.

## The fake servers

`Tests/FakeServer` is the HTTP server of the tests. It answers in the process, and nothing reaches the network. To try the real window, these
scripts are servers on your Mac, with made-up data. The first lines of each say how to use it.

| Script | In place of |
|---|---|
| `scripts/fake-gitlab.py` | GitLab, with the project `atelier/web`. What you enter in its terminal changes it: a rate limit, a pipeline, a new commit, a comment |
| `scripts/fake-cursor.py` | Cursor. Open Pavonis with `PAVONIS_CURSOR_API` set to the address that it prints: your real key is not sent there. |
| `scripts/fake-claude.py` | The model of the real Claude Code |
| `scripts/fake-openai.py` | The model of the real Codex and OpenCode |
| `scripts/fake-codex.py` | Codex itself, for the tests |

## Speed and memory

| Measure | Target |
|---|---|
| From a key to its echo on screen, while the session writes | under 25 ms for 95 of 100 |
| From a click to its session | under 50 ms for 95 of 100 |
| From a letter to the results of the search | under 50 ms |
| Processor at rest, with 1, 10 or 30 sessions | under 0.5 % |
| Memory | under 100 MB |
| Wrong session shown, or key lost | never |

The memory is not met: Pavonis takes about 160 MB while a terminal is drawn, mostly for the images of the graphics card. Each measure is taken
three times, on the same Mac, screen, window and font.
