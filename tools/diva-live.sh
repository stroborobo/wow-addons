#!/usr/bin/env bash
# Records the microphone through a whole play session, then pairs each Diva
# send with the stretch of audio where it was said, and lets you correct what
# was really said, so speech recognizers can be compared on real play audio.
# The sends come from Diva's log (BoDivaDB.log: opened = binding opened the
# box, time = sent), which WoW writes to disk only on /reload or logout:
# review after that.
#
# Usage: direnv exec <repo> <repo>/tools/diva-live.sh <command>, from anywhere
#   record    record until Ctrl-C (or q); start it before playing
#   review    for each send: pick the stretch of speech it was said in, then
#             confirm or correct the text (keys are shown on screen)
#   status    count sends per session: transcribed / open / dropped
#   devices   list the microphones ffmpeg sees
# DIVA_MIC picks the microphone by name or index (default: the system input).
#
# Per session testdata/diva-live/<start>/: session.wav, start and stop (epoch
# seconds; stop is missing where the recording had no gap filling),
# segments (stretches of speech, found once), and per send <time>.wav (the
# clip), <time>.heard.txt (what dictation typed, Apple's result), <time>.txt
# (what was said) or <time>.dropped, <time>.seg (start and end of the
# picked stretch, seconds into the session).
# testdata/ is not in git: it holds a recorded voice sample.
set -euo pipefail
if [ "${BASH_VERSINFO[0]}" -lt 4 ]; then
    echo "needs bash 4+ (macOS ships 3.2): run it through the dev shell, direnv exec . tools/diva-live.sh" >&2
    exit 2
fi
cd "$(dirname "$0")/.." # paths below are from the repo root, wherever it is started

OUT="testdata/diva-live"
# the client's first account folder; an unmatched glob stays literal, so a
# missing file fails loudly with this path
account_sv() { set -- "${WOW_DIR:-/Applications/World of Warcraft}/_forever_/WTF/Account"/*/SavedVariables/"$1"; echo "$1"; }
LOG="${DIVA_LOG:-$(account_sv Bo_Diva.lua)}"
MIC="${DIVA_MIC:-default}"
CLIP_PAD=0.3   # seconds kept around a stretch of speech in the clip
LOOK_BACK=8    # the first guess may start this many seconds before the box
               # opened: sessions without gap filling are off by a few seconds

usage() { sed -n '9,15p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }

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
    date +%s >"$dir/start"
    # The microphone delivers about 11% fewer samples than its timestamps
    # say (measured: 17.9 s of audio per 20 s). aresample fills those gaps
    # with silence from the timestamps, so audio time stays wall-clock time.
    ffmpeg -hide_banner -loglevel error -f avfoundation -i ":$MIC" \
        -af aresample=async=1:first_pts=0 -ac 1 -ar 16000 "$dir/session.wav" || true
    date +%s >"$dir/stop"
    [[ -s "$dir/session.wav" ]] || { echo "Nothing recorded (microphone permission for this terminal?)" >&2; exit 1; }
    echo "Stopped: $(du -h "$dir/session.wav" | cut -f1). After /reload or logout: tools/diva-live.sh review"
}

duration() { ffprobe -v error -show_entries format=duration -of csv=p=0 "$1"; }

# Stretches of speech as "start end" lines, seconds into the file, between
# from and to: whatever is 7 dB louder than that range's average, with
# pauses under 0.8 s bridged and blips under 0.4 s (clicks) left out.
spans() { # wav from to min-silence
    local mean
    mean="$(ffmpeg -hide_banner -ss "$2" -to "$3" -i "$1" -af volumedetect -f null - </dev/null 2>&1 |
        sed -n 's/.*mean_volume: \(.*\) dB/\1/p')"
    ffmpeg -hide_banner -ss "$2" -to "$3" -i "$1" \
        -af "silencedetect=noise=$(awk -v m="$mean" 'BEGIN { print m + 7 }')dB:d=$4" -f null - </dev/null 2>&1 |
        awk -v off="$2" -v total="$(awk -v a="$2" -v b="$3" 'BEGIN { print b - a }')" '
            function flush() { if (n && e - st >= 0.4) printf "%.2f %.2f\n", off + st, off + e }
            function span(a, b) {
                if (n && a - e < 0.8) { e = b; return }
                flush(); st = a; e = b; n = 1
            }
            /silence_start/ { s = $NF + 0; if (s > from) span(from, s) }
            /silence_end/ { sub(/ \|.*/, ""); from = $NF + 0 }
            END { if (total > from) span(from, total); flush() }'
}

