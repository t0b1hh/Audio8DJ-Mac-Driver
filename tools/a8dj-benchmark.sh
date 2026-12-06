#!/bin/bash
# a8dj-benchmark — measures the latency settings unattended and recommends one.
#
# Cabling: output B (3/4) -> input D (7/8), as for a8dj-selftest.
# Runs fast, low and mid, intermediate steps when no preset is clean within
# the target, safe when mid is not clean, then confirms the best candidate
# with a longer run. medium and full add a matrix of rates, buffers and
# routes. Saves a Markdown report on the Desktop, copies it to the clipboard
# and restores the previous config file, also on Ctrl-C or SIGTERM.
# Quit audio apps and programs that open USB devices (Chrome, UA Connect).
#
# Usage: a8dj-benchmark [--mode quick|simple|medium|full] [--minutes N]
#                       [--confirm-minutes M] [--target-ms T] [--out 3] [--in 7]
#
# Exit codes: 0 report written, 1 precondition or measurement failed,
# 2 usage error.

# No -e: a failing run is reported, not fatal by accident.
set -u
# Decimal points in printf and awk, whatever the user's locale (de: "6,9").
export LC_ALL=C

BENCHMARK_VERSION=1
CTL=${A8DJ_CTL:-a8dj-ctl}
LOOPBACK=${A8DJ_LOOPBACK:-a8dj-loopback}
EVENT_LOG=${A8DJ_EVENT_LOG:-/tmp/a8dj-events.log}
REPORT_DIR=${A8DJ_REPORT_DIR:-$HOME/Desktop}
DRIVER_INFO=/Library/Audio/Plug-Ins/HAL/hnAudio8DJ.driver/Contents/Info.plist

MODE=simple
MINUTES=
CONFIRM_MINUTES=
TARGET_MS=10
OUT=3
IN=7
RATE=48000
BUFFER=64
CABLE_SECONDS=20
MIN_PEAK_DB=-60

# Candidates from fast to slow; LABELS for people, SETTINGS for a8dj-ctl latency.
LABELS=("fast" "low" "low + in_nbuf=6" "1 ms × 5" "mid" "safe")
SETTINGS=("fast" "low" "low in_nbuf=6" "low nbuf=5" "mid" "safe")
INTERMEDIATES=(2 3)

# Prints the help; $1 is the exit code (help on stdout, usage errors on stderr).
usage() {
    local text
    text=$(cat <<'EOF'
usage: a8dj-benchmark [--mode quick|simple|medium|full] [--minutes N]
                      [--confirm-minutes M] [--target-ms T] [--out 3] [--in 7]

--mode quick       search 1 min, confirm 3 min                  about 6-15 min
--mode simple      search 3 min, confirm 10 min (default)       about 20-50 min
--mode medium      simple + matrix for fast, low and mid        about 3-3.7 h
--mode full        simple + matrix for every candidate measured about 3.5-6.2 h
                   matrix: 44.1/48/96 kHz x buffer 32/64/128 x route 3/4 -> 7/8
                   and 1/2 -> 5/6; the recommendation stays at 48 kHz, buffer 64
--minutes          minutes per candidate in the search and the matrix
--confirm-minutes  minutes for the confirmation run
--target-ms        round trip target at buffer 32 (default 10)
--out, --in        first output and input channel of the cable (default 3 -> 7)
EOF
)
    if [ "$1" = 0 ]; then echo "$text"; else echo "$text" >&2; fi
    exit "$1"
}

number() { [[ ${2:-} =~ ^[0-9]+([.][0-9]+)?$ ]] || { echo "$1 needs a number" >&2; usage 2; }; }

