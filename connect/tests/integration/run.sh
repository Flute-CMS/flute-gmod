#!/bin/sh
# Starts the mock site, runs the addon against it, checks both sides.
set -e
cd "$(dirname "$0")/../.."
PORT="${PORT:-$((20000 + $$ % 20000))}"
mkdir -p .tmp
python3 tests/mock-cms/server.py "$PORT" > .tmp/mock-cms.log 2>&1 &
MOCK=$!
trap 'kill $MOCK 2>/dev/null' EXIT INT TERM HUP PIPE
sleep 0.5
kill -0 $MOCK 2>/dev/null || { cat .tmp/mock-cms.log; exit 1; }
for _ in $(seq 1 20); do
	curl -sf "http://127.0.0.1:$PORT/test/health" > /dev/null && break
	sleep 0.5
done
luajit tests/integration/run.lua "http://127.0.0.1:$PORT" 60
python3 tests/mock-cms/verify.py "http://127.0.0.1:$PORT" 10