# Game sound can keep a whole minute above the session's threshold. A
# stretch longer than MAX_STRETCH is looked at again with a threshold from
# its own average and shorter pauses; what stays too long is cut into
# CHUNK pieces, so every send still finds its own piece.
MAX_STRETCH=8
CHUNK=5
refine() { # wav from to depth
    if (( $4 >= 2 )); then
        awk -v a="$2" -v b="$3" -v c="$CHUNK" 'BEGIN { for (t = a; t < b; t += c) printf "%.2f %.2f\n", t, (t + c < b ? t + c : b) }'
        return
    fi
    local a b
    while read -r a b; do
        if awk -v a="$a" -v b="$b" -v m="$MAX_STRETCH" 'BEGIN { exit !(b - a > m) }'; then
            refine "$1" "$a" "$b" $(($4 + 1))
        else
            echo "$a $b"
        fi
    done < <(spans "$1" "$2" "$3" 0.3)
}

find_segments() { # session.wav
    local a b
    while read -r a b; do
        if awk -v a="$a" -v b="$b" -v m="$MAX_STRETCH" 'BEGIN { exit !(b - a > m) }'; then
            refine "$1" "$a" "$b" 0
        else
            echo "$a $b"
        fi
    done < <(spans "$1" 0 "$(duration "$1")" 0.5)
}

# One key press into KEY: arrows as left/right/up/down, Enter as enter.
# Returns 1 when a timeout passed without a key.
KEY=""
# Playback runs in the background, where Ctrl-C doesn't reach it: stop it
# whenever the script ends.
PLAYER=""
trap '[[ -n "$PLAYER" ]] && kill -KILL "$PLAYER" 2>/dev/null; true' EXIT
trap 'exit 130' INT TERM
read_key() { # [timeout]
    local c rest
    if [[ -n "${1:-}" ]]; then IFS= read -rsn1 -t "$1" c </dev/tty || return 1
    else IFS= read -rsn1 c </dev/tty; fi
    if [[ "$c" == $'\e' ]]; then
        # The rest of an arrow's sequence; generous, as keys pressed fast
        # pile up while a clip is being prepared.
        IFS= read -rsn2 -t 0.3 rest </dev/tty || true
        case "$rest" in '[A') c=up ;; '[B') c=down ;; '[C') c=right ;; '[D') c=left ;; *) c=esc ;; esac
    elif [[ -z "$c" ]]; then c=enter
    fi
    KEY="$c"
}

# Plays from..to of the session, raised to -6 dB peak for listening only,
# showing the running second; a key stops it. Leaves the key in KEY, waiting
# for one after the end.
play_until_key() { # session.wav from to
    local tmp="${TMPDIR:-/tmp}/diva-review.wav" loud gain player start=$SECONDS
    ffmpeg -hide_banner -loglevel error -y -ss "$2" -to "$3" -i "$1" "$tmp" </dev/null
    loud="$(ffmpeg -hide_banner -i "$tmp" -af volumedetect -f null - </dev/null 2>&1 | sed -n 's/.*max_volume: \(.*\) dB/\1/p')"
    gain="$(awk -v l="$loud" 'BEGIN { g = -6 - l; if (g > 0) printf "%.1f", g }')"
    if [[ -n "$gain" ]]; then
        ffmpeg -hide_banner -loglevel error -y -ss "$2" -to "$3" -i "$1" -af "volume=${gain}dB" "$tmp" </dev/null
    fi
    afplay "$tmp" & player=$!
    PLAYER=$player
    KEY=""
    while kill -0 "$player" 2>/dev/null; do
        printf '\r  > playing %d s ' $((SECONDS - start))
        if read_key 0.1; then kill -KILL "$player" 2>/dev/null || true; break; fi
    done
    # Never wait for afplay without a limit: with keys pressed fast, one
    # hung and the review stopped reading keys.
    local tries=0
    while kill -0 "$player" 2>/dev/null && (( tries < 10 )); do sleep 0.1; tries=$((tries + 1)); done
    kill -KILL "$player" 2>/dev/null || true
    printf '\r  - played          \r'
    [[ -n "$KEY" ]] || read_key
}

