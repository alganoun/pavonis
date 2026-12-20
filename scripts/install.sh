#!/bin/sh
# Builds Pavonis and puts it in /Applications, in place of the previous build.
# The programs started in Pavonis keep running: its core runs from a copy of its own, not from the app.
# An open Pavonis is quit first and opened again after.
set -eu
cd "$(dirname "$0")/.."
fail() { echo "install: $*" >&2; exit 1; }

target=/Applications/Pavonis.app
scripts/bundle.sh >&2

# Only the Pavonis of /Applications: one opened from build/ or by the checks is not ours to quit.
running() { ps -axo comm= | awk -v exe="$target/Contents/MacOS/Pavonis" '$0 == exe { found = 1 } END { exit !found }'; }
was_running=false
if running; then
    was_running=true
    osascript -e "tell application \"$target\" to quit"
    i=0
    while running; do
        i=$((i + 1))
        [ $i -le 100 ] || fail "Pavonis did not quit"
        sleep 0.1
    done
fi

# The new one is copied next to the old one, then takes its place in two renames.
new="$target.new" old="$target.old"
rm -rf "$new" "$old"
ditto build/Pavonis.app "$new"
[ ! -e "$target" ] || mv "$target" "$old"
mv "$new" "$target"
rm -rf "$old"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$target"

if $was_running; then open "$target"; fi
echo "$target"
