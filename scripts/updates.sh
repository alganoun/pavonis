#!/bin/sh
# Installs an older Pavonis from its disk image and lets it update itself to this version, found on a local server, while
# a program runs in it. Before that, three updates that were changed or not signed must be refused.
# usage: scripts/updates.sh [--language fr]      in English without it. Builds the app first. The pictures and what each window
# said are kept in build/updates-check/<language>/.
# It has a home folder, settings, a core and keys of its own. The user's are never touched.
set -eu
cd "$(dirname "$0")/.."
fail() { echo "updates: FAIL $*" >&2; exit 1; }
say() { echo "updates: $*"; }

language=en
if [ "${1:-}" = --language ]; then language="${2:-}"; fi
case "$language" in
    en) badly_signed="improperly signed" ;;
    fr) badly_signed="mal signé" ;;
    *) fail "the language is en or fr" ;;
esac

# This check makes a release of its own there, and removes it.
for made in build/updates build/Pavonis-*.dmg; do [ ! -e "$made" ] || fail "$made is there: move your release first"; done
unset PAVONIS_FEED PAVONIS_PUBLIC_KEY PAVONIS_UPDATE_KEY

proof="$PWD/build/updates-check/$language"
rm -rf "$proof" && mkdir -p "$proof"
# Short: the core's socket path must fit in 103 bytes.
home="$(cd "$(mktemp -d /tmp/pavonis-update.XXXXXX)" && pwd -P)"
work="$(cd "$(mktemp -d /tmp/pavonis-made.XXXXXX)" && pwd -P)"
settings="dev.pavonis.update.${home##*.}"
app="$home/Applications/Pavonis.app"
socket="$home/.local/state/herdr-core/pavonis/pavonis.sock"
version="$(cat VERSION)"
old=0.0.1
old_core=0.1.22
old_core_sha256=90798daadefa8d126b90ef0bcdbe9c7dda9c6cfbf011a247065ab5da348f350e

