#!/bin/sh
# Runs the offline tests: every tools/*-smoke.lua and tools/test-*.lua, and
# the Reflex tracking replay of data/traces/reflex-tracking-login.txt. None
# needs a game install. One line per test; a failed test's output follows
# its line. Exit 0 when all pass, 1 if one failed, 2 on bad usage.
#
# Usage: direnv exec . tools/test.sh [--sim]
#   --sim  also runs tools/sim.sh --test for each folder in sim/tests/
#          (needs the Forever install; up to a minute per addon)
# Uses lua from PATH: run it through the dev shell (direnv exec . ...) for
# Lua 5.1 and the simulator image.
set -u
cd "$(dirname "$0")/.." || exit 1

sim=false
case "${1-}" in
    "") ;;
    --sim) sim=true ;;
    *) sed -n 2,11p "$0"; exit 2 ;;
esac

command -v lua >/dev/null ||
    { echo "no lua on PATH: run it through the dev shell (direnv exec . tools/test.sh)" >&2; exit 2; }

failed=0
# run NAME COMMAND...: one line per test, the output only on failure
run() {
    name=$1; shift
    if out=$("$@" 2>&1); then
        echo "ok      $name"
    else
        echo "FAILED  $name"
        printf '%s\n' "$out" | sed 's/^/    /'
        failed=1
    fi
}

for t in tools/*-smoke.lua tools/test-*.lua; do
    run "$t" lua "$t"
done
run "tools/replay-tracking.lua data/traces/reflex-tracking-login.txt" \
    lua tools/replay-tracking.lua data/traces/reflex-tracking-login.txt

if $sim; then
    for d in sim/tests/*/; do
        addon=$(basename "$d")
        run "tools/sim.sh --test $addon" tools/sim.sh --test "$addon"
    done
fi

exit $failed
