# Design

The 19 boards of the mockup approved on 20 December 2026. Their names, tickets and texts are made up.
The values live in [`Theme.swift`](../../Sources/Pavonis/UI/Theme.swift): a view never writes a color itself.

| Board | Milestone |
|---|---|
| [01 · Foundations](boards/01-foundations.png) | 1 |
| [02 · Components](boards/02-components.png) | 1 |
| [03 · States and interactions](boards/03-states.png) | 1 |
| [04 · Agents](boards/04-agents.png) | 1 |
| [05 · Conversation](boards/05-conversation.png) | 5 |
| [06 · Activity](boards/06-activity.png) | 5 |
| [07 · Tickets](boards/07-tickets.png) | 2 |
| [08 · Board](boards/08-board.png) | 2 |
| [09 · Ticket](boards/09-ticket.png) | 2 |
| [10 · Epic](boards/10-epic.png) | 2 |
| [11 · Inbox](boards/11-inbox.png) | 5 |
| [12 · Files](boards/12-files.png) | 3 |
| [13 · Code review](boards/13-code-review.png) | 3 |
| [14 · Merge request](boards/14-merge-request.png) | 3 |
| [15 · Settings](boards/15-settings.png) | 5 |
| [16 · Ticket beside its terminal](boards/16-ticket-terminal.png) | 2 |
| [17 · Cloud agent](boards/17-cloud-agent.png) | 4 |
| [18 · Cloud settings](boards/18-cloud-settings.png) | 4 |
| [19 · Cloud states](boards/19-cloud-states.png) | 4 |

The boards still say "Herdr / Deck" in places: the app is called Pavonis. The bar "Simulation" of boards 16 to 19 belongs
to the mockup, not to the app.

![The space selector, open](spaces.png)

## Statuses

![Board 03, then the window in color and in grey](statuses.png)