while [ $# -gt 0 ]; do
    case "$1" in
    --minutes) number "$1" "${2:-}"; MINUTES=$2; shift 2 ;;
    --confirm-minutes) number "$1" "${2:-}"; CONFIRM_MINUTES=$2; shift 2 ;;
    --target-ms) number "$1" "${2:-}"; TARGET_MS=$2; shift 2 ;;
    --out) number "$1" "${2:-}"; OUT=$2; shift 2 ;;
    --in) number "$1" "${2:-}"; IN=$2; shift 2 ;;
    --mode)
        case "${2:-}" in quick|simple|medium|full) MODE=$2 ;; *) echo "unknown mode ${2:-}" >&2; usage 2 ;; esac
        shift 2 ;;
    -h|--help) usage 0 ;;
    *) usage 2 ;;
    esac
done

# Durations of the mode, unless given on the command line.
case "$MODE" in
quick) MINUTES=${MINUTES:-1}; CONFIRM_MINUTES=${CONFIRM_MINUTES:-3} ;;
*)     MINUTES=${MINUTES:-3}; CONFIRM_MINUTES=${CONFIRM_MINUTES:-10} ;;
esac

status() { "$CTL" status | awk -v k="$1" '$1 == k { sub(/^[^ ]+ +/, ""); print }'; }
seconds() { awk -v m="$1" 'BEGIN { printf "%g", m * 60 }'; }

# Waits up to 5 s for the audio stream to stop, so the driver reads the config.
wait_idle() {
    for _ in $(seq 50); do
        [ "$(status streaming)" = 0 ] && return
        sleep 0.1
    done
}

# The config file the driver reads, as a8dj-ctl ConfigPath() finds it.
conf_path() {
    if [ -n "${A8DJ_CONF:-}" ]; then
        echo "$A8DJ_CONF"
    elif [ ! -e /Users/Shared/audio8dj.conf ] && [ -e /Library/Preferences/com.sawada.audio8dj.conf ]; then
        echo /Library/Preferences/com.sawada.audio8dj.conf
    else
        echo /Users/Shared/audio8dj.conf
    fi
}

# uframes, nbuf and in_nbuf the driver should run for a setting (usb_engine.c
# ApplyPreset, ApplyKey and the 3 ms minimum queue in LoadConfig).
expected() {
    local u n i=-1 kv
    set -- $1
    case "$1" in
    safe) u=16 n=4 ;;
    mid)  u=16 n=3 ;;
    low)  u=8 n=4 ;;
    fast) u=8 n=3 ;;
    esac
    shift
    for kv in "$@"; do
        case "${kv%%=*}" in
        uframes) u=${kv#*=} ;;
        nbuf)    n=${kv#*=} ;;
        in_nbuf) i=${kv#*=} ;;
        esac
    done
    while [ $((n * u)) -lt 24 ] && [ "$n" -lt 5 ]; do n=$((n + 1)); done
    [ "$i" -lt 0 ] && i=$n
    while [ $((i * u)) -lt 24 ] && [ "$i" -lt 8 ]; do i=$((i + 1)); done
    echo "$u $n $i"
}

LOOP_PID=
CONF=
BACKUP=
HAD_CONF=0

# Puts the config file back as it was: same bytes (cat keeps mode and owner),
# or removed if there was none.
cleanup() {
    [ -n "$LOOP_PID" ] && kill "$LOOP_PID" 2>/dev/null
    [ -n "$BACKUP" ] || return
    if [ "$HAD_CONF" = 1 ]; then cat "$BACKUP" >"$CONF"; else rm -f "$CONF"; fi
    rm -f "$BACKUP"
}

# Runs a8dj-loopback in the background so a signal interrupts the wait.
# $1 out, $2 in, $3 rate, $4 buffer, $5 seconds, $6 output file.
run_loopback() {
    "$LOOPBACK" --out "$1" --in "$2" --rate "$3" --buffer "$4" --seconds "$5" >"$6" 2>&1 &
    LOOP_PID=$!
    wait "$LOOP_PID"
    local rc=$?
    LOOP_PID=
    return $rc
}

