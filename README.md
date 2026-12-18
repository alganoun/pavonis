# Pavonis

A native macOS app to follow coding agents that run in [Herdr Core](https://herdr.dev/core/).
Today it is a prototype: it lists the spaces and sessions of the local core and shows one
terminal, **read-only**. It cannot type in a session or change its size.

## Run

Needs macOS 15, Swift 6.2 and a running Herdr Core. Xcode is not required yet.

```sh
scripts/bundle.sh && open build/Pavonis.app   # the app
swift run pavonis-probe                       # what the core says, as text
swift test                                    # starts its own isolated cores
```

`HC_SESSION=<name>` selects another core, as with `hc`. Use one for experiments:
`HC_SESSION=pavonis-test hc run --bg -- zsh`.

## Code

| Folder | Role |
|---|---|
| `Sources/HerdrCore` | Connection, frames, events, spaces. No UI. |
| `Sources/Pavonis/Terminal` | Terminal engines behind one protocol, and the view that hosts them |
| `Sources/Pavonis/Model`, `UI` | Sessions, sidebar, window |
| `Sources/pavonis-probe` | Read-only diagnostic |

The plan, the decisions and the measurements are in [docs/plan.md](docs/plan.md).
