<img src="docs/brand/Pavonis-Icon-3D.png" width="112" alt="The icon of Pavonis">

# Pavonis

A native macOS app to work with coding agents: start them in real terminals, see which one waits for an answer, read the
GitLab tickets they work on, and review what they changed. It speaks English and French.

It is built on [Herdr Core](https://herdr.dev/core/), which it ships and starts by itself: neither Herdr nor the `hc` command
is needed.

## What it needs

| Needs | Without it |
|---|---|
| A Mac with Apple silicon and macOS 15 or later | Pavonis does not open. |
| An agent: Claude Code, Codex, OpenCode or Copilot, installed and signed in | The terminals work. Once you have a space, Pavonis says that no agent was found. It looks again each time you come back to Pavonis. |
| `git` | The terminals, the agents and the files work. **Changes** and an agent started from a ticket do not. If macOS offers to install its developer tools, accept: `git` is in them. |
| A GitLab project and a token, for the tickets and merge requests | Those pages stay empty. The rest works. |
| A key of Cursor, or a bot on GitLab, for the cloud agents | **Cloud** stays empty. The rest works. |
| A connection | Pavonis opens, and its terminals work. The last tickets that were read stay. Most agents need a connection of their own. |

## Install

1. Download `Pavonis-<version>.dmg` from the [last release](https://github.com/samkincaid/pavonis/releases/latest) and open it.
2. Drag **Pavonis** to **Applications**, beside it.
3. Open it. Pavonis is not notarized by Apple yet, so macOS refuses the first time: open **System Settings > Privacy & Security**, choose
   **Open Anyway** beside Pavonis, and confirm.

You can also [build it from the code](#build-it-from-the-code).

Pavonis looks for a new version once a day. When there is one, a line at the bottom of the sidebar says so: choose it, then
**Install Update**. **Check for updates…**, in the menu Pavonis, looks at once. To stop the daily check, turn it off in
**Settings…**. If these are not there, your Pavonis was built without updates: quit it, then put the new one in its place.

Either way, the programs started in Pavonis keep running: they belong to its core, which does not run from the app.

If your Pavonis is not signed with a certificate of Apple, macOS asks again, after each update, before it gives Pavonis a token from
the Keychain. Type the password of your Mac and choose **Always Allow**, once for each token.

## Start

1. Press Return on **Create your first space**. A space holds the sessions of a project and has a folder. You can change its
   name and its folder first.
2. Choose an agent, then press Return. It starts in the folder of the space, and you can type in it.
3. Add agents and terminals with the **+** of each section of the sidebar.

A session that you open again is read-only, until **Type** in the menu **Session**. The other keys are in
[docs/keyboard.md](docs/keyboard.md).

Pavonis has a core of its own, the session `pavonis`. It keeps running, with its programs, when Pavonis quits. It stops
with the Mac: after a restart, its programs have ended. Pavonis starts the core again when it opens. Its spaces are
still there, and each session shows that it ended, with **Start again** to start it again.

## Remove it

Remove your tokens first, with **Remove**: the one of GitLab is in **GitLab project…**, in the menu of the space, and those of the cloud
agents are in **Settings… > Cloud agents**, in each repository. Quit Pavonis, then stop its core. **This ends every program that
runs in Pavonis**:

```sh
for core in ~/Library/"Application Support"/Pavonis/"Herdr Core"/*/"Herdr Core.app"/Contents/MacOS/herdr-core; do
    HC_SESSION=pavonis HC_SOCKET=~/.local/state/herdr-core/pavonis/pavonis.sock "$core" server stop
done
```

Then put these in the Trash: Pavonis, `~/Library/Application Support/Pavonis` and `~/.local/state/herdr-core/pavonis`.

## Build it from the code

Install Xcode 27 and select it. The command line tools alone cannot compile `@State`.

```sh
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
git clone https://github.com/samkincaid/pavonis.git && cd pavonis
scripts/install.sh
```

`scripts/install.sh` builds Pavonis and puts it in `/Applications`. To update, run `git pull` then `scripts/install.sh`
again. If Pavonis is open, it is quit, then opened again.

This build is signed for your Mac only and has no updates. To give Pavonis to someone else, see [Share it](#share-it).

## Choose the language

Pavonis is in French on a Mac in French, and in English on any other. To choose a language for Pavonis alone, open **System Settings >
General > Language & Region**, then add Pavonis under **Applications**. Pavonis reads it when it opens.

## Choose the look

**Settings…** in the menu Pavonis (⌘,), or the gear at the bottom of the sidebar, has the accent, the fonts, the size of the terminal, the
width of the sidebar, and what the sidebar says of the agents. Each choice applies at once and is kept.

An idle agent that another agent started is hidden until **Show idle subagents** is on.

## Connect a GitLab project

1. Open the space menu and choose **GitLab project…**.
2. Enter the host, the full project path and a token with `read_api`. Choose **Check**.
3. Assign meanings to labels if needed, then choose **Save**.

The sidebar shows **GitLab · up to date** after a successful read. Use the arrow to refresh.
The Mac keeps the last tickets if the next read fails.
To change tickets from Pavonis, use a token with `api` and turn on **Allow changes in GitLab** in the same sheet.
It is off for each project until then. Pavonis shows what it will send, and sends it only when you press **Send**,
**Comment**, **Create the ticket** or **Merge**.

The Keychain holds one token per host. **Remove** removes it for all spaces on that host.

**Merge requests**, in the sidebar, lists the open ones and those merged lately. The page of each says whether it can be merged:
its pipeline, its approvals and its files. When changes are allowed, **Prepare the merge** shows what is missing, the message and
the options. Nothing is merged until you confirm the branch and its target with **Merge**.

## Start an agent from a ticket

Open a ticket and choose **Start an agent**. Pavonis makes a git worktree beside the repository of the space, on a new
branch, and starts the agent there with the ticket as its first message. The folder of the space must be in a git
repository. Pavonis does not fetch, so run `git fetch` first to start from the latest commits.

When you close the session, Pavonis offers to remove the folder. It keeps the branch, and never removes a folder that holds
work that is not committed.

## Review what an agent changed

Open the session and choose **Changes**. Click the **+** beside a line to write a note, which stays on this Mac.
**Continue with…** sends all the notes to the agent of the session, as one message. Nothing is sent before that.

## Use cloud agents

Two kinds of agents are followed: those that a bot starts when a label is added to a GitLab issue, and those of
[Cursor](#with-cursor), with your own key. The window sets them up, shows them, starts them and answers them.

### Set up a repository

1. Press the gear of **Cloud** in the sidebar, or open **Settings…** in the menu Pavonis (⌘,) and press **Cloud agents**.
2. Choose a repository. The projects of your spaces are there already. **Add a repository** takes another one.
3. Tick **Forge labels**, **API** or both, and fill their fields. The next two parts say what they mean.
4. Under **macOS Keychain**, type the token or the key that is **Missing**.
5. Press **Save** or ⌘S. **Cloud** lists the agents, without opening Pavonis again.

A token or a key goes to the Keychain and is never shown again. **Remove** takes it out at once. The token of a GitLab server is also
the one of the [tickets](#connect-a-gitlab-project) on that server.

To stop following a repository, untick both services and save. Its fields are not kept.

The rest is in `~/Library/Application Support/Pavonis/Cloud agents/pavonis.json`. It can be edited by hand: open Pavonis again after that. The window
never writes over a file that it cannot read.

### When something is wrong

**Cloud**, the page of an agent and the sheet that starts one say what happens and what to do: a token or a key that is missing or refused,
a repository without a provider, a server that does not answer, or a bot that has not taken its label. **Open the settings** goes to the
right repository, and **Try again** asks again at once. While a server does not answer, the agents stay as they were last known.

### With GitLab labels

| Field | Holds |
|---|---|
| Trigger label | The label that starts an agent |
| Tracking label | Optional. A label that the issue of every agent keeps. Without it, an agent whose issue has neither the trigger label nor a label of the statuses is not found |
| GitLab label → Pavonis status | What each label means. A status can have several labels, with commas between them |
| Bot account | The username of the bot, or a text that it writes in each of its comments |

**Cloud**, in the sidebar, lists the issues where you added the trigger label yourself.

**To start an agent**, open a ticket, press **Start an agent**, then choose **Via GitLab**. Pavonis adds the trigger label, and the
tracking label if there is one. The first agent of a project asks for a confirmation that names the project.

**To answer an agent** that waits, open its page, write, and press **Comment and start again** or ⌘↩. Pavonis publishes the comment,
then adds the trigger label again.

Both need the changes to be allowed for the project, in the settings of the space. If the comment is published and the label is not,
the button sends only the label.

`swift run pavonis-probe --cloud` lists the same agents as text, and only reads. macOS may ask whether it can read the token that
Pavonis saved.

### With Cursor

Make an API key in the dashboard of Cursor, then type it in the settings.

| Field | Holds |
|---|---|
| Starting branch | Optional. Where an agent starts from. Without it, Cursor takes the default branch |
| Create an MR automatically | Whether Cursor opens a merge request at the end |

**Cloud** lists your agents on these repositories, also those started elsewhere, and not those of your other repositories. macOS may ask
whether Pavonis can read the key: choose **Always Allow**.

**To start an agent**, open a ticket, press **Start an agent**, then **Via Cursor**. The message has the text of the ticket and can be
changed. Cursor gets it, works with your key, and may bill you for it. The first agent of a project asks for a confirmation.

**To go on with an agent** that ended, open its page, write, and press **Send and start again** or ⌘↩.

## Run from the code

```sh
scripts/bundle.sh && open build/Pavonis.app   # the app, with its core
swift run pavonis-probe                       # what the core says, as text
swift run pavonis-probe --cloud               # your cloud agents, as text
```

`HC_SESSION=<name>` selects another core, as with `hc`: `default` is the one of Herdr. Pavonis connects to it but never
starts or restarts it. `swift run Pavonis` comes without a core to start, and is always in French. Use one for experiments:
`HC_SESSION=pavonis-test hc run --bg -- zsh`.

`scripts/bundle.sh` downloads the core from its official release, once, and checks its checksum and its signature. To
change its version, change the version and the checksum at the top of that script, and the version in
`.github/workflows/ci.yml`.

## Share it

`scripts/release.sh` makes `build/Pavonis-<version>.dmg`. The version is in the file `VERSION`: raise it before each release.

Without a certificate of Apple, macOS asks each user to allow the app in its settings. To avoid it, the script signs the app and has it
notarized by Apple. It needs this, once:

1. A membership of the [Apple Developer Program](https://developer.apple.com/programs/), which is paid every year.
2. A certificate: in Xcode, **Settings > Accounts > Manage Certificates**, then **+** and **Developer ID Application**.
3. An app-specific password, made on [account.apple.com](https://account.apple.com), then kept in the Keychain by this command,
   which asks for it:

   ```sh
   xcrun notarytool store-credentials pavonis --apple-id <your Apple account> --team-id <your team>
   ```

`scripts/release.sh --trial` needs none of it and sends nothing. It also leaves the app in `build/release/`.

### Updates

Pavonis updates itself with [Sparkle](https://sparkle-project.org) when it is built with the address of its updates. Each update is
signed with a key of yours. Make it once, with this command, which keeps it in your Keychain:

```sh
swift package resolve && .build/artifacts/sparkle/Sparkle/bin/generate_keys --account pavonis
```

Keep a copy of the key in a safe place: `generate_keys --account pavonis -x <file>` writes it. Without the key, no installed Pavonis can be
updated again.

For each release:

1. Raise `VERSION`, and write what is new in `docs/releases/<version>.md`, in English: the user reads it before they install.
2. Run this. macOS may ask to let the tools of Sparkle use the key.

   ```sh
   PAVONIS_FEED=https://github.com/samkincaid/pavonis/releases/latest/download/appcast.xml scripts/release.sh
   ```

   Without a certificate of Apple, add `--trial`.

3. The script publishes nothing. Publish the files of `build/updates/` as a release of GitHub, whose last one is at that address:

   ```sh
   gh release create "v$(cat VERSION)" build/updates/* --title "Pavonis $(cat VERSION)" --notes-file "docs/releases/$(cat VERSION).md"
   ```

The address stays in each installed app, so it must not change. The script refuses a version that is not newer than what is there.

## Check

```sh
swift test --skip IntegrationTests            # unit tests, no Herdr Core needed
swift test --filter IntegrationTests          # each test starts an isolated core of its own
scripts/lint.sh                               # add --fix to put the code in shape
scripts/standalone.sh                         # the demo on a home folder of its own, as without Herdr
scripts/standalone.sh --language fr           # the same in French, as scripts/updates.sh --language fr
scripts/standalone.sh build/release/Pavonis.app # the same with the app of scripts/release.sh --trial
scripts/updates.sh                            # an older version updates itself to this one, in 2 minutes
scripts/performance.py                        # the performance scenarios, three times each, in 30 minutes
scripts/latency.py                            # from a key to its echo and from a click to its session, in 3 minutes
```

`scripts/latency.py` records with Instruments, which macOS must allow once: `sudo DevToolsSecurity -enable`. It gives the median
and the p95 of both waits, with each step. Its recordings are in `build/latency/`: `open` one to see it in Instruments.

`scripts/standalone.sh` opens `build/Pavonis.app` with an empty home folder, lets it start its core, then follows an
agent that waits for an answer through a quit of the app, a restart of the core and the end of every process. It fails
if Pavonis runs or opens anything that Herdr installs. The pipeline runs it before it installs Herdr Core.

`scripts/updates.sh` installs an older Pavonis from its disk image, on a home folder and a core of its own. It refuses three updates that
were changed or not signed, then installs the good one from a local server, while a program runs. Its windows show for a moment.

All integration tests take about 7 s. To run a part of them, give `--filter` a suite or a piece of a test's name:

```sh
swift test --filter CoreConnectionTests       # the connection alone, without the app
swift test --filter 'IntegrationTests.*Paste' # every integration test with Paste in its name
```

The linter comes with Swift; its rules are in `.swift-format`. `scripts/lint.sh` also runs `scripts/texts.py`, which wants each text of the
app [in French and in English](docs/architecture.md#the-two-languages). `build/Pavonis.app/Contents/MacOS/Pavonis -AppleLanguages "(fr)"` opens it
in French once, and `"(en)"` in English. Integration tests need the `hc`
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
| [docs/architecture.md](docs/architecture.md) | How it is made, what the core taught, the tests |
| [docs/measurements.md](docs/measurements.md) | Speed, memory, typing |
| [docs/logos.md](docs/logos.md) | The terms of the agents' logos |
| [docs/brand](docs/brand/README.md) | The name and the logo of Pavonis |
| [docs/words.md](docs/words.md) | The English of each term of the app |

What each key does is in [docs/keyboard.md](docs/keyboard.md).
How Pavonis looks, and why, is in the [design guide](docs/design/README.md).

## Licences and names

The code of Pavonis is under the [MIT licence](LICENSE). Its name and its logo are not: see [who may use them](docs/brand/README.md).

The licences of what Pavonis ships are in the app, in `Contents/Resources/Licenses`:

| Shipped | Licence |
|---|---|
| Herdr Core, with its own notices | Apache 2.0 |
| SwiftTerm, Sparkle | MIT |
| Geist, JetBrains Mono | SIL Open Font License 1.1 |
| The drawings of the agents' logos, from Lobe Icons | MIT, for the drawings and not for the trademarks |

GITLAB is a trademark of GitLab Inc. in the United States and other countries and regions. The other names belong to their owners. Pavonis
is not affiliated with any of them, nor endorsed by them.