# One measurement; sets the M_* results.
# $1 setting, $2 rate, $3 buffer, $4 out, $5 in, $6 seconds.
measure() {
    if ! "$CTL" latency $1 >/dev/null; then
        echo "a8dj-ctl latency $1 failed"
        exit 1
    fi
    wait_idle
    # The driver reads the config on its 250 ms tick and only while no stream
    # runs: wait until it reports the new values, else the run measures the old.
    local want applied
    want=$(expected "$1")
    for _ in $(seq 50); do
        applied=$("$CTL" status | awk '$1 == "uframes" { u = $2 } $1 == "nbuf" { n = $2 } $1 == "inNbuf" { i = $2 } END { print u, n, i }')
        [ "$applied" = "$want" ] && break
        sleep 0.1
    done
    if [ "$applied" != "$want" ]; then
        echo "the driver did not apply $1 within 5 s (reports uframes nbuf in_nbuf = $applied, expected $want)"
        exit 1
    fi
    local log
    log=$(mktemp "${TMPDIR:-/tmp}/a8dj-benchmark.XXXXXX")
    if ! run_loopback "$4" "$5" "$2" "$3" "$6" "$log"; then
        echo "a8dj-loopback failed: $(tail -1 "$log")"
        rm -f "$log"
        exit 1
    fi
    M_PEAK=$(sed -n 's/^input peak \([-0-9.]*\) dBFS.*/\1/p' "$log")
    M_RT=$(sed -n 's/.*round trip as seen by apps ~ .* = \([0-9.]*\) ms.*/\1/p' "$log")
    M_DIST=$(sed -n 's/.*disturbed blocks: \([0-9]*\).*/\1/p' "$log")
    M_MISS=$(sed -n 's/.*missing blocks \([0-9]*\).*/\1/p' "$log")
    M_OVL=$(sed -n 's/.*CoreAudio overloads \([0-9]*\).*/\1/p' "$log")
    rm -f "$log"
    if [ -z "$M_PEAK" ] || [ -z "$M_RT" ] || [ -z "$M_DIST" ]; then
        echo "could not read the a8dj-loopback output"
        exit 1
    fi
    M_MISS=${M_MISS:-0}
    M_OVL=${M_OVL:-0}
    M_RESYNCS=$(( $(status resyncsIn) + $(status resyncsOut) ))   # counters of the session just ended

    # Only the session just ended: from the last start line on.
    local section=""
    [ -f "$EVENT_LOG" ] && section=$(awk '/^=== .* start / { s = "" } { s = s $0 "\n" } END { printf "%s", s }' "$EVENT_LOG")
    M_REQ=$(grep -c 'requeue failed' <<<"$section")
    M_GAP=$(sed -n 's/.* gap \([0-9.]*\) ms.*/\1/p' <<<"$section" | sort -n | tail -1)
    M_EFF=$(sed -n 's/^=== .* start .*uframes=\([0-9]*\) nbuf=\([0-9]*\) in_nbuf=\([0-9]*\).*/\1 \2 \3/p' <<<"$section" | tail -1)

    M_CLEAN=0
    if [ "$M_RESYNCS" = 0 ] && [ "$M_REQ" = 0 ] && [ "$M_DIST" = 0 ] && [ "$M_MISS" = 0 ] && [ "$M_OVL" = 0 ]; then
        M_CLEAN=1
    fi
    M_NOTE=""
    local want
    want=$(expected "$1")
    if [ -n "$M_EFF" ] && [ "$M_EFF" != "$want" ]; then
        set -- $M_EFF
        M_NOTE="driver ran uframes=$1 nbuf=$2 in_nbuf=$3"
        set -- $want
        M_NOTE="$M_NOTE, expected uframes=$1 nbuf=$2 in_nbuf=$3"
    fi
}

gap_text() { if [ -n "$M_GAP" ]; then printf '%.1f ms' "$M_GAP"; else printf '–'; fi; }
rt32() { awk -v rt="$1" -v r="$RATE" 'BEGIN { printf "%.2f", rt - 64 / r * 1000 }'; }
above() { awk -v a="$1" -v b="$2" 'BEGIN { exit !(a > b) }'; }

ROWS=""
NOTES=""
FULL_ROWS=""
STEP=0

