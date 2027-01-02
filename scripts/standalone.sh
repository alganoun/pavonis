#!/bin/sh
# Runs the demo with a home folder of its own, as on a Mac without Herdr, and fails if Pavonis uses anything of
# Herdr's: its app, its hc command, its files or its cores. Never touches the user's core, nor their settings of Pavonis.
# usage: scripts/standalone.sh [--language fr] [Pavonis.app]      default: in English, and build/Pavonis.app, made by scripts/bundle.sh
#   The pictures of the window are kept in build/standalone/<language>/.
set -eu
cd "$(dirname "$0")/.."
fail() { echo "standalone: FAIL $*" >&2; exit 1; }
say() { echo "standalone: $*"; }

language=en
if [ "${1:-}" = --language ]; then language="${2:-}" && shift 2; fi
case "$language" in
    en) first_space=Personal ;;
    fr) first_space=Personnel ;;
    *) fail "the language is en or fr" ;;
esac
app="$(cd "$(dirname "${1:-build/Pavonis.app}")" && pwd -P)/$(basename "${1:-build/Pavonis.app}")"
[ -x "$app/Contents/MacOS/Pavonis" ] || fail "no app at $app: run scripts/bundle.sh"
proof="$PWD/build/standalone/$language"
rm -rf "$proof" && mkdir -p "$proof"

# What Herdr installs, when it is there. In the pipeline, none of it is.
theirs="/Applications/Herdr.app/
$HOME/.local/bin/hc
$HOME/.local/bin/herdr-
$HOME/.local/share/herdr-core/
$HOME/.local/state/herdr-core/
$HOME/.config/herdr-core/
$HOME/.config/herdr-app/"

