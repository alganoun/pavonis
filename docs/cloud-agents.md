# Cloud agents

Two kinds of agents are followed: those that a bot starts when a label is added to a GitLab issue, and those of
[Cursor](#with-cursor), with your own key. The window sets them up, shows them, starts them and answers them.

## Set up a repository

1. Press the gear of **Cloud** in the sidebar, or open **Settings…** in the menu Pavonis (⌘,) and press **Cloud agents**.
2. Choose a repository. The projects of your spaces are there already. **Add a repository** takes another one.
3. Tick **Forge labels**, **API** or both, and fill their fields. The next two parts say what they mean.
4. Under **macOS Keychain**, type the token or the key that is **Missing**.
5. Press **Save** or ⌘S. **Cloud** lists the agents, without opening Pavonis again.

A token or a key goes to the Keychain and is never shown again. **Remove** takes it out at once. The token of a GitLab server is also
the one of the [tickets](../README.md#connect-a-gitlab-project) on that server.

To stop following a repository, untick both services and save. Its fields are not kept.

The rest is in `~/Library/Application Support/Pavonis/Cloud agents/pavonis.json`. It can be edited by hand: open Pavonis again after that. The window
never writes over a file that it cannot read.

## When something is wrong

**Cloud**, the page of an agent and the sheet that starts one say what happens and what to do: a token or a key that is missing or refused,
a repository without a provider, a server that does not answer, or a bot that has not taken its label. **Open the settings** goes to the
right repository, and **Try again** asks again at once. While a server does not answer, the agents stay as they were last known.

## With GitLab labels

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

## With Cursor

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