# Measures candidate $1 at 48 kHz / buffer 64 for $2 minutes, adds a report row.
# Sets R_CLEAN[$1] and R_RT32[$1] in the search (when $3 is "search").
run_candidate() {
    local i=$1 minutes=$2
    STEP=$((STEP + 1))
    printf '[%d] %s: %s min … ' "$STEP" "${LABELS[$i]}" "$minutes"
    measure "${SETTINGS[$i]}" "$RATE" "$BUFFER" "$OUT" "$IN" "$(seconds "$minutes")"
    local r32
    r32=$(rt32 "$M_RT")
    if [ "$M_CLEAN" = 1 ]; then echo "done, clean, ${M_RT} ms"; else echo "done, ${M_RESYNCS} resyncs, ${M_DIST} disturbed"; fi
    ROWS+="| ${LABELS[$i]} | $minutes min | ${M_RT} ms | $(printf '%.1f' "$r32") ms | $M_RESYNCS | $M_REQ | $(gap_text) | $M_DIST | $M_MISS |"$'\n'
    [ -n "$M_NOTE" ] && NOTES+="- ${LABELS[$i]}, $minutes min: $M_NOTE"$'\n'
    if [ "${3:-}" = search ]; then
        R_CLEAN[$i]=$M_CLEAN
        R_RT32[$i]=$r32
        MEASURED+=("$i")
    fi
    LAST_CLEAN=$M_CLEAN
}

# Preconditions.
if [ "$(status connected)" != 1 ]; then
    echo "hn Audio 8 DJ not connected"
    exit 1
fi

foreign=$(status foreignClients)
if [ -n "$foreign" ]; then
    echo "$foreign holds the device: its USB requests cause dropouts. Quit it and run again."
    exit 1
fi

if [ "$(status streaming)" != 0 ]; then
    echo "waiting for the audio stream to stop..."
    wait_idle
    if [ "$(status streaming)" != 0 ]; then
        echo "the device is in use: quit audio apps and run again"
        exit 1
    fi
fi

# Back up the config; the trap puts it back however the script ends.
CONF=$(conf_path)
BACKUP=$(mktemp "${TMPDIR:-/tmp}/a8dj-benchmark-conf.XXXXXX")
if [ -f "$CONF" ]; then
    cat "$CONF" >"$BACKUP"
    HAD_CONF=1
fi
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

echo "cable check: ${CABLE_SECONDS} s with low, out $OUT/$((OUT + 1)) -> in $IN/$((IN + 1))"
measure low "$RATE" "$BUFFER" "$OUT" "$IN" "$CABLE_SECONDS"
if above "$MIN_PEAK_DB" "$M_PEAK"; then
    echo "no signal (input peak ${M_PEAK} dBFS): cable from output $OUT/$((OUT + 1)) to input $IN/$((IN + 1))?"
    exit 1
fi

# Search: fast, low and mid always.
declare -a R_CLEAN R_RT32 MEASURED
for i in 0 1 4; do run_candidate "$i" "$MINUTES" search; done

# Intermediate steps only when no preset is clean within the target; stop at the first clean one.
best=""
for i in 0 1 4; do
    if [ "${R_CLEAN[$i]}" = 1 ]; then best=$i; break; fi
done
if [ -z "$best" ] || above "${R_RT32[$best]}" "$TARGET_MS"; then
    for i in "${INTERMEDIATES[@]}"; do
        run_candidate "$i" "$MINUTES" search
        [ "$LAST_CLEAN" = 1 ] && break
    done
fi

[ "${R_CLEAN[4]}" = 1 ] || run_candidate 5 "$MINUTES" search

# The next candidate after $1 failed its confirmation, in NEXT ("" if none):
# the next slower step that is clean, searched now if not measured yet, so a
# clean one is not skipped (a short run can be clean by luck when a setting
# drops out every few minutes) and safe is tried when mid fails.
next_candidate() {
    local i
    NEXT=""
    for i in 0 1 2 3 4 5; do
        [ "$i" -gt "$1" ] || continue
        [ -n "${R_CLEAN[$i]:-}" ] || run_candidate "$i" "$MINUTES" search
        if [ "${R_CLEAN[$i]}" = 1 ]; then NEXT=$i; return; fi
    done
}

