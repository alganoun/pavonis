# Design guide

How Pavonis looks, and the rules that keep it consistent. The names, tickets and code in the
pictures are made up.

![A session that waits for an answer](session.png)

## Principles

1. **The agent that waits comes first.** It is in orange wherever it shows: in the list, in the header, on its space and in the activity.
2. **Color is never alone.** Each status also has its words and an icon with an outline of its own.
3. **The content is the brightest.** Surfaces are dark and close to each other. Lines are thin and shadows are rare.
4. **Nothing is there for show.** A button without a feature behind it is not shown.
5. **It is a Mac app.** Menus, alerts, the title bar and the shortcuts are those of macOS.

## Where the values live

Colors, sizes and spaces are in [`Theme.swift`](../../Sources/Pavonis/UI/Theme.swift), and fonts in
[`Typeface.swift`](../../Sources/Pavonis/UI/Typeface.swift). A view never writes a color or the name of a font itself. A size that belongs to one screen
is in the group of that screen, such as `Theme.Tickets`.

## Colors

Pavonis has one theme, a dark one.

| Name | Value | For |
|---|---|---|
| `surface` | `#101113` | The page and the terminal |
| `rail` | `#191A1C` | Side panels |
| `raised` | `#1D1F24` | Cards, fields and buttons |
| `hover` | `#22252A` | What is under the mouse |
| `border` | `#2B2E33` | Lines and borders |
| `text` | `#E8EAED` | Titles and text |
| `muted` | `#A1A7B2` | What matters less |
| `accent` | `#C4C8CE` | The main button of a page and what is on |

The user can choose another accent in the settings: Iris `#A99FD1` or Sage `#8FB996`, instead of Stone.

## Statuses

| Status | In the app | Icon | Color |
|---|---|---|---|
| `waiting` | Waiting for you | A question in a bubble | `#FF8966` |
| `working` | Working | A pulse | `#86C989` |
| `done` | Done | A check mark | `#5AB0FF` |
| `error` | Error | A warning triangle | `#ED9399` |
| `idle` | Idle | An empty ring | `#858C98` |
| `ended` | Session ended | A crossed-out square | `muted` |

- In a list, only the words of `waiting`, `done` and `error` have a color. In the header of a session, all have.
- `ended` means that the program itself is gone. `done` is the end of a turn, in a program that still runs.
- When a program says nothing, no status is shown. Silence is never read as waiting.
- [`StatusIcon.swift`](../../Sources/Pavonis/UI/StatusIcon.swift) chooses the status and draws the icons, on a 16 x 16 grid.

## Fonts

Geist is for the text. JetBrains Mono is for the terminal, code, branches and shortcuts. Both are shipped with Pavonis, under the
SIL Open Font License 1.1. The user can choose another font in the settings.

| Size | Points | For |
|---|---|---|
| `page` | 26 | The title of a page |
| `section` | 20 | The title of a section |
| `card` | 15 | The title of a card |
| `body` | 13 | Text |
| `label` | 12 | Buttons and labels |
| `secondary` | 11.5 | Details |
| `terminal` | 13 | The terminal, which the user can change |

## Sizes

- **Spaces** are multiples of 4: 4, 8, 12, 16, 20, 24, 32 and 40.
- **Corners** are 7 for a button, 9 for a card, 10 for a row and 12 for a floating panel.
- **The window** opens at 1180 x 760 and goes down to 760 x 440. Every page must work at both sizes.
- **The sidebar** is 264 wide. The user can make it from 200 to 380.

When there is less room, details go under the title, a button keeps only its icon, and a long title is cut. A number, such as `#1842`, never is.

## Components

### Sidebar

- An agent has two lines: its title and the icon of its status, then the words of the status and its program. Its folder is in the tooltip.
- A terminal has one line, with ⌘1 to ⌘9 for the first nine of the space.
- The selected row has a light gradient and a border. A row never moves by itself.
- Nothing moves when the mouse comes over it. Only its color changes.
- When an agent that waits is out of sight, a hint over the edge of the list says so.

### Space selector

- Its button says how many agents of the space wait for an answer.
- ↑ and ↓ move the choice and go round at both ends, Return takes it, and Esc closes the panel.
- The search ignores case and accents.
- The color of a space comes from its place in the list, so two neighbors never share one.

### Header and footer

- The header says what is shown: the program, the title, the ticket and the status. The actions are on the right.
- The footer says where it runs: the branch and the program. When no key goes to the session, it also says "Read-only", and why when another
  window uses it, with the button "Type here".

### Buttons and fields

- A page has one main button, in the accent color. The others are `raised` with a border.
- What cannot be undone, or costs money, asks first. The button that confirms is never where the first one was, so that a double click cannot reach it.
- What was typed stays when it cannot be sent.

### Problems

A problem says what happened and what to do, in place, and keeps the last thing that was read. Nothing is emptied because a server did not answer.

![The first launch and the cards of a lost connection, in French and in English](languages.png)

## Screens

### Conversation

A session of an agent, as messages instead of a terminal. Each tool has one line, which opens on what it said.

![A conversation with an agent](conversation.png)

### Activity

The agents of all the spaces, by status. Those that wait are first, in a card.

![The activity of the agents](activity.png)

### Files

The files of the folder of a session, to read. The marks are those of git.

![A file and the explorer](files.png)

### Code review

What a session changed, file by file. It has the whole width of the window.

![The changes of a session](changes.png)

### Tickets

The tickets of the project, as a list grouped by status or as a board.

![The list of the tickets](tickets.png)

![The board of the tickets](board.png)

### Ticket

What to do is in the middle. Its properties and its agents are on the right.

![The page of a ticket](ticket.png)

### Merge request

![The page of a merge request](merge-request.png)

### Inbox

![The inbox](inbox.png)

### Cloud agent

![An agent that runs in the cloud and waits for an answer](cloud-agent.png)

### Settings

![The settings of the look](settings.png)
