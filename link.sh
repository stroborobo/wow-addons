#!/bin/sh
# Symlink every addon in src/ into the AddOns folder of each installed WoW
# client. Pass flavor names (e.g. _retail_ _classic_era_) to limit which clients.
# Which client actually loads an addon is decided by the Interface line in its TOC.
set -eu

repo=$(cd "$(dirname "$0")" && pwd)
wow=${WOW_DIR:-"/Applications/World of Warcraft"}

if [ $# -eq 0 ]; then
    set -- $(cd "$wow" && ls -d _*_)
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
        ln -sfn "${src%/}" "$dest"
        echo "$flavor: linked $name"
    done
done
