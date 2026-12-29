#!/bin/sh
# Checks the Swift code with the linter that comes with Swift, whose rules are in .swift-format, then that each text of the
# app has its translation.
# usage: lint.sh [--fix]
set -eu
cd "$(dirname "$0")/.."
[ "${1:-}" != "--fix" ] || swift format --in-place --parallel --recursive Package.swift Sources Tests
swift format lint --strict --parallel --recursive Package.swift Sources Tests
/usr/bin/python3 -I scripts/texts.py
