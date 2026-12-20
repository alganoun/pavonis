# Pavonis

A native macOS app to follow coding agents that run in [Herdr Core](https://herdr.dev/core/).
Today it is a prototype: it lists the spaces and sessions of the local core and shows one
terminal, **read-only**. It cannot type in a session or change its size.

## Run

Needs macOS 15 and a running Herdr Core. To build it, install Xcode 27 and select it. The command
line tools alone cannot compile `@State`.

```sh
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
```

```sh
scripts/bundle.sh && open build/Pavonis.app   # the app
swift run pavonis-probe                       # what the core says, as text
```

`HC_SESSION=<name>` selects another core, as with `hc`. Use one for experiments:
`HC_SESSION=pavonis-test hc run --bg -- zsh`.

## Check

```sh
swift test --skip IntegrationTests            # unit tests, no Herdr Core needed
swift test --filter IntegrationTests          # each test starts an isolated core of its own
scripts/lint.sh                               # add --fix to put the code in shape
```

The linter comes with Swift; its rules are in `.swift-format`. Integration tests need the `hc`
command and never touch the core you use. GitHub Actions runs all of this on every push
(`.github/workflows/ci.yml`).

## Code

| Folder | Role |
|---|---|
| `Sources/HerdrCore` | Connection, frames, events, spaces. No UI. |
| `Sources/Pavonis/Terminal` | SwiftTerm, its input and its style, and the view that hosts it |
| `Sources/Pavonis/Model`, `UI` | Sessions, sidebar, window |
| `Sources/pavonis-probe` | Read-only diagnostic |
| `Tests/HerdrCoreTests` | Protocol, events and connection, against a scripted fake core |
| `Tests/PavonisTests` | Titles, font size, terminal view, keyboard, launch options |
| `Tests/IntegrationTests` | The connection and the app's model on a real core |

The plan, the decisions and the measurements are in [docs/plan.md](docs/plan.md).
What each key does is in [docs/keyboard.md](docs/keyboard.md).
