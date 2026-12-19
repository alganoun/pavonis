#!/bin/sh
# Checks the Swift code with the linter that comes with Swift; the rules are in .swift-format.
# usage: lint.sh [--fix]
set -eu
cd "$(dirname "$0")/.."
[ "${1:-}" != "--fix" ] || swift format --in-place --parallel --recursive Package.swift Sources Tests
swift format lint --strict --parallel --recursive Package.swift Sources Tests
