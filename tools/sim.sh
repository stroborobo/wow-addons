#!/bin/sh
# Runs addons offline in wow-ui-sim (an offline WoW UI simulator), natively
# from its macOS release. No game client needed; the WoW install is only
# read (Blizzard's UI and textures), and SavedVariables go to a temporary
# WTF folder, never to the real one.
#
# Usage: tools/sim.sh ADDON...        load test: Lua errors of the named addons
#        tools/sim.sh --test ADDON    run sim/tests/ADDON/*.lua in the simulator
#   ADDON folders come from the Forever install (symlinks resolved), plus
#   the shim addons sim/!BoSimShim and sim/!BoSimShimSecure. Exit 0 when
#   the addons load without Lua errors or all tests pass, 1 otherwise
#   (details in the folder printed last), 2 on bad usage.
# The simulator's disk image comes from the dev shell (flake input
# wow-ui-sim, hash pinned in flake.lock), so enter it first (direnv). The
# image stays mounted under SIM_CACHE after a run.
# Env: WOW_DIR (install root), SIM_CACHE, SIM_TIMEOUT (seconds, default 180).
set -eu
[ $# -ge 1 ] || { sed -n 2,13p "$0"; exit 2; }
test_mode=false
if [ "$1" = "--test" ]; then test_mode=true; shift; [ $# -eq 1 ] || { sed -n 2,13p "$0"; exit 2; }; fi
repo=$(cd "$(dirname "$0")/.." && pwd)
wow=${WOW_DIR:-"/Applications/World of Warcraft"}
cache=${SIM_CACHE:-"$HOME/.cache/bo-wow-sim"}
dmg=$(readlink "$repo/.wow-ui-sim.dmg") ||
    { echo "no $repo/.wow-ui-sim.dmg: the dev shell links it (direnv allow, or nix develop)" >&2; exit 2; }
# one mount point per image, so a new version gets a new one
mnt="$cache/mnt-$(basename "$dmg")"
sim="$mnt/WoW Sim Forever.app/Contents/MacOS/wow-sim"

if [ ! -x "$sim" ]; then
    mkdir -p "$mnt"
    hdiutil attach -quiet -nobrowse -readonly -mountpoint "$mnt" "$dmg"
fi

OUT=$(mktemp -d "${TMPDIR:-/tmp}/bo-wow-sim.XXXXXX")
mkdir -p "$OUT/addons" "$OUT/wtf"
cp -R "$repo/sim/!BoSimShim" "$repo/sim/!BoSimShimSecure" "$OUT/addons/"
# Each named addon comes with the addons its TOC requires (Bo_Core and
# the like), one level deep.
copy() {
    [ -d "$OUT/addons/$1" ] && return 0
    # The repo's own addon first: the install links to one checkout (main), so
    # a test run in a worktree would otherwise test main's code.
    src="$repo/src/$1"
    [ -d "$src" ] || src="$wow/_forever_/Interface/AddOns/$1"
    [ -d "$src" ] || { echo "no addon $1 in $wow/_forever_" >&2; exit 2; }
    cp -RL "$src" "$OUT/addons/"
}
for a in "$@"; do
    copy "$a"
    deps=$(sed -En 's/^## *(Dependencies|RequiredDeps): *//p' "$OUT/addons/$a/$a.toc" | tr -d '\r' | tr ',' ' ')
    for d in $deps; do copy "$d"; done
done

# The simulator pins an older Forever build than the installed one; the newer
# UI source is the one we want to test against. Without the flag the
# simulator asks in a dialog on screen. The alarm stops a run whose events
# call each other for good (a stub that fires the event it answers).
run() {
    WOW_INSTALL_PATH="$wow" WOW_SIM_NO_SOUND=1 perl -e 'alarm shift; exec @ARGV' \
        "${SIM_TIMEOUT:-180}" "$sim" --allow-ui-version-mismatch \
        --addons-path "$OUT/addons" --session-wtf-path "$OUT/wtf" "$@"
}

if $test_mode; then
    tests="$repo/sim/tests/$1"
    [ -d "$tests" ] || { echo "no tests in $tests" >&2; exit 2; }
    mkdir -p "$OUT/addons/$1/tests"
    cp "$tests"/*.lua "$OUT/addons/$1/tests/"
    status=0
    run run-tests "$1" >"$OUT/tests.log" 2>&1 || status=$?
    grep -a -e '✓' -e '✗' -e 'expected' -e 'tests, ' "$OUT/tests.log" | sed 's/\x1b\[[0-9;]*m//g'
    echo "details: $OUT" >&2
    [ $status -eq 0 ] || exit 1
    exit 0
fi

run --no-saved-vars lua-errors >"$OUT/errors.json" 2>"$OUT/stderr.log" || true

status=0
python3 - "$OUT/errors.json" "$@" <<'PY' || status=$?
import json, re, sys, collections
errors = json.load(open(sys.argv[1]))
wanted = sys.argv[2:]
counts = collections.Counter()
for e in errors:
    first = e["message"].split("\n")[0]
    if first.startswith("Lua Error: "):
        continue  # the simulator logs each error twice; keep the bare one
    owner = next((a for a in wanted if f"/{a}/" in e["message"]), None)
    if owner:
        counts[(owner, re.sub(r"^.*?/addons/", "", first)[:160])] += e.get("count", 1)
for (owner, msg), n in sorted(counts.items(), key=lambda kv: -kv[1]):
    print(f"{n:3} {owner}: {msg}")
print(f"{sum(counts.values())} error(s) in {', '.join(wanted)}")
sys.exit(1 if counts else 0)
PY
echo "details: $OUT" >&2
exit $status
