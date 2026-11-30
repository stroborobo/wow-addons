#!/bin/sh
# The virtual Xbox gamepad for end-to-end tests in WoW (OpenJoystickDriver).
# One gamepad stays connected and reads frames from a FIFO, so WoW doesn't see a
# gamepad connect and disconnect for every test. Frames are JSON lines for
# `ojd virtual feed`: {"buttons":[...],"dpad":[...],"axes":{...},
# "holdMilliseconds":N}.
#
#   tools/gamepad.sh start | stop | status
#   tools/gamepad.sh send FRAMES.jsonl   # plays them, returns when they're done
#   tools/gamepad.sh reload [BUTTON]     # presses the reload macro (default North)
#                                    # and waits until Probe's file is saved
#
# send and reload refuse unless WoW is the frontmost app: without focus WoW
# drops the input and the test fails silently.
set -eu

dir=${PAD_DIR:-"${TMPDIR:-/tmp}/wow-pad"}
fifo="$dir/pad.fifo"
pidfile="$dir/pad.pid"
wow_app=${WOW_APP:-"Wow"} # the name lsappinfo reports for the client
# the client's first account folder; an unmatched glob stays literal, so a
# missing file fails loudly with this path
account_sv() { set -- "${WOW_DIR:-/Applications/World of Warcraft}/_forever_/WTF/Account"/*/SavedVariables/"$1"; echo "$1"; }
probe_sv=${PROBE_SV:-$(account_sv Bo_Probe.lua)}

running() { [ -f "$pidfile" ] && kill -0 "$(cat "$pidfile")" 2>/dev/null; }

need_running() { running || { echo "gamepad not running: tools/gamepad.sh start" >&2; exit 1; }; }

need_focus() {
    front=$(lsappinfo info -only name "$(lsappinfo front)" | sed -n 's/^"\(.*\)" ASN.*/\1/p')
    [ "$front" = "$wow_app" ] || { echo "WoW is not in front (front: $front); click into WoW first" >&2; exit 1; }
}

# Sums holdMilliseconds over all frames, so send can wait until they're played.
duration_ms() { grep -o '"holdMilliseconds":[0-9]*' "$1" | awk -F: '{s += $2} END {print s + 0}'; }

case ${1:-} in
start)
    running && { echo "already running (pid $(cat "$pidfile"))"; exit 0; }
    mkdir -p "$dir"
    [ -p "$fifo" ] || mkfifo "$fifo"
    # Opening the FIFO read-write keeps it open between writers, so the feed
    # never sees end of input and the gamepad stays connected.
    nohup sh -c 'exec 3<>"$1"; exec ojd virtual feed --as game-controller-compatible <&3' sh "$fifo" \
        >"$dir/feed.log" 2>&1 &
    echo $! >"$pidfile"
    sleep 1
    running || { cat "$dir/feed.log" >&2; exit 1; }
    echo "gamepad started (pid $(cat "$pidfile"))"
    ;;
stop)
    running && kill "$(cat "$pidfile")"
    rm -f "$pidfile"
    echo "gamepad stopped"
    ;;
status)
    running && echo "running (pid $(cat "$pidfile"))" || { echo "not running"; exit 1; }
    ;;
send)
    [ -f "${2:-}" ] || { echo "usage: tools/gamepad.sh send FRAMES.jsonl" >&2; exit 2; }
    need_running; need_focus
    cat "$2" >"$fifo"
    sleep "$(awk -v ms="$(duration_ms "$2")" 'BEGIN {print ms / 1000}')"
    ;;
reload)
    need_running; need_focus
    # BSD stat and date; GNU coreutils may come first on the PATH
    before=$(/usr/bin/stat -f %m "$probe_sv")
    printf '{"buttons":["%s"],"holdMilliseconds":120}\n{"holdMilliseconds":100}\n' "${2:-North}" >"$fifo"
    i=0
    while [ "$(/usr/bin/stat -f %m "$probe_sv")" = "$before" ]; do
        i=$((i + 1))
        [ $i -le 60 ] || { echo "no save within 60 s: did the reload macro run?" >&2; exit 1; }
        sleep 1
    done
    sleep 8 # the UI keeps loading after the save; input before that is lost
    echo "saved $(/bin/date -r "$(/usr/bin/stat -f %m "$probe_sv")" +%T)"
    ;;
*)
    sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'
    exit 2
    ;;
esac
