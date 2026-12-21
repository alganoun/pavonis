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
- The folder stays on the right of the words until the program takes its place (#61).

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

The board is on the left, the window on the right. What still differs comes with other tickets: the logo and
the program of a row (#61), the top buttons (#63) and the "Tickets" tab (milestone 2). The colors of the window
buttons are off because the window was in the background.

## What the app does beyond the mockup

- The sidebar lists the sessions of the chosen space only. Choosing a space shows its first session, to watch it.
- "Hors espace" is a row of the panel, last, with a grey mark and a tray. It is there only while it has sessions, and
  has no menu.
- "Sessions" has a `+` too, for a new terminal. A section without rows is hidden, except in a space without a session.
- A space without a session says "Aucune session", and the window offers a new terminal or a new agent.
- Each row has a "…" menu with the actions of the space, shown on the chosen row. The button has the same menu on a
  right click.
- The color of a mark comes from the position of the space in the list, so two neighbours never share one.
- Hovering chooses a row only when the mouse really moves, so that the keys can scroll under a still mouse.

## What differs from the mockup

- The app uses the fonts of macOS, SF Pro and SF Mono, instead of Geist and JetBrains Mono.
- Status icons replace the colored dots.
- The space selector says « 2 réponses attendues », like the rows, instead of « 2 en attente ».
- The mockup has no color for an error among its foundations: `#ED9399` is the red of its code review.
- What a board shows and the app does not have yet comes with its milestone: see [plan.md](../plan.md).
