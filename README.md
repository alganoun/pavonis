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

## Choose the look

**Réglages…** in the menu Pavonis (⌘,), or the gear at the bottom of the sidebar, has the accent, the fonts, the size of the terminal, the
width of the sidebar, and what the sidebar says of the agents. Each choice applies at once and is kept.

An idle agent that another agent started is hidden until **Afficher les sous-agents inactifs** is on.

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

## Use cloud agents

Two kinds of agents are followed: those that a bot starts when a label is added to a GitLab issue, and those of
[Cursor](#with-cursor), with your own key. The window sets them up, shows them, starts them and answers them.

### Set up a repository

1. Press the gear of « Cloud » in the sidebar, or open **Réglages…** in the menu Pavonis (⌘,) and press **Agents cloud**.
2. Choose a repository. The projects of your spaces are there already. **Ajouter un dépôt** takes another one.
3. Tick **Forge labels**, **API** or both, and fill their fields. The next two parts say what they mean.
4. Under « Trousseau macOS », type the token or the key that is « Absent ».
5. Press **Enregistrer** or ⌘S. « Cloud » lists the agents, without opening Pavonis again.

A token or a key goes to the Keychain and is never shown again. **Retirer** takes it out at once. The token of a GitLab server is also
the one of the [tickets](#connect-a-gitlab-project) on that server.

To stop following a repository, untick both services and save. Its fields are not kept.

The rest is in `~/Library/Application Support/Pavonis/Cloud agents/pavonis.json`. It can be edited by hand: open Pavonis again after that. The window
never writes over a file that it cannot read.

### When something is wrong

« Cloud », the page of an agent and the sheet that starts one say what happens and what to do: a token or a key that is missing or refused,
a repository without a provider, a server that does not answer, or a bot that has not taken its label. **Ouvrir les réglages** goes to the
right repository, and **Réessayer** asks again at once. While a server does not answer, the agents stay as they were last known.

### With GitLab labels

| Field | Holds |
|---|---|
| Label déclencheur | The label that starts an agent |
| Label de suivi | Optional. A label that the issue of every agent keeps. Without it, an agent whose issue has neither the trigger label nor a label of the statuses is not found |
| Label GitLab → statut Pavonis | What each label means. A status can have several labels, with commas between them |
| Compte du bot | The username of the bot, or a text that it writes in each of its comments |

« Cloud », in the sidebar, lists the issues where you added the trigger label yourself.

**To start an agent**, open a ticket, press **Lancer un agent**, then choose **Via GitLab**. Pavonis adds the trigger label, and the
follow label if there is one. The first agent of a project asks for a confirmation that names the project.

**To answer an agent** that waits, open its page, write, and press **Commenter et relancer** or ⌘↩. Pavonis publishes the comment,
then adds the trigger label again.

Both need the changes to be allowed for the project, in the settings of the space. If the comment is published and the label is not,
the button sends only the label.

`swift run pavonis-probe --cloud` lists the same agents as text, and only reads. macOS may ask whether it can read the token that
Pavonis saved.

### With Cursor

Make an API key in the dashboard of Cursor, then type it in the settings.

| Field | Holds |
|---|---|
| Branche de départ | Optional. Where an agent starts from. Without it, Cursor takes the default branch |
| Créer une MR automatiquement | Whether Cursor opens a merge request at the end |

« Cloud » lists your agents on these repositories, also those started elsewhere, and not those of your other repositories. macOS may ask
whether Pavonis can read the key: choose **Toujours autoriser**.

**To start an agent**, open a ticket, press **Lancer un agent**, then **Via Cursor**. The message has the text of the ticket and can be
changed. Cursor gets it, works with your key, and may bill you for it. The first agent of a project asks for a confirmation.

**To go on with an agent** that ended, open its page, write, and press **Envoyer et relancer** or ⌘↩.

## Run from the code

```sh
scripts/bundle.sh && open build/Pavonis.app   # the app, with its core
swift run pavonis-probe                       # what the core says, as text
swift run pavonis-probe --cloud               # your cloud agents, as text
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
scripts/performance.py                        # the performance scenarios, three times each, in 30 minutes
scripts/latency.py                            # from a key to its echo and from a click to its session, in 3 minutes
```

`scripts/latency.py` records with Instruments, which macOS must allow once: `sudo DevToolsSecurity -enable`. It gives the median
and the p95 of both waits, with each step. Its recordings are in `build/latency/`: `open` one to see it in Instruments.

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
| `Sources/CloudAgents` | Cloud agents, their statuses, what a provider of them does, and those for GitLab labels and Cursor. No UI. |
| `Sources/Pavonis/Terminal` | SwiftTerm, its input and its style, and the view that hosts it |
| `Sources/Pavonis/Model`, `UI` | Sessions, sidebar, window |
| `Sources/pavonis-probe` | Read-only diagnostic |
| `Tests/HerdrCoreTests` | Protocol, events and connection, against a scripted fake core |
| `Tests/FilesTests` | Folders, files and colors, on temporary folders |
| `Tests/CloudAgentsTests` | The providers of GitLab and Cursor on made-up servers, and two fake providers on a fake HTTP server |
| `Tests/FakeServer`, `Tests/FakeGitLab` | The fake HTTP server with a made-up Cursor, and a made-up GitLab project on it |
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
