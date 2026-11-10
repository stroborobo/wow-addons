#!/bin/sh
# Loads addons in wow-ui-sim (an offline WoW UI simulator) and reports their Lua
# errors. Runs in Docker, with the WoW install mounted read-only and copies of
# the addons; SavedVariables are not loaded. No game client needed.
#
# Usage: tools/sim.sh ADDON...    e.g. tools/sim.sh OPie
#   ADDON folders come from the Forever install (symlinks resolved), plus
#   the shim addons sim/!BoSimShim and sim/!BoSimShimSecure. Exit 0 when
#   the named addons load without Lua errors, 1 when they have errors
#   (summary on stdout, full JSON in $OUT/errors.json).
# Env: WOW (install root), SIM_CACHE, DOCKER_CONTEXT (default orbstack).
set -eu
[ $# -ge 1 ] || { sed -n 2,10p "$0"; exit 2; }
repo=$(cd "$(dirname "$0")/.." && pwd)
wow=${WOW:-"/Applications/World of Warcraft"}
version=v0.1.40
cache=${SIM_CACHE:-"$HOME/.cache/bo-wow-sim"}
bin="$cache/wow-ui-sim-$version-forever-linux-x86_64"
export DOCKER_CONTEXT=${DOCKER_CONTEXT:-orbstack}

if [ ! -x "$bin/wow-sim" ]; then
    mkdir -p "$cache"
    url="https://github.com/Osso/wow-ui-sim/releases/download/$version/wow-ui-sim-$version-forever-linux-x86_64.tar.gz"
    echo "downloading $url (about 170 MB)" >&2
    curl -fsSL "$url" | tar xz -C "$cache"
fi
if ! docker image inspect bo-wow-sim >/dev/null 2>&1; then
    docker build --load -q -t bo-wow-sim "$repo/sim" >&2
fi

OUT=$(mktemp -d "${TMPDIR:-/tmp}/bo-wow-sim.XXXXXX")
mkdir -p "$OUT/addons" "$OUT/wtf" "$cache/ui"
cp -R "$repo/sim/!BoSimShim" "$repo/sim/!BoSimShimSecure" "$OUT/addons/"
for a in "$@"; do
    src="$wow/_forever_/Interface/AddOns/$a"
    [ -d "$src" ] || { echo "no addon $a in $wow/_forever_" >&2; exit 2; }
    cp -RL "$src" "$OUT/addons/"
done

# The simulator pins an older Forever build than the installed one; the newer
# UI source is the one we want to test against.
docker run --rm -v "$bin":/sim:ro -v "$wow":/wow:ro -v "$OUT":/run \
    -v "$cache/ui":/root/.cache -e WOW_INSTALL_PATH=/wow -e WOW_SIM_NO_SOUND=1 \
    bo-wow-sim /sim/wow-sim --addons-path /run/addons --session-wtf-path /run/wtf \
    --no-saved-vars --allow-ui-version-mismatch lua-errors \
    >"$OUT/errors.json" 2>"$OUT/stderr.log" || true

python3 - "$OUT/errors.json" "$@" <<'PY'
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
status=$?
echo "details: $OUT" >&2
exit $status
