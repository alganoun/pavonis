# Decisions

What was decided, when and why. A new decision is added here in the pull request that applies it, and the one it replaces
is removed.

- **Standalone, with its own Herdr Core**, in the session `pavonis`. See [the core](#the-core).
- **Mac only, in Swift 6** with SwiftUI and AppKit. Swift is kept after [the measures](measurements.md#the-performance-scenarios).
  They miss one target, and nothing found so far points at the language: most of the memory over the target belongs to the graphics card.
  Windows or Linux would mean Rust.
- **Spaces belong to Pavonis.** It neither reads nor writes those of Herdr. See [the spaces](#the-spaces).
- **SwiftTerm with Metal is the terminal engine.** See [the reasons](#why-swiftterm).
- **Each session shown gets a new terminal.** One that is kept would open faster, but SwiftTerm does not reset all of it, and nothing of a session may
  reach another. A click meets its target [without it](measurements.md#a-click-after-the-early-request).
- **Read-only is enforced by the type** `ObservedStream`, which has no way to send keys or a size. The same idea holds for
  GitLab: the client that reads can only send a GET, and the one that writes does not exist while
  [changes are off](#changes-of-tickets).
- **No test touches the GitLab of a real company**, not even to read.

## The core

Decided on 20 December 2026, after trying each case on core 0.1.23.

- **Shipped as released.** `scripts/bundle.sh` puts the signed `Herdr Core.app` of the pinned version in
  `Contents/Helpers`, and its licences in `Contents/Resources/Licenses`. It is for Apple silicon only.
- **Run from a copy**, in `~/Library/Application Support/Pavonis/Herdr Core/<version>`. A core whose file has moved
  keeps its programs but cannot start new ones, so it must not depend on where the app is. A version is never
  replaced or removed, as a running core may need it: each one leaves 7 MB.
- **Started when Pavonis opens and it is stopped**, also if it stops later. It belongs to launchd, not to Pavonis, so
  the programs go on when Pavonis quits or is replaced.
- **Environment.** Core reads the login shell by itself (`.zprofile`), not the files of interactive shells
  (`.zshrc`), where many people set `PATH`. Pavonis asks the user's shell for its `PATH` and Core adds the folders it
  lacks, after its own. Other variables set only in `.zshrc` are missing from a program started directly, not from a shell.
  Core keeps this environment until it stops.
- **A newer Pavonis brings a newer core:** it restarts the running one at once, with `server restart`. Programs do not
  notice: other processes hold them, and they keep their process and their screen. Other apps connected to this core
  have to connect again. If the restart fails, Pavonis goes on with the older core.
- **An older Pavonis finds a newer core:** it uses it as it is, since what a newer core saved may not suit an older one.
- **Only the session `pavonis` is started or restarted.** With `HC_SESSION`, Pavonis only connects.
- **A restart of the core** (`server restart`) ends no program: each keeps its process, and an open Pavonis connects
  again.
- **A restart of the Mac** ends the core and its programs. Nothing starts the core at login; Pavonis does when it opens.
  The spaces are kept, and each session is listed as ended (`stopped_by_restart`), ready to be started again. Measured
  by ending every process of the core at once, not by a real restart.
- **Shared with Herdr: Core's settings**, `~/.config/herdr-core/config.toml`, which every core reads, ours too. Nothing
  else: `scripts/standalone.sh` runs the demo on a home folder of its own and fails if Pavonis runs or opens anything
  that Herdr installs. Integration tests still need the `hc` command.
- **That check runs a copy of the app under another identifier.** macOS finds the settings of an app by account and
  identifier, not by `HOME` nor `CFFIXED_USER_HOME`. With the real identifier, the check read the agent that the user had
  chosen and started it.

## Sharing

Decided on 28 December 2026.

- **What is given is a disk image**, made by `scripts/release.sh`: signed with a Developer ID, with the hardened runtime, notarized, and with
  the ticket of Apple inside, as the app in it, so that it opens without a connection too. Without a Developer ID, macOS
  asks the user to allow the app in its settings.
- **The shared app has no exception to the hardened runtime.** The programs in its terminals belong to the core, which has exceptions of its own
  for the microphone, the camera and Apple events. That part was not tried. Signed without a certificate, the app has one exception: it
  has no team in common with Sparkle, and macOS would refuse to load it. The pipeline runs the whole demo on that app (`--trial`).
- **The core keeps the signature of Herdr.** It is notarized on its own, and its licence, Apache 2.0, lets an app ship it.
- **The logos of the agents are shared**, decided on 29 December 2026. They only say which program a session runs, beside its name, as many
  editors do, and « À propos » says that Pavonis is not affiliated. [No owner plainly allows it](design/README.md#terms-of-the-logos): the
  logo of one who asks is taken out, by removing its file, and a robot takes its place.
- **The code is open source, under the MIT licence**, decided on 29 December 2026.
- **The logo of GitLab is in no build.** GitLab says that it will generally refuse it in the interface of a product. A tag takes its
  place, since these agents start with a label.

## Updates

Decided on 29 December 2026, tried by `scripts/updates.sh`.

- **Sparkle 2 does it.** It is the usual way for a Mac app that is not in the App Store, and no update is ours to verify or install.
- **Nothing is installed without being asked, and the daily check opens no window.** Sparkle would show its window when the user comes back to
  Pavonis, with the keys on « Installer »: the Return meant for an agent would press it. A line in the sidebar says it instead.
- **The feed, its notes and the image are signed with the same key**, and verified before anything is opened. A build without an address
  has no updates at all: no menu item, no setting. Sparkle would accept a badly signed feed after 20 days, without its notes: not here.
- **A feed without a Developer ID must be asked for**, with `--trial`. Else a certificate that expired would replace a notarized app by one that is not.
- **An update ends no program.** The core runs from its own copy. When the update has a newer core, Pavonis restarts the core as it opens,
  as [said above](#the-core). Tried from core 0.1.22 to 0.1.23: the program kept its process and went on writing.
- **One version number**, in the file `VERSION`, for the user and for Sparkle, which offers only a higher one.
- **No signing identity of our own when there is no Developer ID.** It would not keep the permissions of the Keychain. macOS gives an item to
  a team of Apple or to one exact build: a second build with the same certificate of ours was refused, in a keychain of the format of
  the login one. So macOS asks once for each token after each update. Only a Developer ID avoids it.
- **`bundle.sh` completes the French of Sparkle**, which lacks the messages of a refused update, with `Resources/Sparkle.fr.strings`.

## The spaces

Decided on 20 December 2026, after trying it on core 0.1.23.

- **One document in the core**, `pavonis-spaces`: the id, the name and the folder of each space, in the order of the
  sidebar. Every window follows its changes, and it survives a restart of the app and of the core.
- **No write is lost.** Core refuses a write made from an old version. Pavonis then reads the new one and makes the same
  change to it: a change says "rename this space", never "here is the whole list".
- **A session says which space it is in**, with its label `pavonis.space`, the id of the space. So a list of sessions
  cannot be out of date, and a program can be started in its space in one step.
- **Deleting a space ends no program.** Its sessions go to "Hors espace", like those without the label.
- **One space is shown at a time.** A selector at the top of the sidebar changes it, with the mouse or the keyboard.
  Choosing a space shows [its last session](#the-last-session), to watch it, and never to type in it. A shown session is always in the
  space on screen: when it moves or its space is deleted, the sidebar follows it. With no session shown, the space
  stays until it is deleted, then the first one comes. "Hors espace" is a row of the selector, last, only while it has
  sessions.
- **A new session is shown when the core announces it**, not when the start returns. Until then the sidebar keeps the
  space it had, for the time of one event. Tests wait for the same event.

### The last session

Decided on 21 December 2026, on core 0.1.23.

- **Pavonis opens on the space and the session that were there.** Each space also comes back to its own last session. A
  space that never showed one shows its first when it is chosen, and nothing when Pavonis opens.
- **A last session that is gone, or in another space now, leaves its space with nothing shown**, until the user picks one.
  An ended session is still in the list, so it is shown, with "Relancer".
- **It is always opened to watch it**, even if the user was typing in it.
- **Kept on this Mac, in a file for each core:** `~/Library/Application Support/Pavonis/Last shown/<session>.json`. It is not in
  `pavonis-spaces`, which every window shares, nor in the preferences of macOS, which ignore `HOME`: a check with a home
  folder of its own would change the user's.
- **A session is known by its address and its start time.** Core never gives an address twice, but starts again at `t1` once
  its files are deleted. Both stay the same when the core restarts and gives a kept session a new process.

## The sessions

Decided on 20 December 2026, after trying each case on core 0.1.23.

- **Started in the current space**: the one on screen, in its folder.
  A new terminal is the user's login shell (⌘T). A new agent is a command, Claude Code by default, split at spaces and
  started without a shell, so that Core says plainly when it is not found.
- **A new session opens to type in**, without "Écrire": the user has just started it.
- **Core finds the status of Claude Code by itself**, as for a session started by Herdr.
- **Environment.** A core started as Pavonis starts it (`server status`) gives its programs the variables of
  `.zprofile` and its PATH, not its own. So each program Pavonis starts gets every variable of a new terminal window,
  `.zshrc` included, except those of the shell and of its terminal (`PWD`, `SHLVL`, `TERM`...). Agents run without a
  shell and need them. The shell is asked once per launch of the app, from what macOS gives a terminal window, so
  nothing comes from the terminal that opened Pavonis.
- **A name given in Pavonis** is the label `pavonis.title`; it comes before the program's title. Empty, the title comes
  back.
- **Closing ends the program and removes the session.** Pavonis asks first unless the program says it is not working,
  or it is a shell with nothing running in it.
- **An ended session starts again** with the same command, folder, space and name, and the old one is removed.

### Agents and terminals

Decided on 21 December 2026, after watching Claude Code, Codex and OpenCode on core 0.1.23.

- **A session is an agent** in one of three cases. The rule is `TerminalRecord.isAgent`.
  - Pavonis started it with "Nouvel agent". The label `pavonis.agent` says so, before the program says anything.
  - It reports a status now, or a record beside it: Codex asks whether to trust a folder in a record, without a status.
  - It has reported before (`reported`) and is not a shell. The status of an agent that quits goes away before its
    program ends, and its row must not jump to the terminals in between.
- **A shell is an agent only while one runs in it.** Core clears the status when the shell comes back. The session changes
  section and stays selected.
- **A row keeps its place** when its title or status changes. One that is new in a section goes last.
- **When Pavonis opens**, each section is in the order its sessions were started. The order seen before is
  kept only while Pavonis is open, also through a lost connection.

### Statuses

Decided on 21 December 2026, after watching Claude Code, Codex and OpenCode on core 0.1.23.

- **A status is what the program says**, and `SessionStatus` is the only place that reads it: `blocked` is
  « Réponse attendue », `working` « Actif », `done` « Terminé », `error` « Erreur », `idle` « Inactif ».
- **Silence is no status**, and neither is a word we do not know. Time alone never changes a status.
- **Codex asks whether to trust a folder in a record**, `startup/trust`, with the word `blocked` and no status. Without a
  status, a record that says `blocked` is read as « Réponse attendue ». With one, the status comes first.
- **« Terminé » is the end of a turn**, in a program that still runs. When the program itself has ended, the session is
  « Session terminée », whatever it said last.
- **The space selector counts two statuses**, active and waiting, as on its board. The others are in the rows.

### Rows

Decided on 21 December 2026, after the board of the agents.

- **A program is known by what it says, then by what runs, then by how it was started**, from a table of four:
  Claude Code, Codex, OpenCode and Copilot (`AgentProgram`). Any other keeps the name the core gives, and a robot.
- **Logos are files**, as the fonts are, so that one can be taken out [if its owner asks](#sharing). A robot takes its place.
- **⌘1 to ⌘9 show the first nine terminals of the space**, to watch them, from a menu "Terminaux". A program that asked for
  every key of the kitty protocol gets them while the user types in it.
- **A waiting answer out of sight is hinted, never scrolled to.** Rows in sight are read from the table of the list, since
  SwiftUI does not say. A selected row out of sight is scrolled to, except one next to those in sight, which the arrow
  keys already scroll to.

### Header and footer

Decided on 21 December 2026, on core 0.1.23 and Claude Code 2.1.353.

- **« Contexte 61 % » is left out.** Claude Code gives it only to the command of its status line. The core does not have it, and
  neither the status nor the title that Claude Code sends holds it. To get it, Pavonis would have to replace the user's own
  status line, and only for the agents it starts.
- **« Mode plan » is left out** too. Claude Code draws it on its screen, and its hooks give the mode only with their next event:
  Shift+Tab sends none. The footer would go on saying a mode that the user has just left. Codex and the others were not
  watched for this.
- **The branch is read from `HEAD`**, away from the main thread, for the sessions of the space on screen: the page of a ticket lists
  its agents. Pavonis watches each git folder once, or the folder itself while it has no git. Without a branch, the footer shows the start of the commit, as git does. A repository
  that keeps its references in the newer "reftable" format shows nothing: its `HEAD` does not hold the branch.
- **"Écrire" and "Repasser en lecture" are in the menu of the session**: a right click on its row or on its title, and the menu
  "Session" of the menu bar. On a row that is not shown, "Écrire" shows it to type in it.
- **"Lecture seule" stays in the footer, in the color of the text and with an eye**, as long as keys do not go to the session.
  When they do, nothing is said, as on the board.
- **The header is in the title bar of macOS**, which is 52 high. The board has 44.
- **The title gets the room that is left**, since macOS puts a whole item that does not fit in a menu.

### Large grids

Decided on 21 December 2026, on core 0.1.23. A session that is only watched keeps the size its last active client gave it, or
200 x 120.

- **The text never gets smaller than 10**, the least that Apple advises on a Mac. Down to there a grid is shown whole.
  Beyond, it is scrolled, also while another viewer decides the size of a session one types in.
- **The view follows the cursor**, with five lines under it, since an agent draws the rest of its input box there. Sideways, it
  shows the start of the line whenever the cursor allows it.
- **Whoever scrolls away keeps the text they read**, even when new lines push it up, until the cursor is in view again. Each
  direction is apart: the end of long lines can be read while the output goes on.
- **The wheel scrolls the grid first**, then the lines that the terminal keeps above it.

### First launch

Decided on 21 December 2026.

- **Two keys lead from nothing to an agent:** Return creates the space "Personnel" in the home folder, Return starts the agent.
  Both can be changed before. A chosen folder gives its name to the space, unless the user has typed one, also in the sheet.
- **The agents offered are the four of `AgentProgram` that the PATH of the user's shell leads to.** Any other is started with
  "Nouvel agent". They are looked for again each time Pavonis comes to the front. While there is none, the shell is asked
  again too, since installing the first one often changes this PATH.
- **The agent proposed first** is the one of the last command typed in "Nouvel agent", else the first of the table.
- **« Premier lancement » is said only while the core has no session.** Another empty space says « Aucune session ».
- **Return starts nothing when a session ends.** It may be meant for the program that has just stopped.

### Keyboard

Decided on 21 December 2026.

- **Every shortcut has Command.** The boards write ⇧S and ⇧R, which a terminal needs to type S and R. They are ⇧⌘S and ⇧⌘R.
- **The arrows with ⌥⌘ follow the window:** up and down in the list, left to the list, right to the terminal. They are at the same
  place on every layout.
- **⇧⌘R looks in every space**, from the shown session down, then from the top. It opens the session to watch it, as any other
  choice does: ⌥⌘→ is the second key.
- **A shortcut that has nothing to do beeps, and its menu item stays enabled.** macOS hands the key of a disabled item to the
  terminal, which sends it to a program that uses the kitty protocol, as Claude Code does.
- **"Espace" is a menu of the menu bar too**, since the actions of a space were only behind the mouse.

### Search

Decided on 24 December 2026.

- **It looks only in what this Mac has**: the sessions, the spaces, the last tickets read of each space, and the files of the folder of the
  shown session. It asks nothing of GitLab, also to open.
- **Files of the shown session only.** The files page belongs to a session, and the folders of 30 sessions would take long to list.
- **Each kind keeps the rules of its own search**: a ticket by its number or title, a file by its name, or by its path with a `/`. A session is
  found by its title or its program.
- **Six results of each kind, and how many there are.** Without this, 900 tickets would hide the files. Another letter finds the rest.
- **The space on screen comes first**, then the others in their order. A result of another space goes there.
- **Showing a session does not open it to type.** ⌥⌘→ does, as after any other way to go to a session.
- **Return takes what is on screen, or nothing.** When the chosen session has just been closed, the next one does not take its place. One that has only ended stays, with its
  status, as in the sidebar.
- **A key typed before the field is drawn waits for it**, in this panel and in the one of the spaces. Else it would go to the session.
- **A terminal that opens under a panel waits for the keys** until it closes. It takes a moment to start: when it took them on arrival, the end
  of a search went to its program. ⌘T with a panel open closes the panel first.
- **⇧⌘P is from board 02**, which also names commands. The menu bar has them, and ⌘? searches it.

### Activity

Decided on 24 December 2026, on core 0.1.23.

- **Every agent of every space is there**, with those of "Hors espace", those that failed, those that say nothing and those that ended. A plain
  terminal is not. Leaving some out would make the page say less than it knows.
- **The longest wait comes first**, so a new question never moves the card that the user is about to click. In the other groups, the latest
  change comes first.
- **The question is what the program says with its status** (`msg`). Nothing is read from its screen. Without it, the card says that the
  question is in the terminal.
- **A duration is the one of the core** (`status_ms`), so it holds when Pavonis opens again.
- **« Répondre » and « Reprendre » open the session to type in it**, in one click, as the user asked for it. ⇧⌘R still opens it to watch it.
  Without the core, the session is only shown.
- **« Examiner » is there only when the folder has changes**, else « Voir ». The lines are those of [the changes](#the-changes-of-a-session): what the folder
  changes since its base branch, whoever wrote it. Two agents in one folder show the same.
- **The lines are read when the page opens and when a turn ends**, one folder after the other, and never while the page is closed.
- **Cloud agents are not on the page**: they belong to no space, and « Cloud » in the sidebar lists them.

### Lost connection

Decided on 21 December 2026, on core 0.1.23.

- **A core that stops is a lost connection, not the end of the sessions.** It ends its programs one by one before it goes,
  with the reason `server_stop`, for a second or more when one of them resists. Pavonis does not believe these ends: the
  sidebar stays as it was last seen, and the next connection tells which programs ended.
- **Each agent keeps its last status then**. The core takes the status of a program back just before it says that the program is gone,
  so Pavonis puts back what the program said last. A status taken back earlier, as by an agent that quit in its shell, does not come back.
- **Three cards, in the tone of board 03.** « Aucune session affichée » when nothing is chosen, « Herdr Core ne répond pas » when
  it has not answered since Pavonis opened, « Connexion interrompue » with the time when it was lost. « Herdr Core ne
  démarre pas » is still for our own core, now also over a session.
- **The last screen stays under the card.** Nothing typed then is sent, even to a program that outlives the others for a
  moment, nor kept for later.
- **« Réessayer » tries at once.** Pavonis also tries by itself, at most 5 s apart, or 30 s when our own core cannot start.

### Fonts and sidebar

Decided on 21 December 2026.

- **Geist and JetBrains Mono are shipped as files**, unmodified, with their licences. In the binary, they took
  110 s to compile. Pavonis registers them for itself only, and uses the fonts of macOS if it does not find them.
- **JetBrains Mono is the version without ligatures** ("NL"): in a terminal, `!=` stays two characters.
- **A line of the terminal is as high as the font says**, 18, and not 22 as on the board, to keep more lines on screen.
- **No button at the top of the sidebar until there is a feature for it.** A new agent and a new terminal are the `+` of
  their sections, a new space is in the selector, and all three are in the menu bar.
- **The core is named in « À propos de Pavonis » only**, with the technical reason when it does not answer. The window says
  that in French, in a card. « Connexion à Herdr Core… » shows after half a second, so that it does not flash.

## Cloud agents

Decided on 19 December 2026. The model and the protocol are built, and the GitLab
provider reads, starts and answers. So does the one of Cursor.

- **Read through providers, and only the user's own agents.** One protocol for all, in a target without UI.
- **Forges driven by labels first**, GitLab then GitHub. An agent is an issue where the user added the trigger label, which
  the label events tell with their author and date. Its statuses come from labels.
- **Mine means that I added the trigger label at least once**, even if someone else added it too. Taking it off, or adding
  another label, does not count.
- **Issues are searched by every label of the settings**, not by the trigger alone: a bot can take it off, and GitLab does so
  itself when `agent::working` replaces `agent::start`. A follow label, which every agent keeps, makes two searches enough and
  keeps an agent whose status label is not known. Closed issues are read for 90 days, as tickets are.
- **The merge request of an agent was made after the trigger label was first added.** GitLab also relates those that only
  mention the issue. Those of the bot's own account come first, then the open ones, then the newest. None is shown rather than
  an older one.
- **A comment is the bot's when its author or its text has the mark.** One that calls it, as `@bot`, is a person's.
- **Everything is set per repository**: host, project, trigger label, follow label, which label means which status, mark of the
  bot. Nothing is hard-coded. It is one file for each core, `Cloud agents/<session>.json`, which the [settings](#their-settings) write.
- **To start one, add the trigger label. To answer one, comment, then add the label again.** The window says these steps before
  they are sent.
- **Starting one also adds the follow label** when the settings have one and the ticket does not. Without it, the agent
  leaves the list if the bot replaces the trigger label with a label that the settings do not know.
- **Starting and answering use the writing client of the tickets**, so nothing is sent while the changes of the project are off.
  The first agent of a project is confirmed, with the name of the project.
- **What is left to send is read from GitLab, not remembered.** A comment already published is not published twice, and a ticket
  where the user's agent is at work is not started again.
- **An answer goes only to the question that was on screen.** If the agent moved or wrote meanwhile, Pavonis shows it and sends nothing.
- **Only an agent that waits can be answered**, on GitLab. One that is finished is started again from its ticket.
- **Cursor's API second**, for repositories where the user has a key. It has no waiting state: an idle agent is shown
  finished, with its last message.
- **A plain token has no live events**, so forges are asked from time to time, less often when the window is hidden.
- **Needs input is shown only when the provider says it.** Time alone never changes a status.
- **The trigger label alone means queued**, however long the bot stays silent. Labels that contradict each other, or that say
  nothing known, mean unknown: Pavonis does not guess.
- **A provider sends its whole list, not what changed**, and a forge sends it at each poll: the answer says when it was last
  heard. A failure is an event of its own, which leaves the last list as it was, so a lost connection never passes for the
  end of an agent.
- **A forge is asked every minute, and every five while no window is seen**. A window that is seen again asks at once if
  the last answer is more than a minute old. A server that asks to wait is waited for, one hour at most.
- **A poll where nothing changed costs only the searches.** An issue is read again when GitLab lists it differently. So
  an edited comment, or a merge request that only names the issue, may show late if GitLab does not mark the issue as updated.
- **Opening the page of an agent reads that agent again**, so an edited comment or a new merge request shows then. A poll
  makes no more requests than before.
- **The history is the label events played again.** Labels of one instant count together, and a scoped label replaces the
  others of its scope, as on GitLab. A moment between two known statuses whose labels say nothing is left out.
- **Agents that wait for an answer come first in « Cloud ».** The number beside the space and ⇧⌘R still count local agents only.
  Pavonis can answer the others now, so this can be looked at again.
- **« Ticket lié » opens the ticket in Pavonis when the space has that project**, else in the browser. The links of the page
  always open the browser.
- **Tokens and keys are in the macOS Keychain**, with the server as the account, so that a key never goes to another one.
- **Later, behind the same protocol:** GitHub labels, GitLab Duo, Claude Code, Codex.

### Their settings

Decided on 24 December 2026.

- **The window writes the file that was written by hand.** One source, and the old files still work. Saving one repository reads the
  file again and leaves the others as they are.
- **A file that cannot be read is never written over.** The window says so, and shows it in the Finder.
- **What is saved is followed at once**, without opening Pavonis again.
- **A service that is off is not kept in the file**, and a repository without any leaves it.
- **The projects of the spaces are in the list too**, as they are the likely next ones. Nothing is written until « Enregistrer ».
- **A secret goes in and never comes back.** The window asks the Keychain whether an item is there, without reading it. A typed secret is
  forgotten when the page closes, and a token also when another repository is chosen.
- **« Retirer » acts at once**, without « Enregistrer », as on the board. The token of a server is also the one of its tickets: the page
  says so.
- **The bot's account is required.** Without it, no comment can be told from a person's.
- **« Agents cloud » in the [settings](#the-settings) opens this page**, and so does the gear of « Cloud ».

### When something is wrong

Decided on 24 December 2026.

- **Each problem says what happens, then what to do**, with a button when Pavonis can open the place or ask again. The sidebar, the page
  of an agent and the sheet that starts one say it with the same words, from `CloudAdvice`.
- **The problem of a provider comes before the status of its agents**, which may be an old one. The agents stay as they were last known.
- **« Le bot n’a pas encore pris ta demande » shows as long as the trigger label is there**, from the first second. There is no delay after which a bot
  is called silent, as time alone says nothing.
- **An agent of Cursor that ended always says that it may have a question**, since Cursor never tells.
- **Nothing starts without a token or a key, nor when they are refused**: « Démarrer » is off. When the server only does not answer, it stays
  on, as another try never starts a second agent.
- **« Réessayer » is not offered when a server asks to wait.** Pavonis asks again by itself at that time.
- **The sheet says why the cloud is not offered**: no provider for the project, or changes that are not allowed in GitLab.

### With Cursor

Decided on 24 December 2026, on a fake server written from the documentation of its API v1, a public beta. No real key was used.

- **One provider for all the repositories**, as one key lists every agent. Those on a repository that is not in the settings are not
  shown, and nothing more than their repository is read.
- **The status is the one of the last run.** An expired run is an error. An agent without a run is unknown.
- **The live events only call for the next poll.** What an agent is has one source, the list, whatever the stream said or missed.
  The text that an agent writes while it works is not shown.
- **At most four runs are listened to, and only while the window is seen.** Hidden, no stream is open and the list is asked every five
  minutes. A run started from Pavonis is followed at once.
- **An agent that ended is read again for ten minutes**, as its merge request can come after its end. Then only when the list says that
  it changed.
- **Pavonis chooses the id of a new agent**, so another try after a lost answer cannot start, and bill, a second one. After such a
  failure the message cannot be changed, as it may be the one that Cursor has, also when the sheet is opened again. Quitting
  Pavonis forgets it.
- **A message has no such id.** One whose answer was lost is taken for received when a run started within two minutes of it. A run
  started elsewhere at that moment would be taken for it: the text stays unsent rather than sent twice.
- **An agent that cannot be read stays as it was last known**, and the others go on. When none can be read, the window says why.
- **A message goes only to the run that was on screen.** If the agent went on meanwhile, nothing is sent.
- **An agent that ended can be sent a message**, unlike on GitLab: this is how Cursor goes on.
- **The first agent of each project is confirmed**, apart from the one of GitLab: the text of the ticket leaves for Cursor, and it can
  cost money. The changes of the project in GitLab need not be allowed, as nothing is written there.
- **An agent is not tied to its ticket.** Cursor keeps nothing of it but the name, which has the number.

## Why SwiftTerm

Both engines passed almost every try, so the rest decided:

- **Speed and memory.** It switches sessions in 15.8 ms against 27.1 ms (p95), and the app takes 70 MB
  against 178 MB. The target is 100 MB.
- **Keys and answers are told apart.** Ghostty sends both the same way, so the mere answer of a terminal could
  pass for the user and take the size from another client.
- **No key is lost.** Ghostty lost a Return typed right after a dead key, and Ctrl+C after a selection in
  Claude Code.

Ghostty was better at one thing, the end of a drag. The throughput of both is far above what agents print.

The tries and the figures are in [measurements.md](measurements.md).

## Tickets

Decided on 22 December 2026.

- **No key reaches a session while the tickets are on screen.** Going to them stops the typing, and the terminal stays under
  them, since taking it out would change its size. Whatever shows a session comes back to the agents.
- **Return or a double click opens the page of the ticket.** « Ouvrir dans GitLab » is in its title bar and in the menu of a right
  click.
- **A merge request is beside a ticket only when its description says that it closes it**, as GitLab reads it. The name of its
  branch is not enough. Only open ones are shown, and the newest when there are several.
- **« Actifs » is in progress, in review, and contradictory labels**, since these say that work has started.
- **In a group, the most urgent comes first, then the one updated last.** The date is the one of the last update.
- **Filters: any choice of a kind will do, and every kind must match.** They are kept for each space with the folded groups, on
  this Mac, beside the project of the space. Another project clears them.
- **The board shows the tickets of the list, with the same filters.** The choice between the two is kept for each space, and so
  are the folded groups, which they share.
- **The columns go from the backlog to done**, in the order of the work. A status without a ticket keeps its column, so that the
  others stay in place. Contradictory labels have one only when there are some.
- **A hidden column is only off the board.** Its tickets still count in the total, and the button of the columns is lit until
  they are all back.
- **« Mes tickets » needs the account of the token**, which GitLab gives with the right « read_api ». When it does not, the list
  says so rather than show nothing.
- **The list stays under the page of a ticket**, so that going back finds the same place. A link to another ticket opens over the
  first one, and each step back closes one.
- **A link opens in Pavonis when it leads to a ticket or a merge request of the list.** Any other page of the web opens in the
  browser, such as a ticket closed too long ago to be read.
- **The page shows the comments that people wrote**, not the changes that GitLab notes by itself.
- **Every merge request that closes the ticket is on its page**, also the merged ones. The branch is the one of the newest open one.
- **Only images of the project are downloaded.** Another server would learn who reads the ticket, so its image is a link.
- **The sidebar shows the epics or the milestones, never both**, and its title says which. Milestones show when no open epic has a
  ticket of the project: epics need a paid plan.
- **Only open ones are shown, when a ticket of the project that is open or was closed in the last 90 days is in them.** Epics
  belong to a group, so many are about other projects. The first one due comes first.
- **All their tickets of the project count, also those closed long ago.** Pavonis asks for these one epic at a time, else the progress
  would go backward after 90 days. They are in the list too, without their merge requests when these are as old.
- **An image in the description of an epic is not shown**, only its place: the group keeps it, and Pavonis reads files of the project.
- **Tickets of other projects and of child epics do not count.** Pavonis cannot open them. The tooltip of the progress names the project.
- **The status of an epic comes from its tickets:** « Backlog » when none has started, « Terminé » when all are done, else « En cours ».
- **The person is the one who created the epic**, as the API that Pavonis reads names no other. A milestone has none.
- **« Voir la liste » replaces the filters of the list by one on the epic.**
- **Pavonis opens on the agents**, never on the tickets: what waits for the user comes first.

### Inbox

Decided on 24 December 2026, on a fake server and the documentation of GitLab.

- **The to-dos of GitLab come first**: mentions, reviews, assignments, failed pipelines. GitLab makes none for a plain comment or for a
  pipeline that passed, so Pavonis reads these in the events and the pipelines of the project.
- **A comment counts on a ticket or a merge request that the user wrote or is assigned to.** One that a to-do already names shows once.
- **A pipeline that passed counts on a merge request that the user wrote**, the newest one only. It is read from the start: it asks nothing.
- **Each space has the inbox of its project**, not the to-dos of other projects.
- **What is read stays on this Mac.** Marking a to-do as done would change GitLab, which only the user may ask for. What is done in GitLab
  is read here, and so is a comment that the user answered later.
- **Choosing an entry reads it.** The first one, shown when the inbox opens, stays unread until then. A right click changes that, or reads all.
- **Every pending to-do shows, whatever its age.** The rest goes back 14 days.
- **A merge request leads to the ticket that it closes**, else to its own page. What Pavonis does not list opens in the browser.
- **It is read with the tickets**, at the same pace, and kept with them. A token that may not read the to-dos still shows the tickets.
- **When the server fails on one of its lists, the rest shows**. That list stays as it was last read, the inbox says that it may be
  incomplete, and the bottom of the sidebar too. A refused token, a rate limit or a lost network still stops the whole reading, as it is not
  about one list. So does a failure of the lists of the tickets, the merge requests or the epics.
- **Pavonis sends no notification of macOS.**

## The ticket of a session

Decided on 22 December 2026. The rule is `TicketChoice`.

| What was compared | Good | Not enough alone |
|---|---|---|
| The branch of the folder | Nothing to do, and it follows the work | A number can mean something else |
| A label set at the start | Certain | Only for an agent started from a ticket |
| A choice by hand | Certain | The user has to think of it |

- **A label of the session comes first, then the branch.** The label is `pavonis.ticket`, with the host, the project and the number.
  A choice by hand writes it, and so does an agent started from a ticket. Core keeps it, and « Relancer » does too.
- **The branch counts only in a repository of the project of the space:** its remote `origin` must have the same host and the same
  path. A fork, an SSH alias or another host for SSH gives no ticket, so the user chooses it.
- **The number starts the last part of the branch and a word follows it**, as in `feat/1842-refund`. GitLab names a branch made
  from a ticket `1842-refund`. A number alone counts only after `ticket/` or `issue/`. A date, a version and what is under `release/` do not.
- **The ticket must be in the list of the space.** Else nothing is shown, also for one chosen by hand.
- **One case stays wrong:** `fix/404-page` shows #404 when the list has that ticket. Nothing in the branch tells the two apart.
  « Retirer le ticket » corrects it.
- **A removed ticket stays removed**, and a chosen one stays chosen, whatever the branch becomes. « Suivre la branche » ends that.
  In a space with another project, a chosen ticket shows nothing, not even that of the branch.
- **« Agents liés » lists the agents of the space on screen**, not its terminals.

### Beside its terminal

- **The number in the header opens the ticket beside the terminal**, and ⌃⌘T does too. The page of the ticket is in the menu
  « Ticket » of the session.
- **Hidden until the user asks, then remembered for each session**, in its label `pavonis.panel`. Core keeps it, and « Relancer »
  does too. Showing or hiding it needs the core. The panel goes when the session has no ticket any more, and comes back with one.
- **The panel opens without an animation**, so that the program gets its new width once. The line that the user reads stays the
  first one, unless a narrower terminal pushes it out of the 500 lines that the terminal keeps.
- **It takes half of the room, up to 347.5.** The smallest window leaves 25 columns to the terminal beside it.
- **It never takes the keys by itself.** A click on its text does, to copy it. Hiding it gives them back to the terminal.
- **A link to another ticket opens the page of that one**, since the panel is about the session.
- **The comments are read again when the ticket opens there and after each reading of the project.** The last ones stay until the
  answer, and after a failure.
- **« Ticket + terminal » shows the agent that is on screen when it is on the ticket**, else the first one of the list.

### An agent started from it

Decided on 22 December 2026, on git 2.54.

- **Each agent gets a git worktree and a branch of its own**, so that two agents never share a folder. The worktree is beside the
  repository, `web-1842` for `web`, and the agent starts at its top. The sheet shows the folder, the branch, the start, the command
  and the message, and all can be changed.
- **The branch is named as GitLab does**, `1842-autoriser-le-remboursement-partiel`: GitLab then links its merge request to the
  ticket.
- **It starts from the default branch of `origin` as last fetched**, else from the branch of the repository. Pavonis never fetches:
  that would need the network and the user's keys.
- **A second agent on a ticket gets another name**, with `-2` on the folder and the branch, and the sheet says so. A branch or a
  folder typed by the user that exists is refused.
- **Uncommitted changes in the folder of the space stop nothing**, since the agent works elsewhere. The sheet says that they will not
  be in the new folder.
- **All or nothing.** Everything is checked before git changes anything. When git refuses, or the core does not find the program, the
  folder and the branch are taken away again. When the connection is lost at that moment, they stay, as the agent may be running.
- **The first message holds the title, the address and the description of the ticket**, not its comments. It is an argument of the
  program, so « Relancer » sends it again. Each known agent takes it in its own way, from the table of `AgentProgram`.
- **The session knows its worktree** by its label `pavonis.worktree`. Pavonis removes only a folder that has this label.
- **Closing the session offers to remove the folder**, never the branch, so commits are safe.
- **A folder with work not committed is never removed.** That is a changed file, a new one, or commits that no branch holds. Neither
  is one where another session runs, or one that git cannot read. Pavonis never uses `--force`, and looks again once the program has
  ended.
- **Files that git ignores go with the folder**, as with git itself: else `node_modules` would keep every folder.

## The files of a session

Decided on 22 December 2026.

- **The page is about the shown session**, in place of its terminal. It starts at the top of the git worktree, else at the folder.
- **Read only.** Agents and editors change files, and Pavonis shows the result.
- **A folder is read when it opens.** Reading the whole tree first would make a big folder wait, and in the home folder macOS would
  ask for permissions. So the search uses git's own list, or outside git a walk that stops after 20,000 files.
- **Folders that hold changes open by themselves**, the first time and up to 50 changed files, until the user opens or closes one.
- **What is open is kept for each session until Pavonis quits**, never on disk.
- **The disk is watched only while the page is on screen.** Changes of files that git ignores cause no reading, so a build costs
  nothing. `git status` runs without its optional lock, so it never stops a command of an agent.
- **A deleted file stays in the tree** with its mark until it is committed.
- **When a file changes, the reader keeps their line** and their selection.
- **The first 2 MB of a longer file are shown**, and its text cannot be copied with the button, as it would not be whole.
- **No colors above 500,000 characters.** The window waits while a file is laid out. On a MacBook Pro M5 Pro this took
  about 0.3 s at that limit, and 0.6 s at twice as many.
- **The colors come from a small reader of our own**, with one table for each language, and no dependency. It does not understand
  the code: a quote in a regular expression of JavaScript, or an apostrophe in a heredoc, can give wrong colors after it.
- **A Git submodule is one row**, and a commit made in it shows at the next change of the folder.

## The changes of a session

Decided on 23 December 2026.

- **The page compares the folder with the commit where its branch left the base branch**, so it holds what is committed, what is
  not, and new files that git does not ignore. What others added to the base since then does not show.
- **The base is the default branch of `origin`**, else the branch of the main worktree, else `main` or `master`. It is never the
  branch of the folder itself. Without any, the page shows what changed since the last commit.
- **Nothing is fetched.** The base is as old as the last fetch.
- **The diff is the one of `git diff`.** The user's choice of algorithm is kept. Settings that change the shape of the answer, such as colors, prefixes or an
  external tool, are not used, as Pavonis could not read it.
- **Git works on a copy of the index**, thrown away after. New files must be in an index to be compared, and `git diff` alone
  can write the index of an agent at work.
- **A commit is compared with its first parent**, so a merge shows what it brought to the branch.
- **The page has the whole window**, as on its board. The sidebar hides, and comes back with the terminal.
- **Read only.** The keys never go to the session, and a copy holds the code without the numbers, the signs and the headings.
- **The first 2 MB of a diff are shown, and no colors above 500,000 characters**, as for a [file](#the-files-of-a-session).
- **The removed and the added side of each part are colored apart.** Only the lines of the diff are read, so a comment opened above
  them is not known.
- **When the disk changes, the reader keeps their line.** A new read waits for as long as the last one took, 5 s at most, so a
  big repository does not keep the Mac busy.

## What is read in a review

Decided on 23 December 2026.

- **What is read is a version of a file's diff**, known by a fingerprint of git's answer. Any change to the file makes it « à
  relire », and so does a new base of it. A commit of what was already read changes nothing.
- **The version on screen is the one marked.** When an agent writes the file just before V, the new version is still to be read.
- **Every version read is kept**, so going to another branch and back, or undoing a change, asks for nothing again.
- **It belongs to the folder**, not to the branch or the session: two sessions in one folder share it, and an agent that makes a
  branch from work already read loses nothing. So a file read on one branch says « à relire » on another one of the same folder,
  when it is not the same there.
- **It stays on this Mac**, in one small file for each folder under Application Support, separate for each core. Nothing removes
  it when the folder is deleted.
- **« Relu et suivant » goes to what is left**, then round from the top. J and K go to the neighbours and stop at both ends.
- **A mark made by mistake is taken back** with a click on the check of the file in the list.

## The guide of a changed file

Decided on 23 December 2026, on Claude Code 2.1.357 and Codex 0.179.0.

- **A guide is written only when the user asks**, as it uses their quota. Opening the page or its « Guide » tab starts nothing.
- **It is about one version of a file's diff**, known by the same fingerprint as [what is read](#what-is-read-in-a-review), and only
  shown beside that version. One that comes after the file changed again is kept for the version it was asked for.
- **The agent gets the text, not the folder**: the diff of the branch, the subjects of its commits and the ticket. With the folder, it
  could speak of code that changes under it. The price is that it does not know the code around the diff.
- **It has nothing to change the code with.** It runs once, without a session, in an empty folder. Claude Code has no tool and runs in
  its safe mode, without hooks, plugins or MCP servers. Codex runs in its read-only sandbox, without its shell, apps, plugins and
  hooks, and Pavonis turns off each MCP server of the user by its name. OpenCode and Copilot are left out until they can be held
  the same way.
- **The sign-in, the model and the settings are those of the user**, and none is changed.
- **A point keeps its place only on a line of the diff.** Each line is given to the agent with its name, L9 or A8 for a removed one.
  Points on any other line are not shown, and the guide says how many.
- **The comparison with the ticket is about the whole change.** When another file or the ticket changes, it gives way to a
  sentence that says so, and the rest of the guide stays.
- **Not above 200 KB of diff for the file.** The other files share 200 KB, and the agent is told the names of those left out.
- **Guides stay on this Mac**, one small file for each folder under Application Support, beside what is read.

## The quota of the agents

Decided on 27 December 2026.

- **The program itself is asked, never the server.** `claude -p /usage` gives the report of its `/usage` screen as data, and
  `codex app-server` answers `account/rateLimits/read`. Neither uses a token. Pavonis reads no sign-in, no Keychain item and no file
  of theirs, and nothing of Herdr's.
- **Not the status line of Claude Code**, which also has these figures: it would mean changing the user's settings, and it only speaks
  while a session works.
- **Both answers can change.** Claude Code calls its report experimental, and so does Codex its server. An answer that cannot be read
  shows « Quota illisible », not a wrong figure.
- **Only the programs that have a live agent are asked**, in any space. Without one, nothing starts and nothing shows.
- **Every five minutes, and every thirty while the window is hidden**, as each reading starts the program for about two seconds. The
  figure can be that late.
- **After a failure the last figures stay, with their hour.** A window whose reset has passed is taken away at the next reading.
- **An account without windows, such as an API key, shows nothing.** Claude Code gives the same empty answer when it could not get
  them, so nothing shows then either.
- **Claude Code runs in safe mode and in one empty folder**, without the hooks, plugins and MCP servers of the user.
- **Yellow from 75 % and red from 90 %**, never the orange of an agent that waits.

## The conversation of an agent

Studied and decided on 27 December 2026, with Claude Code 2.1.358, Codex 0.179.0, OpenCode 2.6.6 and core 0.1.23. The three
programs were real and the models were made up, so no quota was used. The user has yet to say if they want to read this way.

- **Yes, as a second way to read a session, never in place of its terminal.** The agent runs in its terminal as today, and the page shows
  the same session. So nothing is lost: what the page does not have is one click away. The terminal stays the first thing shown.
- **Claude Code first**, as it is the agent that Pavonis proposes, then answering from the page, then Codex and
  OpenCode. Each step waits until the one before has been used: if the user stays in the terminal, the rest is not made.
- **Claude Code is read through its hooks**, which Pavonis gives it with `--settings` when it starts it. They are documented, add to
  those of the user, and change no file of theirs. A session started by hand has no hooks, so it has only its terminal.
- **Neither the transcript files nor the screen are read.** Claude Code calls the format of its transcripts internal, and says that it changes
  between versions.
- **Never `claude -p` in place of the terminal.** It gives everything as data, but the session has no terminal then. With both open on one
  session, messages can be missing later, says its documentation.
- **Codex and OpenCode are read through their server.** Their terminal is already a client of it, and a second one can join.

What was tried, with a script joined to a session that was open in its terminal:

| | Claude Code, hooks | Codex, `app-server` | OpenCode, its server |
|---|---|---|---|
| Text while it is written | yes, line by line | yes | yes |
| Tools and their result | yes | yes | yes |
| What was said before | no | yes | yes |
| A tool refused by the script | yes, the terminal follows | yes, the terminal follows | yes, the terminal follows |
| A question with choices, answered by the script | yes, the terminal follows | not tried | not tried |
| A message sent | through the core | yes | yes |
| Stop | through the core | yes | not tried |
| How full the context is | no | yes | not looked at |
| Its maker calls it | documented | experimental, for its command | experimental |

What it costs:

- **No quota**: nothing more is asked of a model.
- **Claude Code starts a small program for each event**, and for each line of text. An answer of 60 lines took 10.2 s with and without
  them, three times each. The made-up model writes slowly, so a faster one could show a delay.
- **The hooks run side by side**, so a tool can come before the text written just before it. The page has to put them back in order.
- **A journal on this Mac for each session**, with what the tools read, as Claude Code keeps already.
- **A server of Codex takes 160 MB**, and updates itself while it runs: 0.179.0 became 0.180.0 during the study.
- **The server shared by the terminals of Codex does not say which conversation each one shows.** A server for each session does.

![The same session in its terminal and as a conversation](design/conversation-trial.png)

The terminal is a picture of Pavonis. The conversation is a throwaway page of the study, made from what the hooks gave for that session.

### Its page

Decided on 27 December 2026, with Claude Code 2.1.358.

- **A button of the header goes from the terminal to the conversation and back**, and ⇧⌘L does too. A session opens on its terminal.
- **The page only read at first.** It is now [answered and written to](#answering-from-its-page) too.
- **The session stays open to type in under the page**, unlike under the other pages. Going back to watching gives the grid its old
  size, so its program would draw itself again at each look. The page takes the keys, and nothing reaches the terminal.
- **Pavonis adds `--settings` to a command that starts `claude`**, with a file of its own that holds only the hooks.
- **A command with its own `--settings` is left as it is.** Claude Code only reads the last one, tried both ways, so ours would take
  away the user's. That session has no journal, so it has no button.
- **A session without a journal has no button**, such as one started by hand, by an older Pavonis or by `env` or a script.
- **One journal for each launch**, `<uuid>.jsonl` in `Application Support/Pavonis/Conversations/<core session>`, which only the user can open.
  Core keeps its name in the label `pavonis.journal`. « Relancer » starts another one.
- **A journal is removed with its session.** One that no session names, left while Pavonis was closed, is removed at the next
  connection. The journal of a session that has ended stays as long as its row.
- **A hook is one short zsh command that writes one line at once**, so that hooks side by side never mix. It says nothing and
  always succeeds, also when the journal cannot be written. Claude Code does not wait for it, except at the end of a session, so
  that this end comes before the start of the next one.
- **What the hooks cost was measured**: 40 tools and 41 texts took 4.7 s without them and 5.2 to 5.5 s with them, three times each, with a
  made-up model that answers at once. That is about 5 ms for each event.
- **`PreCompact` and `PostCompact` are not used**: Claude Code writes in the terminal that they ran.
- **A text goes before the tools that started within the second before it**, unless they were over by 50 ms: a hook of a tool was
  written up to 11 ms before the one of the text that announces it.
- **`/clear` opens an empty conversation, and `/resume` one that this journal may not have.** The page then says at its top that the start
  is in the terminal. `/branch` goes on from the conversation that it leaves. The copy that `/fork` runs in the background is not shown.
- **A sub-agent is one row, with the number of its tools.** Hooks do not give what it writes.
- **What a tool said is cut after 10,000 characters**, and the page draws the last 60 blocks, then more when asked.
- **What hooks do not give is not on the page**: commands typed with `!`, the output of slash commands, and a tool that Claude Code
  refuses before it runs, such as a change whose text is not in the file.
- **An image that the agent reads is in the journal**, so a journal with many of them is large.

### Answering from its page

Decided on 27 December 2026, with Claude Code 2.1.358 and core 0.1.23. What it does was seen with the real program and a made-up
model. Its documentation does not say that the terminal asks while a hook runs, so a new version can change it.

- **The hook of a permission waits for the page.** The terminal asks the same thing meanwhile, and the first answer counts. After an answer
  from the page, the terminal goes on by itself.
- **Pavonis lets go of a hook when the terminal answered first.** Claude Code does not stop it. The status of the core says that the agent
  no longer waits.
- **Without Pavonis, the hook ends at once** and the terminal asks as usual. They meet at a socket beside the journals, `answers`, which is
  only there while Pavonis runs. A question asked while Pavonis was closed is answered in the terminal.
- **An answer names its question.** Each hook has its own connection, so an answer cannot reach the next question.
- **« Refuser » is the « No » of the terminal**: it stops the agent, which then waits for a message. A refusal that lets it go on writes no
  event, so the page would not know.
- **« Autoriser » is for this time only.** « Always allow » stays in the terminal.
- **The requests of sub-agents stay in the terminal.** While their hook waits, the terminal shows nothing, so nobody there could answer.
  For the same reason, a hook is let go when the core does not say within 2 seconds that the agent waits.
- **Several requests at once stay in the terminal too**, such as two files read side by side outside the folder. It shows them one by one and
  says « 1 of 2 », but neither the hooks nor the status say which one is there.
- **A request of more than 10,000 characters stays in the terminal**, as the page would not show its end.
- **Plans stay in the terminal**, as approving one also chooses a mode. So does an answer in the user's own words.
- **A message goes through the core**, as the notes on changes do. The core pastes it after what is typed in the terminal and sends both as one.
  So Pavonis first looks at the field of Claude Code on the screen, and sends only when it is empty. This is the only thing that it reads
  there. When it does not find the field, it sends nothing and says so.
- **« Arrêter » presses Esc through the core.** What is being written on the page stays.
- **An agent started by an older Pavonis keeps its old hooks** until it is started again: its questions are answered in the terminal.

### Codex and OpenCode

Decided on 28 December 2026, with Codex 0.179.0 and 0.180.0, OpenCode 2.6.6 and core 0.1.23. The programs were real and the model made up.

They are read in the same page, with the same buttons. What Pavonis adds is for the sessions that it starts: it changes no file of the user, and
one started by hand has only its terminal.

**Which conversation is on screen**

- **Codex gets a server of its own for each session.** The server that its terminals share does not say which conversation each one shows. A small script,
  `codex` in the folder of the journals, starts `codex app-server` on a socket there, then the terminal of Codex on it with `--remote`.
- **It is the conversation that this terminal started, took up again or marked as read last.** The server tells it as it happens, so Pavonis listens to each
  live Codex. When it comes later and several are open, it does not guess: the page says so until the terminal says more.
- **OpenCode gets a plugin of its terminal**, `opencode/tui.js` in the same folder. The plugin asks OpenCode which session is on screen, and writes that session in
  the journal. Its server cannot say it: going from one tab to another tells it nothing.
- **So the address and the password of the server of OpenCode are not needed.** The plugin uses the connection that its terminal has.
- **The plugin is named in `OPENCODE_CLI_CONFIG_CONTENT`**, a documented variable. A list there takes the place of the one of the user, so with plugins in
  `cli.json` OpenCode is left as it is, and has no button.
- **Some options of Codex keep it as it is too**: those that need another server, such as `--remote` and `--add-dir`, and `--profile`, which `--remote`
  ignores without a word. The script gives `-c`, `--enable` and `--disable` to the server as well, else some of them do nothing.

**When a program changed**

- **The page says why in place of the conversation**, with the version and « Voir le terminal ». It does so when an answer does not have the form that Pavonis knows, when the
  server of Codex does not start, and when OpenCode has written nothing after 20 seconds.
- **A kind of tool that Pavonis does not know is only a row with its name**: the rest can still be read.
- **Without its server, Codex runs in its terminal as usual.** The script then starts it without `--remote`.
- **The server of a session does not change while it runs**, as it is not the one that updates itself.

**Answers and messages**

- **Each answer names its question**, so an answer cannot reach another one. « Refuser » stops the agent, as for Claude Code.
- **A message to Codex goes to its server**, which has the mode and the model of its terminal: Plan mode was kept when tried. A command such as `/new` is refused
  there, as the agent would read it as a message.
- **A message to OpenCode is typed in its terminal by the core**, once the plugin says that nothing is typed there. Its server would not know the agent that was
  just chosen: with « Plan » on screen, a message given to the server was run by « Build », which can change files.
- **« Arrêter » does what Esc does in each terminal.** OpenCode then reads a message that was sent meanwhile. Codex can leave a command running, and its terminal
  says so with « 1 background terminal running ».
- **Whether the field of OpenCode is empty is not documented.** If that changes, the message is not sent and the page says so.

**When a session is closed**

- **The server of Codex ends with its terminal**, with the commands that it runs. Nothing goes on.
- **« Fermer » first stops the work of OpenCode.** Its server belongs to the user and would go on out of sight, while Pavonis says that the program is stopped. The
  server itself stays. Leaving OpenCode from its terminal is left as OpenCode does it.
- **What the page has read of Codex stays until the row goes.** If the page was never opened before the end, it says that it cannot be read.

**What it costs**

- **A server for each Codex session**, of 39 MB of memory of its own, 95 to 131 MB with what it shares. OpenCode gets no more programs.
- **The Codex sessions of Pavonis are not on the shared server**, so the other terminals of Codex do not see them live. They find them with `codex resume`.

![A Codex session that works](design/conversation-codex.png)

![A question of OpenCode](design/conversation-opencode.png)

These are the views of the app, drawn in a window that was not shown, with the real programs.

## The settings

Decided on 27 December 2026.

- **Each choice applies at once and is kept at once**, without « Enregistrer ». They are in the settings that macOS keeps for the app, for every
  core, as they are about the app and not about its sessions.
- **The width of the sidebar is kept by macOS**, which already does it when the edge is dragged. The menu moves that edge, so there are not two widths
  that could disagree.
- **The accent colors what was in the accent**: main buttons, switches, quota bars and the border of a field. The gradient of a chosen row stays
  grey, and the statuses keep their colors, which mean something.
- **The fonts are a short list**: Geist or San Francisco for the text, and JetBrains Mono, SF Mono or Menlo for the terminal. Files and
  diffs stay in JetBrains Mono.
- **Only the terminal has a size.** The sizes of the text are those of the boards, and every height is measured with them.
- **Another terminal size gives the program another grid** when the session is open to type in, as another window size does. A session that is only
  watched keeps its grid, and the settings stop the typing as every page does: there, a smaller size shows at once, and a larger one that does not fit
  shows when the user types again.
- **A sub-agent is an agent that an agent of the list started**, as the core says it. An idle one is hidden from the sidebar and from the activity
  page unless the setting shows it, as on the board. The shown session is never hidden, and the search still finds the others.
- **Closing goes back to what was there before the settings**, also from « Agents cloud ».

## Notes on the changes

Decided on 23 December 2026, on core 0.1.23.

- **« Continuer avec » is the only thing that sends.** One click gives all the notes as one message, and the button says how many
  first. No timer and no agent calls it. Without notes, it opens the terminal to type in it.
- **They go to the session of the page**, never to another agent of the same folder. A plain terminal gets none: a shell would run
  each line of them.
- **The core delivers the message**, with its `terminal.send`: it pastes the text in one piece, then presses Enter. It waits for the
  end of what the user is typing there, 60 s at most.
- **They follow the rule of a message** ([Claude Code](#the-conversation-of-an-agent), [Codex and OpenCode](#codex-and-opencode)). One
  function, `AppModel.deliver`, gives both, so they cannot differ. Notes never go with a half-typed text: Claude Code and OpenCode get
  them only when their field is empty, and Codex gets them through its server, which leaves its field alone. Else the notes stay, and
  the bar says why.
- **An agent whose field Pavonis cannot see gets no notes**, such as a Codex or an OpenCode started outside Pavonis.
- **An agent that waits for an answer gets nothing**, as the message could answer its question. Pavonis refuses, then the core, which is never
  forced.
- **Notes stay until the core says that they were delivered**, then they are removed. After a lost connection they stay, and Pavonis
  says to look at the terminal first. A note changed during the sending stays too.
- **Sending stays on the page**, so that the reader can go on.
- **A note is kept as it is typed**, in one file for each folder, beside what is read. So two sessions in one folder share the notes,
  and one never sends those that the other is sending.
- **One note for each line**, of a file as it is now. The diff of a commit takes none, as its lines can be gone since.
- **When the file changes, a note follows its line only when there is no doubt**: the same number with the same code, or the only line
  with this code. Else it is only in the list. The message gives the line as it is now, or says that the file changed since, and
  always the code.
- **A note on a file that is no longer changed is not sent.** It can be about another branch of the folder. The list says so.
- **Control characters are taken out of the message.** One in the code could end the paste, and what follows would be typed as keys.

## Merge requests

Decided on 23 December 2026, on a fake server.

- **The list has the open ones, then the merged ones that were updated in the last 90 days**, the last updated first. Those are
  the ones Pavonis reads.
- **What is missing is what GitLab says**, from `detailed_merge_status`. Pavonis does not guess it from the jobs or the approvals. A word
  that it does not know reads as a rule of the project.
- **The page is read when it opens, then every 15 seconds while the pipeline moves** or GitLab checks the merge. It stops when the
  page closes, when the pipeline ends or when a reading fails, which shows « Réessayer ».
- **The files are read again only after new commits**, as they are the longest part.
- **A merge request from a fork is not the one of a session**, even when its branch has the same name.
- **What the project does not show is said**, such as jobs hidden from this account. The rest of the page stays.
- **A job that may fail is not a failure**: it has its own icon and its own count. The jobs that failed come first.
- **A job opens in GitLab.** Its log is there, and Pavonis starts and stops none.
- **The ticket of a merge request is the one that it says it closes**, else the one that its branch names.
- **The diff is the one of GitLab, without notes.** The local changes of a session have them, and an agent to read them.
- **« Reprendre » shows the terminal of the agent that is on the ticket**, and is not there without one.

## Merge

Decided on 23 December 2026, on a fake server.

- **Only « Fusionner » merges**, on a second step that names the branch and its target. It is away from « Continuer », it has no
  key, and the focus is on « Retour ».
- **Only when GitLab says that it can be merged**, the project allows changes and the request is open. Else the sheet says what is
  missing. Pavonis never asks GitLab to merge later, when the pipeline ends.
- **The merge request is read again after the click.** When its state, commits, branches, title, description, pipeline or right to
  merge changed, nothing is sent and the user confirms again. Comments do not count.
- **The commit that the user saw goes with the request**, so GitLab refuses it when another one arrives in between. It has no such
  check for the target: a change of target in that short time would not be seen.
- **Nothing is sent twice.** After a failure the sheet says what is known, and the user confirms again.
- **The rules of the project hold**: its way to merge, and a squash that it always or never wants.
- **The message is the one GitLab writes by default.** When the project has a template, the field is empty and GitLab fills it.
- **What is chosen for the source branch is always sent**, also when it is to be kept. That this wins over the setting of the project
  comes from the documentation of GitLab and was not tried on a real one.
- **The page of the local changes has no merge**: what it shows may not be pushed.

## Changes of tickets

Decided on 22 December 2026, on a fake server.

- **Off for each project until the user turns it on.** A project that is replaced by another starts off again. While it is off, no
  control shows and no `GitLabWriter` can be made. Turning it off stops what was not sent yet.
- **Choosing prepares, a button sends.** A bar shows what will be sent, until « Envoyer » or « Annuler ». A comment and a new
  ticket have their own button. No agent and no timer calls them.
- **One prepared change for each space.** A change of another ticket takes its place, and nothing was sent.
- **The ticket is read again just before it is sent.** If it changed, nothing leaves: Pavonis shows what changed and asks. Someone
  can still change it between that reading and the write, as GitLab has no way to refuse then.
- **Only what the user changed is sent**, as labels to add and to remove, so that the labels of others stay.
- **A description that changed meanwhile is never replaced.** The ticked boxes are dropped, and the bar says so.
- **« Terminé » closes the ticket and leaves its labels.** The other statuses open it and swap the status label. A status that no
  label means cannot be chosen.
- **One person at a time.** GitLab allows several only on a paid plan.
- **The comments are read again before one is sent.** New ones are shown first, so that a comment whose answer was lost is not
  sent twice without the user seeing it.
- **Nothing is tried again by itself.** After a lost answer, Pavonis says that GitLab may have received it.
- **A typed text stays after a failure**, until Pavonis quits. It is not kept on disk.
- **« Rétablir » sends the values from before**, and deletes the comment that was just sent. A new ticket cannot be undone: only
  owners can delete one.
- **The ticket beside a terminal stays read-only.** It is there to be read while the agent works.

## GitLab projects

- Each space has its own project and label rules. Spaces on the same host share one Keychain item.
  Removing the project clears its cache. Removing the token affects every space on that host.
- Requests go over HTTPS and redirects are refused, to keep the token on the chosen host.
  Loopback also works over HTTP for the fake server.
- An image is the exception: a GitLab that keeps its files on another server sends there. Pavonis follows that one redirect over
  HTTPS, without the token. Images need GitLab 17.4 or later.
- Read all open issues and merge requests. Limit closed issues and merged requests to those updated in the
  last 90 days to bound the first download, plus every closed issue of an open epic or milestone. Read comments on demand.
- Keep the last successful snapshot under Application Support, separate for each core and space. Load it
  before asking GitLab. A failed refresh leaves it intact. On space selection or app activation, refresh after
  five minutes, or after 30 seconds for a failure. Respect a longer server delay for automatic retries.
