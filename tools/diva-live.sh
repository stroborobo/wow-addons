#!/usr/bin/env bash
# Records the microphone through a whole play session, cuts it into one clip
# per Diva send, and lets me correct what I really said, so speech recognizers
# can be compared on real play audio. The cut points come from Diva's log
# (BoDivaDB.log: opened = binding opened the box, time = sent), which WoW
# writes to disk only on /reload or logout: cut after that.
#
# Usage: direnv exec <repo> <repo>/tools/diva-live.sh <command>, from anywhere
#   record    record until Ctrl-C (or q); start it before playing
#   cut       cut every recorded session into clips, for sends not cut yet
#   review    play each clip without a transcript, show what dictation
#             heard, and save what I really said (Enter: heard it right,
#             r: again, -: drop, q: stop, any text: the correction)
#   status    count clips per session: transcribed / open / dropped
#   devices   list the microphones ffmpeg sees
# DIVA_MIC picks the microphone by name or index (default: the system input).
#
# Per session testdata/diva-live/<start>/: session.wav, start and stop (epoch
# seconds; stop is missing where the recording had no gap filling), and per
# send <time>.wav, <time>.heard.txt (what dictation typed, Apple's
# result), <time>.txt (what I said, from review) or <time>.dropped.
# testdata/ is not in git: it is my voice. session.wav stays for re-cutting;
# delete it by hand once the clips are reviewed.
set -euo pipefail
cd "$(dirname "$0")/.." # paths below are from the repo root, wherever it is started

OUT="testdata/diva-live"
LOG="${DIVA_LOG:-/Applications/World of Warcraft/_forever_/WTF/Account/ACCOUNT/SavedVariables/Bo_Diva.lua}"
MIC="${DIVA_MIC:-default}"
PAD=1        # seconds of audio kept before opening and after sending
NO_OPEN=20   # seconds before the send when the log has no usable opening time
MAX_OPEN=60  # an opening longer ago than this belongs to an earlier, unsent box

