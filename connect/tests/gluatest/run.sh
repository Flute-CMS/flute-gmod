#!/bin/sh
# Runs lua/tests on a real srcds through GLuaTest's docker runner, plus a sync over the engine's HTTP
# against the mock site. Needs docker and a GLuaTest checkout: GLUATEST=/path/to/GLuaTest sh tests/gluatest/run.sh
# host.docker.internal resolves on Docker Desktop and OrbStack; plain Linux docker needs --add-host.
set -e
cd "$(dirname "$0")/../.."
[ -n "$GLUATEST" ] || { echo "set GLUATEST to a GLuaTest checkout"; exit 1; }
ROOT=$(pwd)
WORK="$ROOT/.tmp/gluatest"
rm -rf "$WORK"
mkdir -p "$WORK/project"
cp -R lua "$WORK/project/"
cp tests/gluatest/http.lua "$WORK/project/lua/tests/flute/http.lua"
cp -R "$GLUATEST/docker" "$WORK/docker"
sed -i.bak "s|^TMP_BASE=.*|TMP_BASE=\"$WORK/runner\"|" "$WORK/docker/run_local.sh"
python3 tests/mock-cms/server.py 18932 > "$WORK/mock.log" 2>&1 &
MOCK=$!
trap 'kill $MOCK 2>/dev/null' EXIT INT TERM HUP
sleep 0.5
kill -0 $MOCK
cd "$WORK"
EXTRA_STARTUP_ARGS=-allowlocalhttp bash docker/run_local.sh --project "$WORK/project" --branch "${BRANCH:-x86-64}" --timeout 4
