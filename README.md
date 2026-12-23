# Pavonis

A native macOS app to follow coding agents. It is built on [Herdr Core](https://herdr.dev/core/), which it
ships and starts by itself: neither Herdr nor the `hc` command is needed.
Today it is a prototype: it keeps your spaces, starts terminals and agents in them, shows one terminal and lets you
type in it.

## Install

Needs macOS 15 and Apple silicon. To build it, install Xcode 27 and select it. The command
line tools alone cannot compile `@State`.

```sh
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
git clone https://github.com/alganoun/pavonis.git && cd pavonis
scripts/install.sh
```

`scripts/install.sh` builds Pavonis and puts it in `/Applications`. Open it from there like any other app: from the
Finder, Launchpad or Spotlight. Keep it in the Dock to open it every day.

To update, run `git pull` then `scripts/install.sh` again. It replaces the previous build. If Pavonis is open, it is
quit, then opened again. The programs started in Pavonis keep running: they belong to its core, which does not run
from the app.

Pavonis has a core of its own, the session `pavonis`. It keeps running, with its programs, when Pavonis quits. It stops
with the Mac: after a restart, its programs have ended. Pavonis starts the core again when it opens. Its spaces are
still there, and each session shows that it ended, with **Relancer** to start it again.

## Connect a GitLab project

1. Open the space menu and choose **Projet GitLab…**.
2. Enter the host, the full project path and a token with `read_api`. Choose **Vérifier**.
3. Assign meanings to labels if needed, then choose **Enregistrer**.

The sidebar shows **GitLab · à jour** after a successful read. Use the arrow to refresh.
The Mac keeps the last tickets if the next read fails.
To change tickets from Pavonis, use a token with `api` and turn on **Autoriser les changements dans GitLab** in the same sheet.
It is off for each project until then. Pavonis shows what it will send, and sends it only when you press **Envoyer**,
**Commenter**, **Créer le ticket** or **Fusionner**.

The Keychain holds one token per host. **Retirer** removes it for all spaces on that host.

**Merge requests**, in the sidebar, lists the open ones and those merged lately. The page of each says whether it can be merged:
its pipeline, its approvals and its files. When changes are allowed, **Préparer la fusion** shows what is missing, the message and
the options. Nothing is merged until you confirm the branch and its target with **Fusionner**.

## Start an agent from a ticket

Open a ticket and choose **Lancer un agent**. Pavonis makes a git worktree beside the repository of the space, on a new
branch, and starts the agent there with the ticket as its first message. The folder of the space must be in a git
repository. Pavonis does not fetch, so run `git fetch` first to start from the latest commits.

When you close the session, Pavonis offers to remove the folder. It keeps the branch, and never removes a folder that holds
work that is not committed.

## Review what an agent changed

Open the session and choose **Modifications**. Click the **+** beside a line to write a note, which stays on this Mac.
**Continuer avec…** sends all the notes to the agent of the session, as one message. Nothing is sent before that.

## Run from the code

```sh
scripts/bundle.sh && open build/Pavonis.app   # the app, with its core
swift run pavonis-probe                       # what the core says, as text
```

`HC_SESSION=<name>` selects another core, as with `hc`: `default` is the one of Herdr. Pavonis connects to it but never
starts or restarts it, and `swift run Pavonis` comes without a core to start. Use one for experiments:
`HC_SESSION=pavonis-test hc run --bg -- zsh`.

`scripts/bundle.sh` downloads the core from its official release, once, and checks its checksum and its signature. To
change its version, change the version and the checksum at the top of that script, and the version in
`.github/workflows/ci.yml`. The licences of Herdr Core and SwiftTerm are in `Contents/Resources/Licenses`.

## Check

```sh
swift test --skip IntegrationTests            # unit tests, no Herdr Core needed
swift test --filter IntegrationTests          # each test starts an isolated core of its own
scripts/lint.sh                               # add --fix to put the code in shape
scripts/standalone.sh                         # the demo on a home folder of its own, as without Herdr
```

`scripts/standalone.sh` opens `build/Pavonis.app` with an empty home folder, lets it start its core, then follows an
agent that waits for an answer through a quit of the app, a restart of the core and the end of every process. It fails
if Pavonis runs or opens anything that Herdr installs. The pipeline runs it before it installs Herdr Core.

All integration tests take about 7 s. To run a part of them, give `--filter` a suite or a piece of a test's name:

```sh
swift test --filter CoreConnectionTests       # the connection alone, without the app
swift test --filter 'IntegrationTests.*Paste' # every integration test with Paste in its name
```

The linter comes with Swift; its rules are in `.swift-format`. Integration tests need the `hc`
command and never touch the core you use. GitHub Actions runs all of this on every push
(`.github/workflows/ci.yml`).

## Code

| Folder | Role |
|---|---|
| `Sources/HerdrCore` | Connection, frames, events, spaces, and the core that the app starts. No UI. |
| `Sources/Git` | The branch of a folder, what git says of its files, what its branch changes, and the worktrees of the agents. No UI. |
| `Sources/Files` | Folders, files, their changes on disk and the colors of the code. No UI. |
| `Sources/CloudAgents` | Cloud agents, their statuses, and what a provider of them does. No UI, not used by the app yet. |
| `Sources/Pavonis/Terminal` | SwiftTerm, its input and its style, and the view that hosts it |
| `Sources/Pavonis/Model`, `UI` | Sessions, sidebar, window |
| `Sources/pavonis-probe` | Read-only diagnostic |
| `Tests/HerdrCoreTests` | Protocol, events and connection, against a scripted fake core |
| `Tests/FilesTests` | Folders, files and colors, on temporary folders |
| `Tests/CloudAgentsTests` | Two fake providers on a fake HTTP server |
| `Tests/FakeServer`, `Tests/FakeGitLab` | The fake HTTP server, and a made-up GitLab project on it |
| `Tests/PavonisTests` | Titles, font size, terminal view, keyboard, launch options |
| `Tests/IntegrationTests` | The connection and the app's model on a real core |

| Page | Holds |
|---|---|
| [docs/product.md](docs/product.md) | What Pavonis is and what matters most |
| [docs/plan.md](docs/plan.md) | The milestones and the order of the tickets |
| [docs/decisions.md](docs/decisions.md) | What was decided and why |
| [docs/architecture.md](docs/architecture.md) | How it is made, what the core taught, the tests |
| [docs/measurements.md](docs/measurements.md) | Speed, memory, typing |

What each key does is in [docs/keyboard.md](docs/keyboard.md).
The boards of the design and its rules are in [docs/design](docs/design/README.md).
