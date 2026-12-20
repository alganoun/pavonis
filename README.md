# Pavonis

A native macOS app to follow coding agents. It is built on [Herdr Core](https://herdr.dev/core/), which it
ships and starts by itself: neither Herdr nor the `hc` command is needed.
Today it is a prototype: it keeps your spaces, lists the sessions of its core, shows one terminal and lets you type in
it.

## Run

Needs macOS 15 and Apple silicon. To build it, install Xcode 27 and select it. The command
line tools alone cannot compile `@State`.

```sh
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
```

```sh
scripts/bundle.sh && open build/Pavonis.app   # the app, with its core
swift run pavonis-probe                       # what the core says, as text
```

Pavonis has a core of its own, the session `pavonis`. It keeps running, with its programs, when Pavonis quits.
`HC_SESSION=<name>` selects another core, as with `hc`: `default` is the one of Herdr. Pavonis connects to it but never
starts or restarts it, and `swift run Pavonis` comes without a core to start. Use one for experiments:
`HC_SESSION=pavonis-test hc run --bg -- zsh`.

Pavonis cannot start a session yet, nor put one in a space. Until then, `hc` can, with the id of the space that
`pavonis-probe` prints: `HC_SESSION=pavonis hc label t1 pavonis.space=<id>`.

`scripts/bundle.sh` downloads the core from its official release, once, and checks its checksum and its signature. To
change its version, change the version and the checksum at the top of that script, and the version in
`.github/workflows/ci.yml`.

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
| `Sources/HerdrCore` | Connection, frames, events, spaces, and the core that the app starts. No UI. |
| `Sources/Pavonis/Terminal` | SwiftTerm, its input and its style, and the view that hosts it |
| `Sources/Pavonis/Model`, `UI` | Sessions, sidebar, window |
| `Sources/pavonis-probe` | Read-only diagnostic |
| `Tests/HerdrCoreTests` | Protocol, events and connection, against a scripted fake core |
| `Tests/PavonisTests` | Titles, font size, terminal view, keyboard, launch options |
| `Tests/IntegrationTests` | The connection and the app's model on a real core |

The plan, the decisions and the measurements are in [docs/plan.md](docs/plan.md).
What each key does is in [docs/keyboard.md](docs/keyboard.md).
