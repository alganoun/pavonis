# Design

The boards that lot 3 needs, taken from the mockup approved on 20 December 2026. Their texts are made up.
The values live in [`Theme.swift`](../../Sources/Pavonis/UI/Theme.swift): a view never writes a color itself.

| Board | Shows |
|---|---|
| [Foundations](foundations.png) | Colors, text sizes, spacing, corners |
| [States](states.png) | What each status looks like and when to use it |
| [Agents](agents.png) | The window: space selector closed, agents, other sessions, terminal |
| [Spaces](spaces.png) | The space selector, open |

![The space selector, open](spaces.png)

## Status icons

![The six icons, in color and in grey](status-icons.png)

Each icon has its own outline, so that it can be told without its color. They are drawn in
[`StatusIcon.swift`](../../Sources/Pavonis/UI/StatusIcon.swift) on a 16 x 16 grid.

## Space selector

- The button is 42 high and shows how many answers are waiting, if any.
- The panel is 318 wide and opens 5 below the button. Its corners are 12.
- The search field is 46 high and ignores case and accents. A row is 54 high, with 4 between rows. The list scrolls
  after 302.
- Up and Down move the choice and go round at both ends, Enter takes it, Escape closes the panel.
- It opens on the current space, which has a check mark. After a search, the first result is chosen.
- Nothing found: “Aucun espace trouvé”. No agent running: “Aucun agent actif”, or “Terminal seul” without any agent.
- “Nouvel espace” opens the sheet that the app already has.

## What the app does beyond the mockup

- The sidebar lists the sessions of the chosen space only. Choosing a space shows its first session, to watch it.
- "Hors espace" is a row of the panel, last, with a grey mark and a tray. It is there only while it has sessions, and
  has no menu.
- A space without a session says "Aucune session", and the window offers a new terminal or a new agent.
- Each row has a "…" menu with the actions of the space, shown on the chosen row. The button has the same menu on a
  right click.
- The color of a mark comes from the position of the space in the list, so two neighbours never share one.
- Hovering chooses a row only when the mouse really moves, so that the keys can scroll under a still mouse.

## What differs from the mockup

- The app uses the fonts of macOS, SF Pro and SF Mono, instead of Geist and JetBrains Mono.
- Status icons replace the colored dots.
- The mockup has no color for an error among its foundations: `#ED9399` is the red of its code review.
- Left out: tickets, cloud agents, quotas and the names of agents. The buttons about diffs are still on the boards,
  but come after lot 3.
