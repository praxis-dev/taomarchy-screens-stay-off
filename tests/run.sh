#!/bin/bash
# Runs the tests: bash tests/run.sh
cd "$(dirname "$0")/.." || exit 1
dir=$(mktemp -d) || exit 1
trap 'rm -rf "$dir"' EXIT
XDG_RUNTIME_DIR="$dir" TEST_DIR="$dir" lua tests/run.lua
