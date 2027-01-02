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

You can also [build it from the code](CONTRIBUTING.md#build-it).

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

Pavonis also follows agents that run elsewhere: those that a bot starts when a label is added to a GitLab issue, and those of Cursor, with your
own key. Set them up in **Settings… > Cloud agents**. [How to use them](docs/cloud-agents.md) says what each field means.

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

## More

- [The keyboard](docs/keyboard.md): what each key does.
- [Cloud agents](docs/cloud-agents.md): set them up, start them and answer them.
- [Contribute](CONTRIBUTING.md): build Pavonis, run its tests, and find your way in the code.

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