usage() { sed -n '8,16p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }

# Diva's log as "time<TAB>opened<TAB>said", oldest first; opened is 0 when
# the box was not opened by the binding. Tabs and newlines in said become
# spaces.
sends() {
    [[ -f "$LOG" ]] || { echo "Diva log not found: $LOG (set DIVA_LOG)" >&2; exit 1; }
    lua - "$LOG" <<'EOF'
dofile(arg[1])
local log = BoDivaDB and BoDivaDB.log or {}
for i = #log, 1, -1 do
    local e = log[i]
    if e.time and e.said then
        print(string.format("%d\t%d\t%s", e.time, e.opened or 0, (e.said:gsub("[\t\n]", " "))))
    end
end
EOF
}

record() {
    local dir
    dir="$OUT/$(date +%Y-%m-%d_%H%M%S)"
    mkdir -p "$dir"
    echo "Recording to $dir - Ctrl-C or q to stop."
    # Written right before ffmpeg starts; its startup delay is well inside PAD.
    date +%s >"$dir/start"
    # The microphone delivers about 11% fewer samples than its timestamps
    # say (measured: 17.9 s of audio per 20 s). aresample fills those gaps
    # with silence from the timestamps, so audio time stays wall-clock time
    # and the log's times cut at the right place.
    ffmpeg -hide_banner -loglevel error -f avfoundation -i ":$MIC" \
        -af aresample=async=1:first_pts=0 -ac 1 -ar 16000 "$dir/session.wav" || true
    date +%s >"$dir/stop"
    [[ -s "$dir/session.wav" ]] || { echo "Nothing recorded (microphone permission for this terminal?)" >&2; exit 1; }
    echo "Stopped: $(du -h "$dir/session.wav" | cut -f1). After /reload or logout: tools/diva-live.sh cut"
}

cut_all() {
    local list dir start stop length scale new=0
    list="$(sends)"
    for dir in "$OUT"/*/; do
        dir="${dir%/}"
        [[ -s "$dir/session.wav" && -f "$dir/start" ]] || continue
        start="$(cat "$dir/start")"
        length="$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$dir/session.wav")"
        # Sessions without a stop file were recorded before the gap filling:
        # their audio runs short of the clock, so clock seconds are scaled
        # down to audio seconds. The file's last write is the stop time.
        if [[ -f "$dir/stop" ]]; then
            stop="$(cat "$dir/stop")"; scale=1
        else
            stop="$(/usr/bin/stat -f %m "$dir/session.wav")" # BSD stat; GNU stat may come first on the PATH
            scale="$(awk -v l="$length" -v w=$((stop - start)) 'BEGIN { print l / w }')"
        fi
        while IFS=$'\t' read -r sent opened said; do
            [[ -n "$sent" ]] || continue
            (( sent >= start && sent <= stop )) || continue
            [[ -f "$dir/$sent.wav" ]] && continue
            (( opened > 0 && sent - opened <= MAX_OPEN )) || opened=$((sent - NO_OPEN))
            local from to
            from="$(awk -v t=$((opened - start - PAD)) -v s="$scale" 'BEGIN { t *= s; printf "%.2f", t < 0 ? 0 : t }')"
            to="$(awk -v t=$((sent - start + PAD)) -v s="$scale" 'BEGIN { printf "%.2f", t * s }')"
            ffmpeg -hide_banner -loglevel error -ss "$from" -to "$to" -i "$dir/session.wav" "$dir/.$sent.wav" </dev/null
            mv "$dir/.$sent.wav" "$dir/$sent.wav"
            printf '%s' "$said" >"$dir/$sent.heard.txt"
            new=$((new + 1))
        done <<<"$list"
    done
    echo "$new new clips. Next: tools/diva-live.sh review"
}

# Plays a clip and counts the seconds, so silence is visibly silence. Quiet
# clips are raised to -6 dB peak for listening only; the file stays as
# recorded, which is what recognizers get.
play() { # clip seconds loudest-dB
    local player start=$SECONDS file="$1" gain
    gain="$(awk -v l="$3" 'BEGIN { g = -6 - l; if (g > 0) printf "%.1f", g }')"
    if [[ -n "$gain" ]]; then
        file="${TMPDIR:-/tmp}/diva-review.wav"
        ffmpeg -hide_banner -loglevel error -y -i "$1" -af "volume=${gain}dB" "$file" </dev/null
    fi
    afplay "$file" & player=$!
    while kill -0 "$player" 2>/dev/null; do
        printf '\r  > playing %d of %s s ' $((SECONDS - start)) "$2"
        sleep 0.2
    done
    printf '\r  - played %s s          \n' "$2"
}

review() {
    local clip dir id clips=()
    for clip in "$OUT"/*/[0-9]*.wav; do
        [[ -f "$clip" ]] || continue
        dir="$(dirname "$clip")"; id="$(basename "$clip" .wav)"
        [[ -f "$dir/$id.txt" || -f "$dir/$id.dropped" ]] || clips+=("$clip")
    done
    (( ${#clips[@]} )) || { echo "Every clip is reviewed."; return; }
    echo "After each clip: Enter = dictation heard it right, r = play again,"
    echo "- = drop (nothing said, unusable), q = stop; anything else is saved"
    echo "as what I really said."
    local n=0 heard length loud answer
    for clip in "${clips[@]}"; do
        n=$((n + 1))
        dir="$(dirname "$clip")"; id="$(basename "$clip" .wav)"
        heard="$(cat "$dir/$id.heard.txt")"
        length="$(printf '%.0f' "$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$clip")")"
        loud="$(ffmpeg -hide_banner -i "$clip" -af volumedetect -f null - 2>&1 </dev/null | sed -n 's/.*max_volume: \(.*\) dB/\1/p')"
        printf '\n[%d/%d] %s %s, loudest %s dB\n' "$n" "${#clips[@]}" \
            "$(basename "$dir")" "$(printf '%(%H:%M:%S)T' "$id")" "$loud"
        if [[ -n "$heard" ]]; then printf '  heard: %s\n' "$heard"
        else printf '  heard: nothing, the box stayed empty\n'; fi
        play "$clip" "$length" "$loud"
        while true; do
            read -r -p "  > " answer </dev/tty || answer=q
            case "$answer" in
                r) play "$clip" "$length" "$loud" ;;
                q) echo "Stopped; run again to continue."; return ;;
                -) : >"$dir/$id.dropped"; echo "  dropped"; break ;;
                "")
                    if [[ -z "$heard" ]]; then echo "  nothing was heard: type what you said, or - to drop"; continue; fi
                    printf '%s' "$heard" >"$dir/$id.txt"; echo "  saved as heard"; break ;;
                *) printf '%s' "$answer" >"$dir/$id.txt"; echo "  saved"; break ;;
            esac
        done
    done
    echo "Every clip is reviewed."
}

status() {
    local dir all transcribed dropped
    for dir in "$OUT"/*/; do
        [[ -d "$dir" ]] || continue
        all=$(find "$dir" -maxdepth 1 -name '[0-9]*.wav' | wc -l)
        transcribed=$(find "$dir" -maxdepth 1 -name '[0-9]*.txt' ! -name '*.heard.txt' | wc -l)
        dropped=$(find "$dir" -maxdepth 1 -name '*.dropped' | wc -l)
        printf '%s  %d clips: %d transcribed, %d open, %d dropped\n' \
            "$(basename "$dir")" "$all" "$transcribed" $((all - transcribed - dropped)) "$dropped"
    done
}

mkdir -p "$OUT"
case "${1:-}" in
    record) record ;;
    cut) cut_all ;;
    review) review ;;
    status) status ;;
    devices) ffmpeg -hide_banner -f avfoundation -list_devices true -i "" 2>&1 | sed -n '/audio devices/,$p' | grep '^\[AVF' || true ;;
    *) usage ;;
esac