mmss() { awk -v t="$1" 'BEGIN { printf "%d:%04.1f", t / 60, t - int(t / 60) * 60 }'; }

# What I really said: Enter keeps what dictation heard, e types it new.
confirm_text() { # dir sent heard
    local line
    echo "  clip saved. Now the text, step 2 of 2:"
    while true; do
        if [[ -n "$3" ]]; then echo "  text: Enter = heard it right, e = type what I said"
        else echo "  text: e = type what I said"; fi
        read_key
        if [[ "$KEY" == enter && -n "$3" ]]; then printf '%s' "$3" >"$1/$2.txt"; echo "  saved as heard"; return; fi
        if [[ "$KEY" == e ]]; then
            read -r -p "  said: " line </dev/tty
            [[ -n "$line" ]] || continue
            printf '%s' "$line" >"$1/$2.txt"; echo "  saved"; return
        fi
    done
}

session_stop() { # dir: the stop file, else the recording's last write
    if [[ -f "$1/stop" ]]; then cat "$1/stop"
    else /usr/bin/stat -f %m "$1/session.wav"; fi # BSD stat; GNU stat may come first on the PATH
}

review_session() { # dir sends-list
    local dir="$1" wav="$1/session.wav" start stop scale=1
    start="$(cat "$dir/start")"
    stop="$(session_stop "$dir")"
    # Without gap filling the audio runs short of the clock; clock seconds
    # are scaled down, for the first guess only.
    [[ -f "$dir/stop" ]] || scale="$(awk -v l="$(duration "$wav")" -v w=$((stop - start)) 'BEGIN { print l / w }')"
    [[ -s "$dir/segments" ]] || find_segments "$wav" >"$dir/segments"
    local -a ss se
    mapfile -t ss < <(cut -d' ' -f1 "$dir/segments")
    mapfile -t se < <(cut -d' ' -f2 "$dir/segments")
    local count=${#ss[@]} cursor=0 sent opened said i j guess from to
    (( count > 0 )) || { echo "$(basename "$dir"): no speech found"; return; }

    while IFS=$'\t' read -r sent opened said; do
        [[ -n "$sent" ]] || continue
        (( sent >= start && sent <= stop )) || continue
        [[ -f "$dir/$sent.dropped" ]] && continue
        if [[ -f "$dir/$sent.txt" ]]; then
            # the next send's speech comes after this one's
            if [[ -f "$dir/$sent.seg" ]]; then
                local done_at
                done_at="$(cut -d' ' -f2 "$dir/$sent.seg")"
                while (( cursor < count )) && awk -v s="${ss[$cursor]}" -v d="$done_at" 'BEGIN { exit !(s < d - 0.01) }'; do
                    cursor=$((cursor + 1))
                done
            fi
            continue
        fi
        (( opened > 0 )) || opened=$((sent - 20))
        guess="$(awk -v t=$((opened - start)) -v s="$scale" -v b="$LOOK_BACK" 'BEGIN { print t * s - b }')"
        i=$cursor
        while (( i < count - 1 )) && awk -v e="${se[$i]}" -v g="$guess" 'BEGIN { exit !(e < g) }'; do
            i=$((i + 1))
        done
        j=$i

        printf '\n%s %s\n' "$(basename "$dir")" "$(printf '%(%H:%M:%S)T' "$sent")"
        if [[ -n "$said" ]]; then printf '  heard: %s\n' "$said"
        else printf '  heard: nothing, the box stayed empty\n'; fi
        echo "  keys: Enter = this is it, right/left = next/previous stretch,"
        echo "        down/up = add/remove the following stretch, space = again,"
        echo "        - = drop this send, q = stop"
        while true; do
            printf '  stretch %d-%d of %d at %s, %.1f s\n' $((i + 1)) $((j + 1)) "$count" \
                "$(mmss "${ss[$i]}")" "$(awk -v a="${ss[$i]}" -v b="${se[$j]}" 'BEGIN { print b - a }')"
            play_until_key "$wav" "${ss[$i]}" "${se[$j]}"
            case "$KEY" in
                right) if (( j < count - 1 )); then i=$((j + 1)); j=$i; fi ;;
                left) if (( i > 0 )); then i=$((i - 1)); j=$i; fi ;;
                down) if (( j < count - 1 )); then j=$((j + 1)); fi ;;
                up) if (( j > i )); then j=$((j - 1)); fi ;;
                q) echo; echo "Stopped; run again to continue."; exit 0 ;;
                -) : >"$dir/$sent.dropped"; echo "  dropped"; break ;;
                enter)
                    from="$(awk -v a="${ss[$i]}" -v p="$CLIP_PAD" 'BEGIN { a -= p; printf "%.2f", a < 0 ? 0 : a }')"
                    to="$(awk -v b="${se[$j]}" -v p="$CLIP_PAD" 'BEGIN { printf "%.2f", b + p }')"
                    ffmpeg -hide_banner -loglevel error -y -ss "$from" -to "$to" -i "$wav" "$dir/.$sent.wav" </dev/null
                    mv "$dir/.$sent.wav" "$dir/$sent.wav"
                    printf '%s' "$said" >"$dir/$sent.heard.txt"
                    echo "${ss[$i]} ${se[$j]}" >"$dir/$sent.seg"
                    confirm_text "$dir" "$sent" "$said"
                    cursor=$((j + 1))
                    break ;;
            esac
        done
    done <<<"$2"
}

