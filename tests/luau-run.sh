#!/usr/bin/env bash
# Runs one Luau test file against a copy of yoake's plugins with `require("./x.luau")` turned into `require("./x")`:
# Noctalia only takes a require ending in .luau, and the plain luau binary only one without it.
# Usage: tests/luau-run.sh tests/spotlight_test.luau
set -eu
R=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/tests" "$tmp/config/noctalia"
cp -r "$R/config/noctalia/plugins" "$tmp/config/noctalia/"
find "$tmp/config/noctalia/plugins" -name '*.luau' -exec sed -i -E 's/require\("([^"]+)\.luau"\)/require("\1")/g' {} +
cp "$R"/tests/*.luau "$tmp/tests/"
cd "$tmp" && luau "tests/$(basename "$1")"
