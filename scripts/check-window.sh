#!/bin/sh
# Opens one session in Pavonis with every engine and saves a picture of each window.
# usage: check-window.sh <terminal> <output folder>   (HC_SESSION selects the core)
set -eu
app="$(dirname "$0")/../.build/release/Pavonis"
mkdir -p "$2"
for engine in swiftTerm swiftTermMetal ghostty; do
    "$app" --select "$1" --engine "$engine" --image "$2/$engine.png" | sed "s/^/$engine: /" &
done
wait