alone() { env -i HOME="$home" USER="$USER" LOGNAME="$USER" SHELL=/bin/zsh TMPDIR="$TMPDIR" PATH=/usr/bin:/bin:/usr/sbin:/sbin "$@"; }
core() { alone HC_SESSION=pavonis "$work/core/Herdr Core.app/Contents/MacOS/herdr-core" "$@"; }
json() { /usr/bin/python3 -I -c "import json, sys; print(json.load(sys.stdin)$1)"; }
running() { ps -axo pid=,comm= | awk -v start="$1" '{ pid = $1; sub(/^ *[0-9]+ /, "") } index($0, start) == 1 { print pid }'; }
installed() { plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist"; }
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
quit_app() {
    for pid in $(running "$app/Contents/MacOS/"); do kill "$pid" 2>/dev/null || true; done
    wait_for "Pavonis did not quit" 10 sh -c "! pgrep -f '^$app/Contents/MacOS/'"
}

cleanup() {
    [ -z "${server:-}" ] || kill "$server" 2>/dev/null || true
    [ ! -d "$work/volume" ] || hdiutil detach -quiet "$work/volume" 2>/dev/null || true
    for pid in $(running "$app/"); do kill "$pid" 2>/dev/null || true; done
    [ ! -S "$socket" ] || core server stop >/dev/null 2>&1 || true
    for pid in $(running "$home/") ${program:-}; do kill -9 "$pid" 2>/dev/null || true; done
    defaults delete "$settings" >/dev/null 2>&1 || true
    # They have the keys of this check: nobody must install them.
    rm -rf build/Pavonis.app build/release build/updates build/Pavonis-*.dmg
    rm -rf "$home" "$work" "$HOME/Library/Preferences/$settings.plist" "$HOME/Library/Caches/$settings"
}
trap cleanup EXIT
trap 'exit 1' INT TERM

theirs="$(running "$HOME/Library/Application Support/Pavonis/Herdr Core/")"

# The keys, in files of this check. The private one is the base64 of its 32 bytes, as Sparkle writes it.
keys() {
    (umask 077 && swift - "$1" <<'SWIFT')
import CryptoKit
import Foundation
let key = Curve25519.Signing.PrivateKey()
try! key.rawRepresentation.base64EncodedString().write(toFile: CommandLine.arguments[1], atomically: false, encoding: .utf8)
print(key.publicKey.rawRepresentation.base64EncodedString())
SWIFT
}
public="$(keys "$work/key")"
keys "$work/other-key" >/dev/null

mkdir "$work/served"
/usr/bin/python3 -I -u -m http.server 0 --bind 127.0.0.1 --directory "$work/served" >"$proof/server.log" 2>&1 &
server=$!
wait_for "the server did not start" 10 grep -q 'port [0-9]' "$proof/server.log"
feed="http://127.0.0.1:$(sed -n 's/.* port \([0-9]*\) .*/\1/p' "$proof/server.log" | head -n 1)/appcast.xml"

# One build makes both versions. macOS opens the new one itself, with the home folder of the user: a launcher in the app
# gives it the one of this check, or it would use the user's core. LSEnvironment cannot change HOME.
PAVONIS_FEED="$feed" PAVONIS_PUBLIC_KEY="$public" scripts/bundle.sh >&2
cat >"$work/launcher.c" <<'C'
#include <libgen.h>
#include <mach-o/dyld.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
extern char **environ;
int main(int count, char **arguments) {
    char path[4096], window[4200];
    unsigned size = sizeof path;
    if (_NSGetExecutablePath(path, &size)) return 1;
    strcpy(window, path);
    strcat(window, "-window");
    static char *clean[] = {"HOME=" HOME, "CFFIXED_USER_HOME=" HOME, "USER=" USER, "LOGNAME=" USER, "SHELL=/bin/zsh",
                            "TMPDIR=" TEMPORARY, "PATH=/usr/bin:/bin:/usr/sbin:/sbin", 0};
    arguments[0] = window;
    execve(window, arguments, clean);
    return 1;
}
C
clang -DHOME="\"$home\"" -DUSER="\"$USER\"" -DTEMPORARY="\"$TMPDIR\"" -o "$work/launcher" "$work/launcher.c"
make() { # <version>
    made="$work/$1/Pavonis.app"
    mkdir "$work/$1"
    ditto build/Pavonis.app "$made"
    mv "$made/Contents/MacOS/Pavonis" "$made/Contents/MacOS/Pavonis-window"
    codesign --force --options runtime --entitlements Resources/local.entitlements --sign - "$made/Contents/MacOS/Pavonis-window" 2>/dev/null
    cp "$work/launcher" "$made/Contents/MacOS/Pavonis"
    for key in CFBundleShortVersionString CFBundleVersion; do plutil -replace $key -string "$1" "$made/Contents/Info.plist"; done
    plutil -replace CFBundleIdentifier -string "$settings" "$made/Contents/Info.plist"
}
archive=".build/herdr-core/$old_core-macos-aarch64.tar.gz"
[ -f "$archive" ] || curl -fsSL "https://releases.herdr.dev/core/$old_core/herdr-core-macos-aarch64.tar.gz" -o "$archive"
echo "$old_core_sha256  $archive" | shasum -a 256 --check --status || fail "Herdr Core $old_core does not have the expected checksum"
mkdir "$work/core"
tar -xzf "$archive" -C "$work/core" "Herdr Core.app"
make "$old"
rm -r "$made/Contents/Helpers/Herdr Core.app"
ditto "$work/core/Herdr Core.app" "$made/Contents/Helpers/Herdr Core.app"
scripts/release.sh --trial --app "$made" >"$proof/release-old.log" 2>&1 || fail "no image of $old, see $proof/release-old.log"
mv "build/Pavonis-$old.dmg" "$work/"
make "$version"
# generate_appcast keeps what it opened in the caches of the home folder.
release() { CFFIXED_USER_HOME="$home" PAVONIS_FEED="$feed" PAVONIS_PUBLIC_KEY="$public" PAVONIS_UPDATE_KEY="$work/key" scripts/release.sh --trial --app "$made"; }
release >"$proof/release.log" 2>&1 || fail "no release of $version, see $proof/release.log"
cp build/updates/* "$work/served/"
cp "$work/served/appcast.xml" "$proof/"
if grep -qF "$(cat "$work/key")" -r "$proof" "$work/served" "$made"; then fail "the private key is in what the release made"; fi
say "one command made $(cd build/updates && echo *)"
if release >"$proof/release-again.log" 2>&1; then fail "a version that is already published was made again"; fi
grep -q 'must be newer' "$proof/release-again.log" || fail "see $proof/release-again.log"
say "the same version is not released twice"

mkdir "$work/volume" "$home/Applications"
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$work/volume" "$work/Pavonis-$old.dmg"
[ "$(readlink "$work/volume/Applications")" = /Applications ] || fail "no link to Applications in the image"
ditto "$work/volume/Pavonis.app" "$app"
hdiutil detach -quiet "$work/volume"
say "installed $(installed) from its image"

open -n -g "$app"
wait_for "Pavonis did not start its core" 40 test -S "$socket"
wait_for "the core does not answer" 10 core server status
core_version() { core server status --json | json '["version"]'; }
[ "$(core_version)" = "$old_core" ] || fail "the core is $(core_version), not $old_core"
address="$(core run --bg --json -- /bin/sh -c "while :; do date +%s >>'$home/beats'; sleep 1; done" | json '["address"]')"
program="$(core get "$address" --json | json '["pid"]')"
say "core $old_core runs a program, pid $program"
quit_app

# Follows the windows of the update, as the user who presses Return in each.
follow() { # <name>
    mkdir "$proof/$1"
    "$app/Contents/MacOS/Pavonis" --update "$proof/$1" -AppleLanguages "($language)" >"$proof/$1/said.txt" 2>"$proof/$1/errors.log" &
    window=$!
    (sleep 120 && kill -9 $window) 2>/dev/null &
    guard=$!
    wait $window || true
    pkill -P $guard 2>/dev/null || true
    kill $guard 2>/dev/null || true
}
refused() { # <name> <words>
    follow "$1"
    grep -q "$2" "$proof/$1/said.txt" || fail "$1: it was not refused as expected, see $proof/$1/said.txt"
    [ "$(installed)" = "$old" ] || fail "$1: it was installed"
    [ -z "$(running "$app/")" ] || fail "$1: Pavonis was opened again"
    say "$1: refused, $(sed -n '$s/^window [0-9]*: //p' "$proof/$1/said.txt")"
}
sign_update="$PWD/.build/artifacts/sparkle/Sparkle/bin/sign_update"
served="$work/served/Pavonis-$version.dmg"

# One bit of the image changes, not its size.
/usr/bin/python3 -I - "$served" <<'PY'
import sys
with open(sys.argv[1], "r+b") as image:
    image.seek(1_000_000)
    byte = image.read(1)[0]
    image.seek(1_000_000)
    image.write(bytes([byte ^ 1]))
PY
refused changed-image "$badly_signed"
cp "build/updates/Pavonis-$version.dmg" "$served"

# The feed keeps its signature, made again, but not the one of the image.
sed 's/ sparkle:edSignature="[^"]*"//' "$proof/appcast.xml" >"$work/served/appcast.xml"
"$sign_update" --ed-key-file "$work/key" "$work/served/appcast.xml" >/dev/null 2>&1
refused unsigned-image "$badly_signed"

cp "$proof/appcast.xml" "$work/served/appcast.xml"
"$sign_update" --ed-key-file "$work/other-key" "$work/served/appcast.xml" >/dev/null 2>&1
refused feed-of-another-key "$badly_signed"
cp "$proof/appcast.xml" "$work/served/appcast.xml"

# As on another day.
defaults delete "$settings" SULastCheckTime >/dev/null 2>&1 || true
beats="$(wc -l <"$home/beats")"
follow update
grep -q "^found $version" "$proof/update/said.txt" || fail "the check of the day found nothing, see $proof/update/said.txt"
reopened() { [ -n "$(running "$app/Contents/MacOS/Pavonis")" ]; }
wait_for "Pavonis did not open again" 60 reopened
[ "$(installed)" = "$version" ] || fail "$(installed) is installed, not $version"
say "Pavonis replaced itself and opened again as $(installed)"
new_core="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Helpers/Herdr Core.app/Contents/Info.plist")"
# Without asking the core: `server status` starts one when none runs, so it would bring the old one back during the restart.
newer_core() { ps -o comm= -p "$(lsof -t "$socket")" | grep -qF "/Herdr Core/$new_core/"; }
wait_for "the core of the new version did not take over" 40 newer_core
sleep 2
[ "$(core_version)" = "$new_core" ] || fail "the core is $(core_version), not $new_core"
kill -0 "$program" 2>/dev/null || fail "the program ended with the update"
[ "$(core get "$address" --json | json '["pid"]')" = "$program" ] || fail "the new core lost the program"
[ "$(wc -l <"$home/beats")" -gt "$beats" ] || fail "the program stopped"
say "core $(core_version) took over, the program kept its pid $program"
quit_app
follow latest
grep -q "$version" "$proof/latest/said.txt" || fail "the new version does not say that it is the last one"
say "$(sed -n 's/^window 1: //p' "$proof/latest/said.txt")"
for pid in $theirs; do kill -0 "$pid" 2>/dev/null || fail "the user's core $pid ended meanwhile"; done
say ok