# Confirmation: the fastest clean one within the target, else the fastest
# clean one; on failure the next candidate; at most three runs.
candidate=""
for i in 0 1 2 3 4 5; do
    [ "${R_CLEAN[$i]:-0}" = 1 ] || continue
    [ -z "$candidate" ] && candidate=$i
    if ! above "${R_RT32[$i]}" "$TARGET_MS"; then candidate=$i; break; fi
done
RECOMMEND=""
FAILED=()   # labels of the candidates that dropped out in their confirmation
runs=0
while [ -n "$candidate" ] && [ "$runs" -lt 3 ]; do
    run_candidate "$candidate" "$CONFIRM_MINUTES"
    runs=$((runs + 1))
    if [ "$LAST_CLEAN" = 1 ]; then RECOMMEND=$candidate; break; fi
    FAILED+=("${LABELS[$candidate]}")
    [ "$runs" -lt 3 ] || break   # no search for a candidate that would not run
    next_candidate "$candidate"
    candidate=$NEXT
done

# medium and full: the other rates, buffers and the second route; medium for
# fast, low and mid (the same on every Mac), full for every candidate measured.
MATRIX=()
case "$MODE" in
medium) MATRIX=(0 1 4) ;;
full)   MATRIX=("${MEASURED[@]}") ;;
esac
if [ "${#MATRIX[@]}" -gt 0 ]; then
    for i in "${MATRIX[@]}"; do
        for route in "$OUT $IN" "1 5"; do
            set -- $route
            for rate in 44100 48000 96000; do
                for buffer in 32 64 128; do
                    [ "$1 $2 $rate $buffer" = "$OUT $IN $RATE $BUFFER" ] && continue
                    STEP=$((STEP + 1))
                    printf '[%d] %s: %s Hz, buffer %s, out %s -> in %s, %s min … ' \
                        "$STEP" "${LABELS[$i]}" "$rate" "$buffer" "$1" "$2" "$MINUTES"
                    measure "${SETTINGS[$i]}" "$rate" "$buffer" "$1" "$2" "$(seconds "$MINUTES")"
                    echo "done, ${M_RESYNCS} resyncs"
                    FULL_ROWS+="| ${LABELS[$i]} | $rate | $buffer | $1/$(($1 + 1)) -> $2/$(($2 + 1)) | ${M_RT} ms | $M_RESYNCS | $M_REQ | $(gap_text) | $M_DIST | $M_MISS |"$'\n'
                done
            done
        done
    done
fi

# Recommendation.
if [ -n "$RECOMMEND" ]; then
    setting=${SETTINGS[$RECOMMEND]}
    ms=$(printf '%.1f' "${R_RT32[$RECOMMEND]}")
    if [ "$setting" = "${setting%% *}" ]; then
        RECOMMENDATION="Recommended: $setting ($ms ms at buffer 32)"$'\n'"    a8dj-ctl latency $setting"
    else
        set -- $setting
        lines="    preset=$1"
        shift
        for kv in "$@"; do lines+=$'\n'"    $kv"; done
        RECOMMENDATION="Recommended: custom, ${LABELS[$RECOMMEND]} ($ms ms at buffer 32)"$'\n'"    a8dj-ctl latency $setting"$'\n'"Config lines:"$'\n'"$lines"
    fi
    if above "${R_RT32[$RECOMMEND]}" "$TARGET_MS"; then
        RECOMMENDATION+=$'\n'"Note: above the ${TARGET_MS} ms target: scratching may feel less direct, beatmatching is less critical."
    fi
    if [ "$MODE" = quick ]; then
        RECOMMENDATION+=$'\n'"quick: short runs may miss dropouts that come every few minutes; confirm with simple."
    fi
