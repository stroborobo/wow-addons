#!/bin/sh
# Archive each client's WTF folder (settings, SavedVariables, macros) before
# anything writes to it: a test session, a script, a manual edit. Time Machine
# skips the WoW folder, so this is the only copy. Pass flavor names (e.g.
# _forever_) to limit which clients; prints each archive's path.
# TODO(feat): no pruning; at ~3 MB per archive, add it if the folder grows.
set -eu

wow=${WOW_DIR:-"/Applications/World of Warcraft"}
dest=${WTF_BACKUP_DIR:-"$HOME/Documents/wow profiles/wtf backups"}
stamp=$(date +%Y-%m-%d\ %H%M%S)

if [ $# -eq 0 ]; then
    [ -d "$wow" ] || { echo "no WoW folder at $wow (set WOW_DIR)" >&2; exit 1; }
    set -- $(cd "$wow" && ls -d _*_ 2>/dev/null) || true
    [ $# -gt 0 ] || { echo "no _*_ client folder in $wow (set WOW_DIR)" >&2; exit 1; }
fi

mkdir -p "$dest"
for flavor in "$@"; do
    [ -d "$wow/$flavor/WTF" ] || { echo "no WTF folder in $wow/$flavor" >&2; exit 1; }
    archive="$dest/$flavor $stamp.tar.gz"
    # a half-written archive must not look like a backup
    tar -czf "$archive.part" -C "$wow/$flavor" WTF || { rm -f "$archive.part"; exit 1; }
    mv "$archive.part" "$archive"
    echo "$archive"
done