review() {
    local list dir
    list="$(sends)"
    for dir in "$OUT"/*/; do
        dir="${dir%/}"
        [[ -s "$dir/session.wav" && -f "$dir/start" ]] || continue
        review_session "$dir" "$list"
    done
    echo "Every send is reviewed."
}

status() {
    local list dir start stop sent opened said all transcribed dropped
    list="$(sends)"
    for dir in "$OUT"/*/; do
        dir="${dir%/}"
        [[ -s "$dir/session.wav" && -f "$dir/start" ]] || continue
        start="$(cat "$dir/start")"
        stop="$(session_stop "$dir")"
        all=0 transcribed=0 dropped=0
        while IFS=$'\t' read -r sent opened said; do
            [[ -n "$sent" ]] || continue
            (( sent >= start && sent <= stop )) || continue
            all=$((all + 1))
            if [[ -f "$dir/$sent.txt" ]]; then transcribed=$((transcribed + 1)); fi
            if [[ -f "$dir/$sent.dropped" ]]; then dropped=$((dropped + 1)); fi
        done <<<"$list"
        printf '%s  %d sends: %d transcribed, %d open, %d dropped\n' \
            "$(basename "$dir")" "$all" "$transcribed" $((all - transcribed - dropped)) "$dropped"
    done
}

mkdir -p "$OUT"
case "${1:-}" in
    record) record ;;
    review) review ;;
    status) status ;;
    devices) ffmpeg -hide_banner -f avfoundation -list_devices true -i "" 2>&1 | sed -n '/audio devices/,$p' | grep '^\[AVF' || true ;;
    *) usage ;;
esac