else
    if [ "${#FAILED[@]}" = 0 ]; then
        RECOMMENDATION="Recommended: none confirmed: no setting ran without dropouts in the $MINUTES min search."
    else
        # "a", "a and b", "a, b and c"
        failed=${FAILED[0]}
        for ((i = 1; i < ${#FAILED[@]}; i++)); do
            if [ "$i" = $((${#FAILED[@]} - 1)) ]; then failed+=" and ${FAILED[$i]}"; else failed+=", ${FAILED[$i]}"; fi
        done
        RECOMMENDATION="Recommended: none confirmed: $failed were clean in the $MINUTES min search but dropped out in the $CONFIRM_MINUTES min confirmation."
    fi
    RECOMMENDATION+=$'\n'"Quit other audio and USB programs (Chrome, UA Connect, browser tabs playing video), try another USB port or restart the Mac, then run again; see docs/troubleshooting.md."
fi

# Mac data: no serial number, computer or user name.
model=$(sysctl -n hw.model 2>/dev/null)
cpu=$(sysctl -n machdep.cpu.brand_string 2>/dev/null)
threads=$(sysctl -n hw.ncpu 2>/dev/null)
memory=$(( $(sysctl -n hw.memsize 2>/dev/null || echo 0) / 1073741824 ))
arch=$(uname -m)
[ "$(sysctl -n sysctl.proc_translated 2>/dev/null)" = 1 ] && arch+=", Rosetta"
driver="not installed"
if [ -f "$DRIVER_INFO" ]; then
    driver="$(plutil -extract CFBundleShortVersionString raw "$DRIVER_INFO") ($(plutil -extract CFBundleVersion raw "$DRIVER_INFO"))"
fi
case "$("$CTL" get | awk '$1 == "mode" { print $2 }')" in
0) mode=tc-vinyl ;;
1) mode=tc-cd ;;
2) mode=phono ;;
*) mode=unknown ;;
esac

REPORT="## hn Audio 8 DJ benchmark

| | |
|---|---|
| Mac | $model, $cpu, $threads threads, $memory GB |
| macOS | $(sw_vers -productVersion) ($(sw_vers -buildVersion)), $arch |
| Driver | $driver |
| Benchmark | a8dj-benchmark $BENCHMARK_VERSION |
| Setup | mode $MODE, $RATE Hz, measured at buffer $BUFFER, out $OUT/$((OUT + 1)) -> in $IN/$((IN + 1)), input mode $mode, search $MINUTES min, confirm $CONFIRM_MINUTES min, target $TARGET_MS ms at buffer 32 |
| Date | $(date +%Y-%m-%d) |

| Setting | Run | Round trip (64) | Round trip (32) | Resyncs | Requeue failures | Largest gap | Disturbed | Missing |
|---|---|---|---|---|---|---|---|---|
${ROWS}"
[ -n "$NOTES" ] && REPORT+=$'\n'"Effective values differ:"$'\n'"$NOTES"
if [ -n "$FULL_ROWS" ]; then
    REPORT+=$'\n'"| Setting | Rate | Buffer | Route | Round trip | Resyncs | Requeue failures | Largest gap | Disturbed | Missing |"$'\n'
    REPORT+="|---|---|---|---|---|---|---|---|---|---|"$'\n'"$FULL_ROWS"
fi
REPORT+=$'\n'"$RECOMMENDATION"$'\n'

[ -d "$REPORT_DIR" ] || REPORT_DIR=$PWD
path="$REPORT_DIR/a8dj-benchmark-${model:-mac}-$(date +%Y-%m-%d-%H%M).md"
printf '%s' "$REPORT" >"$path"

echo
printf '%s' "$REPORT"
echo
if pbcopy <"$path" 2>/dev/null; then echo "Report copied to the clipboard"; else echo "could not copy the report to the clipboard"; fi
[ -n "$RECOMMEND" ] && echo "recommend: ${SETTINGS[$RECOMMEND]}"
echo "report: $path"
exit 0
