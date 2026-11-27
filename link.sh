#!/bin/sh
# Symlink every addon in src/ into the AddOns folder of each installed WoW
# client. Pass flavor names (e.g. _retail_ _classic_era_) to limit which clients.
# Which client actually loads an addon is decided by the Interface line in its TOC.
set -eu

repo=$(cd "$(dirname "$0")" && pwd)
wow=${WOW_DIR:-"/Applications/World of Warcraft"}

if [ $# -eq 0 ]; then
    [ -d "$wow" ] || { echo "no WoW folder at $wow (set WOW_DIR)" >&2; exit 1; }
    set -- $(cd "$wow" && ls -d _*_ 2>/dev/null) || true
    [ $# -gt 0 ] || { echo "no _*_ client folder in $wow (set WOW_DIR)" >&2; exit 1; }
fi

for flavor in "$@"; do
    addons="$wow/$flavor/Interface/AddOns"
    [ -d "$addons" ] || { echo "skip $flavor: no Interface/AddOns"; continue; }

    # Drop links into this repo whose source is gone (renamed or moved to wip/).
    for link in "$addons"/*; do
        [ -L "$link" ] || continue
        case $(readlink "$link") in
            "$repo"/*) [ -e "$link" ] || { rm "$link"; echo "$flavor: removed stale $(basename "$link")"; } ;;
        esac
    done

    for src in "$repo"/src/*/; do
        name=$(basename "$src")
        dest="$addons/$name"
        if [ -e "$dest" ] && [ ! -L "$dest" ]; then
            echo "$flavor: $name exists and is not a symlink, leaving it alone"
            continue
        fi
        # a link into another checkout is not ours to replace
        if [ -L "$dest" ]; then
            case $(readlink "$dest") in
                "$repo"/*) ;;
                *) echo "$flavor: $name links outside this repo ($(readlink "$dest")), leaving it alone" >&2; continue ;;
            esac
        fi
        ln -sfn "${src%/}" "$dest"
        echo "$flavor: linked $name"
    done
done