# Short: the core's socket path must fit in 103 bytes. Processes show it as /tmp or /private/tmp.
home="$(mktemp -d /tmp/pavonis-alone.XXXXXX)"
core_files="$home/Library/Application Support/Pavonis/Herdr Core"
# macOS keeps the settings of an app by account and identifier, whatever HOME says. A copy of the app under another
# identifier has its own. Outside the home folder, whose processes are ended as those of the core.
copy="$(cd "$(mktemp -d /tmp/pavonis-copy.XXXXXX)" && pwd -P)"
settings="dev.pavonis.standalone.${copy##*.}"
given="$app"
app="$copy/Pavonis.app"
# As launchd gives it to an app opened from the Finder: no variable of this terminal, nor its PATH.
alone() { env -i HOME="$home" USER="$USER" LOGNAME="$USER" SHELL=/bin/zsh TMPDIR="$TMPDIR" PATH=/usr/bin:/bin:/usr/sbin:/sbin "$@"; }
# The command of the core that Pavonis installed, not Herdr's hc.
core() {
    for installed in "$core_files"/*/"Herdr Core.app"; do :; done
    alone HC_SESSION=pavonis "$installed/Contents/MacOS/herdr-core" "$@"
}
json() { /usr/bin/python3 -I -c "import json, sys; print(json.load(sys.stdin)$1)"; }

apps() { ps -axo pid=,comm= | awk -v exe="$app/Contents/MacOS/Pavonis" '{ pid = $1; sub(/^ *[0-9]+ /, "") } $0 == exe { print pid }'; }
ours() { ps -axo pid=,comm= | awk -v home="$home/" '{ pid = $1; sub(/^ *[0-9]+ /, "") } index($0, home) == 1 || index($0, "/private" home) == 1 { print pid }'; }

cleanup() {
    for pid in $(apps); do kill "$pid" 2>/dev/null || true; done
    [ -d "$core_files" ] && core server stop >/dev/null 2>&1 || true
    for pid in $(ours); do kill -9 "$pid" 2>/dev/null || true; done
    # macOS leaves an empty file behind.
    defaults delete "$settings" >/dev/null 2>&1 || true
    rm -rf "$home" "$copy" "$HOME/Library/Preferences/$settings.plist"
}
trap cleanup EXIT
trap 'exit 1' INT TERM

wait_for() { # <what> <seconds> <command...>
    what="$1" limit="$2"
    shift 2
    i=0
    until "$@" >/dev/null 2>&1; do
        i=$((i + 1))
        [ $i -le $((limit * 10)) ] || fail "$what"
        sleep 0.1
    done
}
socket_up() { [ -S "$home/.local/state/herdr-core/pavonis/pavonis.sock" ] && core server status >/dev/null; }
open_app() { alone open -n -g "$app"; wait_for "Pavonis did not open" 10 test -n "$(apps)"; }
quit_app() {
    for pid in $(apps); do kill "$pid"; done
    wait_for "Pavonis did not quit" 10 test -z "$(apps)"
}
# Opens the agent in a window and takes a picture of it, then quits. A locked screen gives a blank picture.
picture() {
    alone "$app/Contents/MacOS/Pavonis" --select "$address" --image "$proof/$1.png" >"$proof/$1.log" 2>&1 ||
        fail "no picture of the window, see $proof/$1.log"
    grep -q '^phase live' "$proof/$1.log" || fail "the window did not open the agent, see $proof/$1.log"
    say "the window opened the agent: $proof/$1.png"
}

# Nothing Herdr installed is running for us, nor open in any of our processes.
check_theirs() {
    pids="$(apps; ours; echo "${agent_pid:-}")"
    for pid in $pids; do
        exe="$(ps -o comm= -p "$pid" || true)"
        echo "$theirs" | while read -r path; do
            case "$exe" in "$path"*) fail "$1: process $pid runs $exe" ;; esac
        done
    done
    files="$(lsof -n -P -F n -p "$(echo "$pids" | grep . | paste -sd , -)" 2>/dev/null | sed -n 's/^n//p')"
    echo "$theirs" | while read -r path; do
        found="$(echo "$files" | grep -F "$path" | head -n 1)"
        [ -z "$found" ] || fail "$1: Pavonis has $found open"
    done
    # A program of Herdr started on our behalf, even if it is no child of ours.
    ps -axo pid=,comm= | while read -r pid exe; do
        echo "$theirs" | while read -r path; do
            case "$exe" in "$path"*)
                if ps -E -o command= -p "$pid" 2>/dev/null | tr ' ' '\n' | grep -qxF "HOME=$home"; then fail "$1: $exe was started"; fi
                ;;
            esac
        done
    done
    say "$1: nothing of Herdr's used"
}

cp -R "$given" "$app"
plutil -replace CFBundleIdentifier -string "$settings" "$app/Contents/Info.plist"
# With the restrictions of an app made to be shared, if it has them.
codesign --force --preserve-metadata=flags,entitlements --sign - "$app" 2>/dev/null || fail "the copy of the app cannot be signed"
# As the settings of macOS do when the user chooses a language for Pavonis alone.
defaults write "$settings" AppleLanguages -array "$language"
say "home $home, settings $settings, language $language"
open_app
wait_for "Pavonis did not start its core" 40 socket_up
core_exe="$(ps -o comm= -p "$(core server status | json '["pid"]')")"
case "$core_exe" in "$core_files"/* | /private"$core_files"/*) ;; *) fail "the core runs $core_exe, not the one of Pavonis" ;; esac
say "Pavonis started its own core: $core_exe"
check_theirs "core started"

# The demo, as a new user starts it: no space yet, then Return creates one and Return starts the agent of this Mac.
# This agent waits for an answer. Only the files of the account's shell, zsh or bash, know where it is.
mkdir "$home/bin"
echo "export PATH=\"$home/bin:\$PATH\"" | tee "$home/.zshrc" >"$home/.bash_profile"
cat >"$home/bin/claude" <<'AGENT'
#!/bin/sh
# Pavonis asks it for its quota with `-p`: it has none to say.
[ "${1:-}" != -p ] || exit 1
printf "\033]0;Demo agent\007\033]7501;state=blocked\007Go on? "
read -r answer
printf "\033]7501;state=done\007\ngot %s\n" "$answer"
exec sleep 86400
AGENT
chmod +x "$home/bin/claude"
# The variable gives the new space this home folder: macOS would say the one of the account.
alone CFFIXED_USER_HOME="$home" "$app/Contents/MacOS/Pavonis" --first-launch "$proof" >"$proof/first-launch.log" 2>&1 ||
    fail "the first launch did not lead to an agent: $(cat "$proof/first-launch.log")"
address="$(sed -n 's/^agent \([^ ]*\) typing$/\1/p' "$proof/first-launch.log")"
[ -n "$address" ] || fail "the first agent is not open to type in, see $proof/first-launch.log"
say "two keys led from no space to an agent: $proof/first-space.png, empty-space.png, first-agent.png"
agent_is() { [ "$(core get "$address" --json | json '["status"]["state"]')" = "$1" ]; }
wait_for "the agent does not wait for an answer" 10 agent_is blocked
agent_pid="$(core get "$address" --json | json '["pid"]')"
picture 1-waiting
check_theirs "an agent waits"

core send --force "$address" yes >/dev/null
wait_for "the agent did not get its answer" 10 agent_is "done"
picture 2-answered

quit_app
kill -0 "$agent_pid" || fail "the agent ended with Pavonis"
say "Pavonis quit, the agent runs on, pid $agent_pid"
core server restart >/dev/null
wait_for "the core did not restart" 40 socket_up
kill -0 "$agent_pid" || fail "the agent ended with the core's restart"
say "the core restarted, the agent kept its process"
open_app
picture 3-opened-again
check_theirs "opened again"

# As after a restart of the Mac: the core and its programs end at once. The open Pavonis starts a new core.
for pid in $(ours) $agent_pid; do kill -9 "$pid" 2>/dev/null || true; done
wait_for "Pavonis did not start its core again" 40 socket_up
echo '{"jsonrpc":"2.0","id":1,"method":"doc.get","params":{"name":"pavonis-spaces"}}' | core connect | grep -qF "\"$first_space\"" ||
    fail "the space $first_space was lost, or has its name in another language"
say "after the end of every process: the space is kept; the agent: $(core ls --all --json | tr -d '\n' | cut -c1-200)"
check_theirs "core started again"
say "ok"
