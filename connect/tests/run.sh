#!/bin/sh
set -e
cd "$(dirname "$0")/.."
for f in $(find lua -name '*.lua'); do
	luajit -bl "$f" > /dev/null
done
luajit tests/run.lua tests/core/*_test.lua
for f in tests/addon/*_test.lua; do
	luajit tests/run.lua "$f"
done