Each status has its words and an icon with its own outline, so that it can be told without its color. The icons are drawn
in [`StatusIcon.swift`](../../Sources/Pavonis/UI/StatusIcon.swift) on a 16 x 16 grid. The rule that chooses a status is in
[decisions.md](../decisions.md#statuses).

- In a row, only waiting, done and error have words in color. In the header, all have.
- « Session terminée » is not on the board: the program itself has ended. A plain terminal has no words.
- An agent row has two lines: its title with the icon of its status, then the words of the status and the program on the
  right. The folder is in the tooltip.

## Space selector

- The button is 42 high and shows how many answers are waiting, if any.
- The panel is 318 wide and opens 5 below the button. Its corners are 12.
- The search field is 46 high and ignores case and accents. A row is 54 high, with 4 between rows. The list scrolls
  after 302.
- Up and Down move the choice and go round at both ends, Enter takes it, Escape closes the panel.
- It opens on the current space, which has a check mark. After a search, the first result is chosen.
- Nothing found: “Aucun espace trouvé”. No agent running: “Aucun agent actif”, or “Terminal seul” without any agent.
- “Nouvel espace” opens the sheet that the app already has.

## Agents and sessions

![Board 04 and the window, with the same content](agents-and-sessions.png)

The board is on the left, the window on the right. What still differs:

- Other tickets bring what is not there: the « Tickets » tab (milestone 2), the [search](#search) at the top, the
  [cloud agents](#cloud-agents-in-the-sidebar) (milestone 4), the [activity](#activity), the [quotas](#quotas) and the [settings](#settings) at the bottom (milestone 5).
- The boards name Geist but were drawn with the font of macOS: their « l » has no tail, and their texts are up to 5 %
  wider. The window has the real Geist.
- The button that hides the sidebar is the one of macOS.
- The terminal is a real one: a cell is 8 x 18, so its lines are closer than on the board, and its letters 8 apart
  instead of 7.8. The card « Décision requise » and its buttons are not something a terminal can show.
- Status icons replace the dots.
- The second terminal has ⌘2. The board says ⌘6 without a rule that would give it.
- `refund.ts` is a terminal with that title. The board shows an open file, which has [its own page](#files) and no row.
- The colors of the window buttons are off because the window was in the background.

## Fonts

![The terminal in JetBrains Mono: accents, styles, box drawing, wide characters](terminal-font.png)

Geist for the text and JetBrains Mono for the terminal, the footer and the shortcuts. `Typeface.swift` is the only place that
names them. Both are under the SIL Open Font License 1.1, which lets an app ship them with their licence.

## Header and footer of a session

The picture above shows them, in a session open to type in. What still differs:

- The button of the [conversation](#conversation) came with #146. The picture was taken before « Modifications », which is [below](#code-review).
- « Contexte 61 % » and « Mode plan » are left out: Claude Code does not say them. See
  [decisions.md](../decisions.md#header-and-footer).
- « Lecture seule » is not on the board, which shows a session to type in.
- The header is 52 high, as macOS makes it, and not 44.
- A status icon replaces the dot.
- The picture was taken before the ticket number (#18), which is [below](#ticket-of-a-session).

Sizes in points, measured on board 04. They live in `Theme.Bar`. The footer is 44 high, with a line 21 from each side.

## Large grids

A grid too large for the window is shown at 10 points and scrolled, with the cursor in view (#40). No board shows one. This
is a watched session of 200 x 120 in a window of the default size:

![A watched session of 200 x 120, at the end of its output](large-grid.png)

## First launch and empty space

![Board 03, then the window: empty space, no space, no agent found, core that does not start](first-launch.png)

The board is on the left, the window on the right. Sizes live in `Theme.Card`. What still differs:

- The agents found on this Mac are above the buttons, so that one key starts the right one.
- The board has no card for a missing space, a Mac without an agent or a core that does not start. They take the look of
  its two cards.
- The buttons are flat, and the icon of the terminal is the one of macOS.

## Lost connection

![Board 03, then the window: no session shown, core that does not answer, lost connection](lost-connection.png)

The board is on the left, the window on the right. The last screen stays under « Connexion interrompue ». « Ouvrir les
réglages » is left out: no setting is about the connection. When each card shows is in
[decisions.md](../decisions.md#lost-connection).

## Rows of the sidebar

Sizes in points, measured on board 04, for a sidebar 264 wide. They live in `Theme.Row`, and a test checks them in a window
that is not shown.

- A row is 10 from each edge. An agent row is 50.5 high and a terminal row 32, 4 apart. Corners are 10.
- A section title is 16 above its first row and 24 under the last row of the section before.
- A program that is not one of the four with a logo gets a small robot. So does every agent in an app [made to be shared](#terms-of-the-logos).
- A terminal has ⌘1 to ⌘9 on the right, for the first nine of the space. An ended one says « Session terminée » instead.
- An answer that waits in a row out of sight is shown by a hint over the top or bottom edge of the list. It never moves a row.

![The hint, then the list after a click on it](waiting-out-of-sight.png)

### Terms of the logos

Read on 21 December 2026, for #25. The files come from [Lobe Icons](https://github.com/lobehub/lobe-icons), under the MIT
licence, which is shipped in `Licenses/Lobe Icons`. That licence covers the drawings, not the trademarks. **No owner
plainly allows a bare logo in another app**, so `scripts/release.sh` takes them out and the robot replaces them. See
[Sharing](../decisions.md#sharing).

| Logo | What its owner says |
|---|---|
| Claude Code | The name in plain text is fine. Any other use of names and logos [needs written permission](https://code.claude.com/docs/en/legal-and-compliance). |
| Codex | Only under [OpenAI's terms](https://openai.com/brand/) or with its permission, and never to imply an endorsement. |
| Copilot | [GitHub](https://brand.github.com/foundations/logo) lets a permitted logo show an integration, but not in another color. Ours is in another color. |
| Cursor | Not used. The cube of the boards is a symbol of macOS. |
| GitLab | Not used. [GitLab](https://handbook.gitlab.com/handbook/marketing/brand-experience/trademark-guidelines/) says that it will generally refuse it in the interface of a product. A tag replaces the one of the boards. The pictures below that show it were taken before. |
| OpenCode | [Badges](https://opencode.ai/brand) are for a README, docs or a website. An icon in an app is not mentioned. |

## What the app does beyond the mockup

- The sidebar lists the sessions of the chosen space only. Choosing a space shows its last session, to watch it.
- "Hors espace" is a row of the panel, last, with a grey mark and a tray. It is there only while it has sessions, and
  has no menu.
- "Sessions" has a `+` too, for a new terminal. Both sections are always there, even empty, so that both `+` are.
- A space without a session says "Aucune session" in the selector.
- Each row has a "…" menu with the actions of the space, shown on the chosen row. The button has the same menu on a
  right click.
- The color of a mark comes from the position of the space in the list, so two neighbours never share one.
- Hovering chooses a row only when the mouse really moves, so that the keys can scroll under a still mouse.

## What differs from the mockup

- The boards write ⇧S for the spaces. It is ⇧⌘S: a terminal needs the letter.
- The menus, the alerts and « À propos de Pavonis » keep the look of macOS.
- Only the pictures of [agents and sessions](#agents-and-sessions) and of the [terminal](#fonts) have the fonts of the boards. The
  others were taken before #63.
- Status icons replace the colored dots.
- The space selector says « 2 réponses attendues », like the rows, instead of « 2 en attente ».
- The mockup has no color for an error among its foundations: `#ED9399` is the red of its code review.
- What a board shows and the app does not have yet comes with its milestone: see [plan.md](../plan.md).

## Tickets

![Board 07 and the window, with the same tickets](tickets.png)

The board is on the left, the window on the right. Sizes live in `Theme.Tickets`. What still differs:

- Other tickets bring the inbox (#82) and the [search](#search). The [merge requests](#merge-request) came with #77. « Nouveau ticket » and the `+` of a group
  show once [changes are allowed](#changes-in-gitlab). The star, the bell, the display options of the list and « Brief » have no feature yet.
- Without them, « Vues » is higher in the sidebar and the buttons of the bar are more to the right.
- The picture was taken before the board (#67), which added « Tableau » and the button beside the filters, and before the
  epics (#69).
- The header is 52 high, as macOS makes it, and not 44. The top of the sidebar is 6 lower, and the bar is closer to the line.
- Icons are those of macOS, except the statuses and the merge request, which are drawn as on the board.
- The lit row, #1842, is under the mouse.

![Three filters, a folded group, no result, no project](tickets-states.png)

- The names of the filters stay beside their button, with a cross to clear them. In the first picture, the icon of the merge
  request is an older one.
- Labels that contradict each other make a group of their own, « Statuts contradictoires », with a "!" in its hexagon.
- Under 720 wide, the type, the project and the merge request keep only their icon.

## Board of the tickets

![Board 08 and the window, with the same tickets](tickets-board.png)

The board is on the left, the window on the right. Sizes live in `Theme.Board`. What differs in the [list](#tickets) differs here
too, and:

- The `+` of a column shows once [changes are allowed](#changes-in-gitlab). Until then, the button that hides the column takes
  its place.
- « ‹ » is dim because nothing is before the first column. The fourth column, « Terminé », is on the right, out of sight.
- The icon of « Tableau » is the closest one of macOS.

![A folded and a hidden column, every column hidden, 1,000 tickets at the last column, the smallest window](tickets-board-states.png)

- No board shows a folded column. It is a strip 44 wide, with its title written downward.
- A title takes two lines at most, and its card grows with it.
- No scroll bar is shown. In the smallest window, « Tous les tickets » is cut in the bar.

## Page of a ticket

![Board 09 and the window, with the same ticket](ticket.png)

The board is on the left, the window on the right. Sizes live in `Theme.Page`. What differs in the [list](#tickets) differs here
too, and:

- The menu that changes the status shows once [changes are allowed](#changes-in-gitlab). The picture was taken before « Lancer un agent », which is
  [below](#an-agent-started-from-a-ticket).
- The branch has a title of its own when no agent is above it. The picture was taken before « Agents liés » (#18), which is
  [below](#ticket-of-a-session).
- The button beside the one that copies opens the ticket on GitLab.
- « Type » is not on the board. « Échéance » shows when the ticket has one.
- The second name over the title is the milestone. The board does not say what it is.
- People have their whole name, and a comment that is not from today has its day.

![Every element of Markdown in two pictures, the smallest window, GitLab that fails](ticket-states.png)

- Under 620 wide, the properties are under the title.
- An image that cannot be read keeps its place and its description. A comment that cannot be read is counted at the end.
- The scroll bars show because this Mac always shows them.

## Ticket of a session

![Boards 04 and 09, and the window](session-ticket.png)

The boards are on the left, the window on the right. The picture was taken before the ticket beside its terminal (#19), which
added the icon beside `#1842` and « Ticket + terminal ». What still differs:

- The labels had no meaning in this project, so the ticket is in « Backlog » and shows all of them.

![The search for a ticket, and the smallest window](session-ticket-states.png)

- No board shows the sheet. It opens from the menu « Ticket » of a session, on the ticket that the session has.
- A long title is cut, never the number.

## Ticket beside its terminal

![Board 16 and the window, with the same ticket](ticket-terminal.png)

The board is on the left, the window on the right. Sizes live in `Theme.Panel`. What differs in the
[header and the footer](#header-and-footer-of-a-session) differs here too, and:

- The picture was taken before « Lancer un agent », which is [below](#an-agent-started-from-a-ticket). The [cloud
  agents](#cloud-agents-in-the-sidebar) of the sidebar came later.
- The status of the session stays in the header. A terminal cannot show the cards of the board.
- The description is whole. The board shows its first paragraph.
- « API » is a label of the ticket that the board leaves out.
- People have their whole name, and a comment that is not from today has its day.

![The page of the ticket, the smallest window, GitLab that does not answer](ticket-terminal-states.png)

- « Ticket + terminal » is on the page of a ticket that has an agent, as on board 09.
- No board shows a small window: the panel and the terminal share the room.

## An agent started from a ticket

![Boards 09 and 16, and the window](ticket-agent.png)

The boards are on the left, the window on the right. Sizes live in `Theme.LaunchAgent`.

- The gear beside « Agents liés » comes with the cloud agents (#79).
- The tickets differ, and the agent of the window is a script that prints what it was given.

![The sheet, a branch that exists, a folder that can be removed, a folder that is kept](ticket-agent-states.png)

- No board shows the sheet nor the questions. The sheet follows « Nouvel agent ».
- In the smallest window, the button of the title bar keeps only its robot.

## Page of an epic or a milestone

![Board 10 and the window, with the same tickets](epic.png)

The board is on the left, the window on the right. Sizes live in `Theme.Goal`. What differs in the [list](#tickets) differs here
too, and:

- « Ajouter un ticket » shows once [changes are allowed](#changes-in-gitlab). « Epics » has no `+`: Pavonis does not create epics.
- GitLab has one title for an epic. The board has a short one in the sidebar and a long one on the page.
- The most urgent ticket comes first, as in the list. The board follows the dates.
- The person has their whole name.

![A milestone, an epic of 600 tickets, the smallest window](epic-states.png)

- A milestone has no person, because GitLab does not say who created it.
- With many tickets, the bar has one part for each status.

## Changes in GitLab

![Board 09 and the window, with a change that is ready to send](ticket-writing.png)

The board is on the left, the window on the right. Nothing of this shows until the project allows changes. Sizes live in
`Theme.Change`, `Theme.NewTicket` and `Theme.Page`. What differs from boards 07 to 10:

- No board shows the bar that says what will be sent, the comment field, the sheet of a new ticket, nor the `+` of the labels.
- The person has a menu like the one of the status. A long name is cut there, and whole in its tooltip.
- « Terminé » has no `+`: a new ticket is not done.
- A strip on the right of the comment field was taken out after this picture.

![The board with its `+`, the new ticket, a ticket that changed meanwhile, GitLab that does not answer](ticket-writing-states.png)

- When the title of the window would have less than 200, « Nouveau ticket » keeps only its `+`.

## Files

![Board 12 and the window, with the same files](files.png)

The board is on the left, the window on the right. Sizes live in `Theme.Files`. What differs in
[agents and sessions](#agents-and-sessions) differs here too, and:

- The open file has no row in « Sessions ». It belongs to the folder of a session, and a click on any row shows its terminal.
- The [search](#search) at the top is newer than the picture, which was taken before « Voir le diff », which is [below](#code-review).
- The button of the files is beside the one that hides the sidebar, not at the right edge.
- « Modifié à 17 h 25 » replaces « Enregistré », as Pavonis does not edit files.
- The header is 52 high, as macOS makes it, and not 44. Its button for a large window is on every session.
- One agent waits for an answer in the window, so the badge says 1. The board says 2.
- The line of GitLab is there because the ticket comes from a made-up project without a token.

![A file changed by an agent, the search, a file that is not text, the smallest window](files-states.png)

- No board shows these. The marks are those of git: M, A, D, R, « ? » for a new file and « ! » for a conflict.
- A closed folder that holds changes has a dot. A file that git ignores is dimmed.
- The scroll bars show because this Mac always shows them.

## Code review

![Board 13 and the window, with the same changes](changes.png)

The board is on the left, the window on the right. Sizes live in `Theme.Changes`. What differs:

- The picture was taken before the guide (#75), which is [below](#guide). No board shows the list of the files.
- The notes, the « + » beside a line and « Continuer avec » came with #76. They are [below](#notes).
- « Aperçu » and the number of the merge request are on [its page](#merge-request), and so is
  [« Préparer la fusion »](#merge): what is on this page may not be pushed yet, so it is not what GitLab would merge.
- So the second bar of the board has nothing left to hold. The base branch is beside the branch: « → main ».
- « Brief », the filters, the link and the arrows of the menus are left out: nothing is behind them yet.
- The title is that of the session, as there is no merge request yet.
- The header is 52 high, as macOS makes it, and not 44. It holds the buttons of the window, of the sidebar and of the files, and
  the one for a large window.

![The button of a session, a commit, all the files, the end of a long file, a file of the files page, the smallest window](changes-states.png)

- No board shows these, except « Voir le diff », which is on board 12.
- « Modifications » shows its icon alone when its word would leave no room for the title.

### File by file

![Board 13 and the window, with the bar of the review](review-progress.png)

The pictures above were taken before this bar. What differs from the board, besides the list above:

- The texts of the bar are in the font of the app, a little wider than on the board, so the main button is 164 wide and not 160.
- « Pipeline réussi », over the bar, came with [#77](#merge-request). « Continuer avec Codex » is [below](#notes).

![After a restart, after a commit that changed one file, all read, all the files, nine files, the smallest window](review-progress-states.png)

- No board shows these. A read file is dimmed, with a check that takes the mark back. One to read again has an orange dot.
- « Relu et suivant » says « Relu » when no other file is left, and is dimmed when all of them are read.
- The segments take 177 at most. When they would be too narrow, there is one for each state.
- « Précédent » and « Suivant » keep only their keys and arrows when the window is narrow.

### Guide

![Board 13 and the window, with the same guide](guide.png)

The board is on the left, the window on the right. A script plays Codex. What differs, besides the lists above:

- The board shows the whole file. The diff of git starts three lines above a change, so lines 1 to 4 are not there.
- The texts are in Geist, so their lines end elsewhere.
- « Régénérer » opens a menu when this Mac has two agents that can write a guide.

![No guide, a point that was clicked, two agents, an agent that fails, a file that changed since, a point on a removed line, another file that changed, the smallest window](guide-states.png)

- No board shows these. « Guide » is chosen first only when the first file has one, else « Fichiers » is.
- A removed line is « -8 », with the sign it has in the diff.
- The tabs lose their icons where they would cut their words.

### Notes

![Board 13 and the window, with the « + » of the lines, « Notes » and « Continuer avec Codex »](notes.png)

The board is on the left, the window on the right. A script plays Codex. What differs, besides the lists above:

- « Notes » is beside « Tous les fichiers », as the second bar of the board is not there yet.
- The left side of the bar of « Continuer avec Codex » is empty. The [pipeline](#merge-request) came with #77.
- The icon of the ticket is that of an open one: the made-up project gives no meaning to its labels here.

![A note being written, the list, while sending, after sending, a note on another file, the smallest window](notes-states.png)

- No board shows these. A line with a note has a blue bubble in place of its « + ».
- A line that does not change shows its « + » under the mouse only.
- « Continuer avec Codex » says how many notes it will send. Without any, it goes to the terminal.
- The card covers the lines under its own, or over it when there is no room. It stays in sight when the diff scrolls.

## Merge request

![Board 14 and the window, with the same merge request](merge-request.png)

The board is on the left, the window on the right. Sizes live in `Theme.Request`. What differs:

- « Préparer la fusion » came with #78 and is [below](#merge). The inbox comes with #82. « Brief » has no feature yet.
- « Closes #1842 » is in the description: it is how GitLab links the ticket. What follows is lower by one line.
- People have their whole name, as on the page of a ticket.
- The header is 52 high, as macOS makes it, and not 44. It has the arrow that goes back. The two buttons of a ticket, which open and
  copy, stand for the link of the board.
- The branch has no arrow: it opens no menu.
- The texts are in Geist, so their lines end elsewhere. The checks are centered in their rows.

![A pipeline that runs, one that failed, all the jobs, the diff, the list, GitLab that does not answer, the changes of a session, the smallest window](merge-request-states.png)

- No board shows these, except the pipeline over the bar of the changes, which is on board 13.
- The first three jobs are those that say the most: failed, then running, then waiting.
- In a narrow window, what is beside the text goes under the title, and the title bar loses its count of lines.

### Merge

![Board 14 and the window, with « Préparer la fusion »](merge.png)

The board is on the left, the window on the right. What differs, besides the list above:

- The button is at the end of its bar, as « Brief » has no feature yet.
- It is there only for an open merge request, in a project where changes are allowed.

![What is missing, the options, the confirmation, new commits, a refusal, the merged page](merge-states.png)

- No board shows these. Sizes live in `Theme.Merge`. The sheet is the same in the smallest window, and what is long scrolls.
- « Fusionner » is not where « Continuer » was, so a double click cannot reach it.

## Cloud agents in the sidebar

![Running, then finished by itself, then a server that asks to wait, then a lost connection](cloud-updates.png)

This picture is older than the rows below. No board shows the last line, which says when GitLab was last heard. The section is
always there, for its gear.

![Board 04 and the window, with the same rows](cloud-rows.png)

The board is on the left, the window on the right. What differs:

- The search of the cloud agents and its ⇧C are not there: no ticket brings them yet.
- The section follows « Sessions », as on board 17. Board 04 puts it at the bottom.
- A row is as high as that of a local agent. The two boards do not agree on that height.
- The ticket and the hourglass are the symbols of macOS, and the texts have the real Geist.
- VoiceOver says « Réponse attendue » where the row says « Répondre ».

### The page of a cloud agent

![Board 17 and the window, with the same content](cloud-agent.png)

The board is on the left, the window on the right. Sizes live in `Theme.Cloud`. What differs, besides the list above:

- The picture is older than the gears, which are now in « Cloud » and beside « Ticket lié ».
- The two steps under the field name the label of the settings, and the button is off while the field is empty.
- The header, the space and the local agents are those of the rest of the app, with the full screen button.
- The number beside the space counts local agents only, so it says 1 and not 2.
- Times are written « 14 h 06 », as on boards 03 and 09.
- « Ticket » and « Suivant » at the bottom of the sidebar are not there. The status of GitLab has their place.
- The bar « Simulation » belongs to the mockup.
- Every label of the ticket shows. The board has a ticket with two.

![An agent that ended while GitLab does not answer, and the smallest window](cloud-agent-states.png)

- No board shows these. In a narrow window, the last comment comes before the links, the history and the labels.

![An answer that GitLab refuses, and the smallest window](cloud-answer-states.png)

- No board shows these. The text stays after a failure.

### A cloud agent started from a ticket

![The steps before they are sent, then the confirmation of the first agent of a project](cloud-start.png)

- The choice « Sur ce Mac » or « Via GitLab » is from board 19. It is there only when the settings have the project of the space. Else the sheet [says why](#when-something-is-wrong-with-a-cloud-agent).
- No board shows the confirmation. Its button is not where « Démarrer » was, so a double click cannot reach it.

### The agents of Cursor

![Board 17 and the window, with an agent of Cursor that ended](cursor-agent.png)

- Board 17 has an agent of GitLab. Boards 18 and 19 name Cursor, with the cube, and no board shows its page.
- There is no ticket and no label. « Agent dans Cursor » opens its page there.
- The field shows once the agent ended. Its button says what it does: « Envoyer et relancer ».

![What Cursor will be asked, then the confirmation of the first agent of a project](cursor-start.png)

- No board shows « Via Cursor ». It is there only when the settings give the project to Cursor.

### Settings of the cloud agents

![Board 18 and the window, with the same content](cloud-settings.png)

The board is on the left, the window on the right. Sizes live in `Theme.CloudSettings`. What differs, besides the list above:

- « Voir le ticket » is not there: settings are of no ticket. « Fermer » goes back to where the page was opened.
- « Compte du bot » is new: Pavonis cannot find the comments of the bot without it.
- « Enregistrer » is off until something changes.
- The branch is empty when « API » is off, as a service that is off keeps nothing. Its fields are dimmed.
- The list has the repositories of the settings, then the projects of the spaces. The board has four made-up ones.
- The host is in the name of its token, as each server has its own.
- The sentences about the demo are replaced: the Keychain card says that the token serves the tickets too, and the line at the bottom
  says when the server was last heard. The one of the sidebar says « l’agent », as a bot can start another one than Cursor.
- The title is beside the sidebar, which goes up to the top of the window, with rows of its usual height. The boxes and the
  error color are those of the rest of the app.
- The bar « Simulation » belongs to the mockup.

![A new repository with a typed key, a file that cannot be read, and the smallest window](cloud-settings-states.png)

- No board shows these. In a narrow window, the cards are one under the other.

### When something is wrong with a cloud agent

![Board 19, then the window in each of its eight cases, in the same order](cloud-states.png)

The board is on the left. It is a menu of the demo, which the app does not have: the window shows what each case leads to. What differs:

- « Lancer depuis un ticket », both missing secrets and « Dépôt non configuré » are in the sheet that starts an agent. The last three
  are on the page of the agent, and « Aucun agent » is in the sidebar.
- « Dépôt non configuré » is a plain text and not a card, as an agent can still start on this Mac.
- The sentences are longer than those of the board: they also say what to do. The board says « Bot silencieux », and the window that the bot
  has not taken the request yet, since no delay makes it silent.
- The keys at the bottom of the board and « Événement suivant » belong to the demo.

![The seven statuses, then a missing token and a missing key in the sidebar](cloud-states-statuses.png)

- A status that asks for nothing has no card. The error is in the red of the app, and not in the orange of an agent that waits.

## Activity

![Board 06 and the window, with the same agents](activity.png)

The board is on the left, the window on the right. Sizes live in `Theme.Activity`. What differs in
[agents and sessions](#agents-and-sessions) differs here too, and:

- Status icons replace the dots, also beside the title of a group and in « Activité » at the bottom of the sidebar.
- The header is 52 high, as macOS makes it, and not 44. It has the full screen button.
- A done agent also says when it ended. The board shows its lines only. The removed lines are red, as in the rest of the app.
- « Audit des webhooks » has been idle for minutes in the window, and for an hour on the board. The latest change comes first, so the done agents are in
  another order.
- One agent waits in the space, so its badge says 1. The board says 2.
- The gear at the bottom, for the [settings](#settings), came later. The [quotas](#quotas) and the [search](#search) are newer than the picture.
- « Cloud » and the line of GitLab are there because the app has them. The made-up project has no token, and the line says so.

![Three agents that wait, the smallest window, the other groups, a lost connection](activity-states.png)

- No board shows these. A waiting agent that does not say its question has « Sa question est dans son terminal. »
- In a narrow card, the space, the ticket and the duration go under the status.
- When the core is stopped, every agent keeps its last status since #160. The picture is older, and has them in « Sans statut ».

## Conversation

![Board 05 and the window, with the same message](conversation.png)

The board is on the left, the window on the right. Sizes live in `Theme.Conversation`. What differs in
[agents and sessions](#agents-and-sessions) differs here too, and:

- The agent is Claude Code. Codex comes with #148.
- The field at the bottom came with #147. It has no attachment, no model and no effort: they are chosen in the terminal. « Envoyer »
  joins « Arrêter » once something is written, and takes its place when the agent does not work.
- « Contexte 27 % » is left out: Claude Code gives it to its status line only. See [decisions.md](../decisions.md#header-and-footer).
- The header is 52 high, as macOS makes it, and not 44. A status icon replaces the dot. The session has no ticket, so no number.
- A row says the tool and its file, such as « Modifier refund.ts ». The board has a sentence for each step, which Claude Code only gives
  for a command.
- The board shows the answer while the tests still run. The real program answers after, so nothing is under the tools yet.
- « Voir » and « Examiner le diff » come once the turn is over, for the files that it changed, three at most.

![A tool that runs, a question, a failed tool that is open, a conversation that started before its journal](conversation-states.png)

- No board shows these. They were taken before the field and the buttons below.
- The card of a question has the look of a waiting agent on the [activity](#activity) page.
- A row opens on what the tool said, when it said something.
- The page opens at its end and stays there while it grows, until the user scrolls up.
- When the core is lost, « Connexion interrompue » is over the conversation, as over a terminal.

![A permission, two questions with their choices, a message that is not sent, and a stopped agent](conversation-answer-states.png)

- No board shows these either. A permission shows all that the tool would do, as the terminal does.
- Round marks take one choice and square ones several. « Répondre » waits until each question has one.
- What was written stays when it cannot be sent, and when the agent is stopped.

## Quotas

![Board 06, then the window with the same figures, nearly used up, and in the smallest window](quotas.png)

The board is on the left, then three pictures of the window, with made-up figures. Sizes live in `Theme.Quota`. What differs:

- The hour of the reset is under each window. The board has none.
- « Pro » is not there: the report of Claude Code does not say the plan. After a failed reading, this place says when the figures were read.
- Codex has its own block, as it says its quota too. A program without a live agent has none.
- No board shows a quota that is nearly used up, nor a short window, where each program has one line with its fullest window.

## Inbox

![Board 11 and the window, with the made-up project](inbox.png)

The board is on the left, the window on the right. Sizes live in `Theme.Inbox`. What differs on the other pages of the
[tickets](#tickets) differs here too, and:

- The title of a comment is its first line. GitLab gives a comment no title, so « Une précision sur les frais » does not exist.
- The initials are those of the person. The board has those of others beside most names.
- The CI has an empty ring, since it is nobody.
- The pipeline is about #1842, as the made-up project has no merge request for #1812.
- The times are those of the picture, two minutes later than on the board.
- The chosen row has the gradient and the border of the other chosen rows of the app.
- The header is 52 high, as macOS makes it, and not 44. It has the full screen button. Status icons replace the dots.
- One agent waits in the space, so its badge says 1. The board says 2.
- The `+` of the epics and the sliders have no feature. The search and the gear came later.

![A ticket opened from it, a server that fails, the smallest window, the agent once answered](inbox-states.png)

- No board shows these. In a small window, the list takes half of the room and the status of the agent goes under its name.
- When a reading fails, the last list stays and the sidebar says why.
- When only a list of the inbox fails, the problem is above the entries, and the sidebar says « inbox incomplète » (#160).

![A space before and after its token is added in another one, the activity while the core is stopped, a list of the inbox that fails](states-kept.png)

## Search

![Boards 02 and 04, then the window with the search open](search.png)

Board 02 has the field and its shortcut, and board 04 the magnifier. No board shows the results: the panel follows the one of the spaces, and
the rows those of the sidebar and of the tickets. Sizes live in `Theme.Search`. What differs:

- The field also finds sessions, spaces and files, and no commands. It says « Échap », as the one of the spaces.
- The magnifier and the button of the files are beside the one that hides the sidebar, where macOS puts them.

![Board 02, then the search over a comment being written, then the comment after two panels](search-keyboard.png)

Esc gives the keys back to the comment: « juste » was typed after the search, « ici » after the panel of the spaces.

## Settings

![Board 15 and the window, with the same content](appearance.png)

The board is on the left, the window on the right. Sizes live in `Theme.Settings`. What differs in
[agents and sessions](#agents-and-sessions) differs here too, and:

- Small arrows beside a value say that it opens a menu.
- « Deck · Sombre » is not there: Pavonis has one theme, and is no longer called Deck.
- The sliders beside the gear are not there: no board says what they do.
- The header is 52 high, as macOS makes it, and not 44. It has the full screen button.
- One agent waits in the space, so its badge says 1. The board says 2. Codex has its own quota block, and its made-up program gives no figure.
- The scroll bar takes some room in the sidebar, as this Mac always shows it.

![Every setting changed, a terminal in Menlo at 16, the smallest window](appearance-states.png)

- No board shows these. « Relecture du diff » is an idle sub-agent, which only the first and the last pictures show.

## Updates

![The disk image, the line of the sidebar, the update, the new version, a refused update](updates.png)

No board shows these. Only the line of the sidebar is drawn by Pavonis. The other windows are those of the Finder, macOS and Sparkle. The daily check has
its switch at the end of the [settings](#settings).

## GitLab connection

| Board | Pavonis with the fake project |
| --- | --- |
| ![Board 07](boards/07-tickets.png) | ![Status and refresh button](gitlab-status.png) |
| ![Board 18](boards/18-cloud-settings.png) | ![Project and label settings](gitlab-project.png) |

The status sits at the bottom of the sidebar until the settings bar exists.
The space menu opens a sheet for the host, project path and Keychain item. The [settings of the cloud agents](#settings-of-the-cloud-agents) are apart.
After a check, choose what each label means. A label starts with no special meaning.

| Server rate limit | Server unreachable |
| --- | --- |
| ![When to retry](gitlab-rate.png) | ![Time of last successful read](gitlab-offline.png) |
