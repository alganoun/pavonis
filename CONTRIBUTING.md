# Contribute to Pavonis

Open an issue before a large change, so that we agree on it first. A pull request closes an issue, and says what changed and how you
checked it. Docs and code are in English. What Pavonis is, and what it will not do, is in [docs/product.md](docs/product.md).

## Build it

Install Xcode 27 and select it. The command line tools alone cannot compile `@State`.

```sh
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
git clone https://github.com/samkincaid/pavonis.git && cd pavonis
scripts/install.sh
```

`scripts/install.sh` builds Pavonis and puts it in `/Applications`. To update, run `git pull` then `scripts/install.sh` again. If Pavonis is
open, it is quit, then opened again. This build is signed for your Mac only and has no updates. To give Pavonis to someone else, see
[how to make a release](docs/releasing.md).

## Run it without installing it

```sh
scripts/bundle.sh && open build/Pavonis.app   # the app, with its core
swift run pavonis-probe                       # what the core says, as text
swift run pavonis-probe --cloud               # your cloud agents, as text
```

`HC_SESSION=<name>` selects another core, as with the `hc` command of Herdr: `default` is the one of Herdr. Pavonis connects to it but never
starts or restarts it. `swift run Pavonis` comes without a core to start, and is always in French. Use a core of your own for experiments:
`HC_SESSION=pavonis-test hc run --bg -- zsh`.

`scripts/bundle.sh` downloads the core from its official release, once, and checks its checksum and its signature. To change its version,
change the version and the checksum at the top of that script, and the version in `.github/workflows/ci.yml`.

## Check your change

```sh
swift test --skip IntegrationTests            # unit tests, no Herdr Core needed
swift test --filter IntegrationTests          # on real cores, about a minute
scripts/lint.sh                               # add --fix to put the code in shape
scripts/bundle.sh && scripts/standalone.sh    # the app in a home folder of its own, as on a Mac without Herdr
```

The integration tests need the `hc` command, and never touch the core that you use. [The tests](docs/testing.md) says what each script checks
and what a new test must respect.

## Write a text of the app

Each text is in French and in English, in a file of `Sources/Pavonis/UI/Texts`, never in a view: see
[the two languages](docs/architecture.md#the-two-languages). Use [the words of Pavonis](docs/words.md). Any change to a screen follows the
[design guide](docs/design/README.md).

## Find your way in the code

| Folder | Role |
|---|---|
| `Sources/HerdrCore` | The connection to the core, its events, the spaces, and the core that the app starts |
| `Sources/Git` | The branch of a folder, what git says of its files, what its branch changes, and the worktrees of the agents |
| `Sources/Files` | Folders, files, their changes on disk and the colors of the code |
| `Sources/GitLab` | What is read and written on GitLab |
| `Sources/CloudAgents` | Cloud agents, with GitLab labels and with Cursor |
| `Sources/AgentConversation` | What Claude Code, Codex and OpenCode say, as a conversation |
| `Sources/Programs` | Runs a program and gives what it printed |
| `Sources/Pavonis` | The app: `Model` holds what the window shows, `UI` draws it, `Terminal` is the terminal |
| `Sources/pavonis-probe` | A diagnostic that only reads |
| `Tests` | One folder for each part, the integration tests, and the fake servers |

Only `Sources/Pavonis` has an interface. [How Pavonis is made](docs/architecture.md) says more.

| Page | Holds |
|---|---|
| [docs/product.md](docs/product.md) | What Pavonis is and what matters most |
| [docs/architecture.md](docs/architecture.md) | How it is made, and what the core taught |
| [docs/testing.md](docs/testing.md) | The tests, the fake servers and the speed targets |
| [docs/design](docs/design/README.md) | How Pavonis looks |
| [docs/words.md](docs/words.md) | The English of each term of the app |
| [docs/releasing.md](docs/releasing.md) | How a release is made |
| [docs/brand](docs/brand/README.md) | The name and the logo of Pavonis |
| [docs/logos.md](docs/logos.md) | Where the logos of the agents come from |
