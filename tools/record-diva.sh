#!/usr/bin/env bash
# Records the Diva test sentences, one WAV per sentence, so speech
# recognizers can be compared on the same audio. The sentences live in a
# Markdown note of your own, section "## Sätze", as a numbered list; this
# script only reads it. DIVA_SENTENCES is the note's path (.envrc.local is a
# good place for it).
#
# Usage: direnv exec . tools/record-diva.sh [--status] [--devices]
#   no option  record every sentence that has no recording yet, or whose
#              text changed since it was recorded
#   --status   list each sentence as ok / missing / changed, record nothing
#   --devices  list the microphones ffmpeg sees
# DIVA_MIC picks the microphone by name or index (default: the system input).
#
# Per sentence N: testdata/diva-audio/NN.wav and NN.txt (the text it was
# recorded with). testdata/ is not in git: it holds a recorded voice sample.
set -euo pipefail
cd "$(dirname "$0")/.." # paths below are from the repo root, wherever it is started

case "${1:-}" in
"" | --status | --devices) ;;
*) sed -n 2,17p "$0" >&2; exit 2 ;; # a typo must not start a recording
esac

OUT="testdata/diva-audio"
MIC="${DIVA_MIC:-default}"

if [[ "${1:-}" == "--devices" ]]; then
    ffmpeg -hide_banner -f avfoundation -list_devices true -i "" 2>&1 | sed -n '/audio devices/,$p' | grep '^\[AVF' || true
    exit 0
fi

NOTE="${DIVA_SENTENCES:?set DIVA_SENTENCES to the note with the test sentences}"
[[ -f "$NOTE" ]] || { echo "Note not found: $NOTE" >&2; exit 1; }
mkdir -p "$OUT"

# Numbered list items under "## Sätze" as "NN<TAB>text"; indented lines
# continue the item before them.
sentences() {
    awk '
        /^## Sätze/ { on = 1; next }
        on && /^#/ { on = 0 }
        !on { next }
        /^[0-9]+\. / {
            if (id != "") printf "%02d\t%s\n", id, text
            id = $1; sub(/\.$/, "", id)
            text = $0; sub(/^[0-9]+\. +/, "", text)
            next
        }
        id != "" && /^    [^ ]/ { line = $0; sub(/^ +/, "", line); text = text " " line; next }
        { if (id != "") printf "%02d\t%s\n", id, text; id = "" }
        END { if (id != "") printf "%02d\t%s\n", id, text }
    ' "$NOTE"
}

LIST="$(sentences)"
[[ -n "$LIST" ]] || { echo "No numbered sentences under '## Sätze' in $NOTE" >&2; exit 1; }
DUPES="$(cut -f1 <<<"$LIST" | sort | uniq -d)"
[[ -z "$DUPES" ]] || { echo "Sentence numbers used twice in the note: $DUPES - renumber before recording" >&2; exit 1; }

state() { # id text -> ok | missing | changed
    if [[ ! -f "$OUT/$1.wav" || ! -f "$OUT/$1.txt" ]]; then echo missing
    elif [[ "$(cat "$OUT/$1.txt")" == "$2" ]]; then echo ok
    else echo changed; fi
}

if [[ "${1:-}" == "--status" ]]; then
    while IFS=$'\t' read -r id text; do
        printf '%-8s %s  %s\n' "$(state "$id" "$text")" "$id" "$text"
    done <<<"$LIST"
    exit 0
fi

# One recording: Enter starts, Enter stops. Written to a temp file first, so
# an aborted take never leaves a half WAV behind.
record() { # id text
    local tmp="$OUT/.$1.wav"
    rm -f "$tmp"
    ffmpeg -hide_banner -loglevel error -f avfoundation -i ":$MIC" -ac 1 -ar 16000 "$tmp" </dev/null &
    local pid=$!
    read -r -p "  recording... Enter to stop " </dev/tty
    kill -INT "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    [[ -s "$tmp" ]] || { echo "  nothing recorded (microphone permission for this terminal?)" >&2; rm -f "$tmp"; return 1; }
    mv "$tmp" "$OUT/$1.wav"
    printf '%s' "$2" >"$OUT/$1.txt"
}

todo=0
while IFS=$'\t' read -r id text; do
    [[ "$(state "$id" "$text")" == ok ]] && continue
    todo=$((todo + 1))
    while true; do
        printf '\n%s  %s\n' "$id" "$text"
        read -r -p "  Enter: record, s: skip, q: quit " key </dev/tty
        case "$key" in
            q) echo "Stopped; run again to continue."; exit 0 ;;
            s) break ;;
        esac
        record "$id" "$text" || continue
        read -r -p "  Enter: next, r: record again " key </dev/tty
        [[ "$key" == r ]] || break
    done
done <<<"$LIST"
[[ $todo -gt 0 ]] && echo "Done." || echo "Every sentence is recorded."
