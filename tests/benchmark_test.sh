#!/bin/bash
# benchmark_test: a8dj-benchmark.sh searches, confirms, recommends and always
# restores the config file. Runs against fakes of a8dj-ctl, a8dj-loopback,
# pbcopy and the event log; no hardware.

set -euo pipefail
cd "$(dirname "$0")/.."

dir=$(mktemp -d "${TMPDIR:-/tmp}/a8dj-benchmark.XXXXXX")
trap 'rm -rf "$dir"' EXIT
mkdir "$dir/bin" "$dir/reports"

# Fake a8dj-ctl: "latency" writes the config and remembers the setting.
cat >"$dir/bin/ctl" <<EOF
#!/bin/bash
case "\$1" in
status) printf 'connected       1\nforeignClients  %s\nresyncsIn       0\nresyncsOut      0\nstreaming       0\n' "\${FOREIGN:-}" ;;
get) printf 'lock            0\nmode            0\n' ;;
latency) shift; echo "latency \$*" >"\$A8DJ_CONF"; echo "\$*" >"$dir/setting" ;;
esac
EOF

# Fake a8dj-loopback: round trip per setting; settings listed in DIRTY (search)
# or CONFIRM_DIRTY (runs of 1 s or more) get disturbed blocks and a requeue failure.
cat >"$dir/bin/loopback" <<EOF
#!/bin/bash
setting=\$(cat "$dir/setting")
echo "\$setting|\$*" >>"$dir/calls"
while [ \$# -gt 0 ]; do [ "\$1" = --seconds ] && seconds=\$2; shift 2; done
case "\$setting" in
fast) rt=8.20 ;; low|"low in_nbuf=6") rt=9.65 ;; "low nbuf=5") rt=10.65 ;; mid) rt=13.65 ;; *) rt=17.00 ;;
esac
list=\${DIRTY:-}
awk -v s="\$seconds" 'BEGIN { exit !(s >= 1) }' && list=\${CONFIRM_DIRTY:-}
disturbed=0
echo "=== 2026-12-03 10:00:00 start 48000 Hz  uframes=8 nbuf=4 in_nbuf=4  lead=96 frames  safety in=8 out=8 ===" >>"\$A8DJ_EVENT_LOG"
if [[ "\$list" == *"|\$setting|"* ]]; then
    disturbed=3
    echo "[10:00:01 t=1.000s] resync IN: 2 ms past the planned frame  gap 1.250 ms  (IOReturn 0x0)" >>"\$A8DJ_EVENT_LOG"
    echo "[10:00:01 t=1.000s] requeue failed OUT: no bus frame  (IOReturn 0x0)" >>"\$A8DJ_EVENT_LOG"
fi
[ -n "\${SLOW:-}" ] && sleep 5
cat <<OUT
input peak \${PEAK:--14.2} dBFS
latency:
  round trip as seen by apps ~ 463 frames = \$rt ms
IO cycles 900  time jumps 0  CoreAudio overloads 0
dropout check (997 Hz sine, 5.7 s, 1 ms blocks):
  disturbed blocks: \$disturbed  max level change +0.0 dB  max phase change +0 deg  missing blocks 0
OUT
EOF

printf '#!/bin/bash\ncat >"%s/clipboard"\n' "$dir" >"$dir/bin/pbcopy"
chmod +x "$dir/bin/"*

export A8DJ_CTL="$dir/bin/ctl" A8DJ_LOOPBACK="$dir/bin/loopback" A8DJ_CONF="$dir/audio8dj.conf"
export A8DJ_EVENT_LOG="$dir/events.log" A8DJ_REPORT_DIR="$dir/reports" PATH="$dir/bin:$PATH"
run() { bash tools/a8dj-benchmark.sh --minutes 0.01 --confirm-minutes 0.02 "$@"; }
steps() { grep -o '^\[[0-9]*\] [^:]*: [0-9.]* min' <<<"$1" | sed 's/^\[[0-9]*\] //'; }

printf 'name=Live\npreset=mid\nin_nbuf=6\n' >"$A8DJ_CONF"
chmod 640 "$A8DJ_CONF"
cp "$A8DJ_CONF" "$dir/before"

# All clean: fast is within the target, no intermediate steps, no safe.
out=$(run)
[ "$(steps "$out")" = $'fast: 0.01 min\nlow: 0.01 min\nmid: 0.01 min\nfast: 0.02 min' ]
grep -qx 'Recommended: fast (6.9 ms at buffer 32)' <<<"$out"
grep -qx '    a8dj-ctl latency fast' <<<"$out"
grep -qx 'recommend: fast' <<<"$out"
grep -q '^| low | 0.01 min | 9.65 ms | 8.3 ms | 0 | 0 | – | 0 | 0 |$' <<<"$out"
grep -qx -- '- mid, 0.01 min: driver ran uframes=8 nbuf=4 in_nbuf=4, expected uframes=16 nbuf=3 in_nbuf=3' <<<"$out"
report=$(sed -n 's/^report: //p' <<<"$out")
[ -f "$report" ] && cmp -s "$report" "$dir/clipboard"
grep -q 'Report copied to the clipboard' <<<"$out"
grep -qx '| Benchmark | a8dj-benchmark 1 |' "$report"
grep -q '| Setup | mode simple, 48000 Hz, measured at buffer 64, out 3/4 -> in 7/8, input mode tc-vinyl' "$report"
! grep -qiF "$(hostname -s)" "$report"
! grep -qF "$(whoami)" "$report"
cmp -s "$A8DJ_CONF" "$dir/before" && [ "$(stat -f %Lp "$A8DJ_CONF")" = 640 ]

# fast and low drop out, mid is above the target: intermediate steps until the first clean one.
out=$(DIRTY='|fast|low|' run)
[ "$(steps "$out")" = $'fast: 0.01 min\nlow: 0.01 min\nmid: 0.01 min\nlow + in_nbuf=6: 0.01 min\nlow + in_nbuf=6: 0.02 min' ]
grep -q '^| fast | 0.01 min | 8.20 ms | 6.9 ms | 0 | 1 | 1.2 ms | 3 | 0 |$' <<<"$out"
grep -qx 'Recommended: custom, low + in_nbuf=6 (8.3 ms at buffer 32)' <<<"$out"
grep -qx '    a8dj-ctl latency low in_nbuf=6' <<<"$out"
grep -qx '    in_nbuf=6' <<<"$out"
grep -qx 'recommend: low in_nbuf=6' <<<"$out"

# mid not clean: safe runs. The confirmation falls back to the next slower clean candidate.
out=$(DIRTY='|fast|low|low in_nbuf=6|mid|' CONFIRM_DIRTY='|low nbuf=5|' run)
[ "$(steps "$out")" = $'fast: 0.01 min\nlow: 0.01 min\nmid: 0.01 min\nlow + in_nbuf=6: 0.01 min\n1 ms × 5: 0.01 min\nsafe: 0.01 min\n1 ms × 5: 0.02 min\nsafe: 0.02 min' ]
grep -qx 'Recommended: safe (15.7 ms at buffer 32)' <<<"$out"
grep -q '^Note: above the 10 ms target' <<<"$out"

# At most two confirmation runs.
out=$(DIRTY='|fast|' CONFIRM_DIRTY='|low|low in_nbuf=6|mid|' run)
[ "$(steps "$out" | grep -c '0.02 min')" = 2 ]
grep -qx 'Recommended: none confirmed, see troubleshooting' <<<"$out"
! grep -q '^recommend:' <<<"$out"
cmp -s "$A8DJ_CONF" "$dir/before"

# low looked clean in the search but fails its confirmation: the intermediate steps come before mid.
out=$(DIRTY='|fast|' CONFIRM_DIRTY='|low|' run)
[ "$(steps "$out")" = $'fast: 0.01 min\nlow: 0.01 min\nmid: 0.01 min\nlow: 0.02 min\nlow + in_nbuf=6: 0.01 min\nlow + in_nbuf=6: 0.02 min' ]
grep -qx 'recommend: low in_nbuf=6' <<<"$out"

# An intermediate step fails its confirmation: the slower one is searched and confirmed before mid.
out=$(DIRTY='|fast|low|' CONFIRM_DIRTY='|low in_nbuf=6|' run)
[ "$(steps "$out")" = $'fast: 0.01 min\nlow: 0.01 min\nmid: 0.01 min\nlow + in_nbuf=6: 0.01 min\nlow + in_nbuf=6: 0.02 min\n1 ms × 5: 0.01 min\n1 ms × 5: 0.02 min' ]
grep -qx 'recommend: low nbuf=5' <<<"$out"

# Modes: simple has no matrix; quick runs 1 and 3 min and says so; medium adds the
# matrix for fast, low and mid, full for every candidate measured.
matrix() { grep -E '^\| [^|]+ \| (44100|48000|96000) \| ' <<<"$1"; }
[ -z "$(matrix "$(run)")" ]
rm -f "$dir/calls"
out=$(bash tools/a8dj-benchmark.sh --mode quick)
[ "$(grep -c -- '--seconds 60$' "$dir/calls")" = 3 ] && [ "$(grep -c -- '--seconds 180$' "$dir/calls")" = 1 ]
grep -qx 'quick: short runs may miss dropouts that come every few minutes; confirm with simple.' <<<"$out"
grep -q '| Setup | mode quick, ' <<<"$out"
[ -z "$(matrix "$out")" ]
out=$(run --mode medium)
[ "$(matrix "$out" | wc -l | tr -d ' ')" = 51 ]
[ "$(matrix "$out" | cut -d'|' -f2 | sort -u | tr -d ' ' | tr '\n' ,)" = 'fast,low,mid,' ]
! grep -q '^quick:' <<<"$out"
out=$(DIRTY='|fast|low|' run --mode full)
[ "$(matrix "$out" | wc -l | tr -d ' ')" = 68 ]
matrix "$out" | grep -q '^| low + in_nbuf=6 | 96000 | 128 | 1/2 -> 5/6 | '
help=$(bash tools/a8dj-benchmark.sh --help)
grep -q 'about 6-12 min' <<<"$help" && grep -q 'about 3.5-6 h' <<<"$help"
status=0; run --mode slow >/dev/null 2>&1 || status=$?
[ "$status" = 2 ]
cmp -s "$A8DJ_CONF" "$dir/before"

# Preconditions stop before anything is changed.
status=0; out=$(FOREIGN="Google Chrome" run) || status=$?
[ "$status" = 1 ] && grep -q 'Google Chrome holds the device' <<<"$out"
status=0; out=$(PEAK=-80.0 run) || status=$?
[ "$status" = 1 ] && grep -q 'no signal (input peak -80.0 dBFS)' <<<"$out"
cmp -s "$A8DJ_CONF" "$dir/before"
status=0; run --minutes x >/dev/null 2>&1 || status=$?
[ "$status" = 2 ]

# SIGTERM (Stop in the app) mid-run restores the config, also when there was none.
SLOW=1 bash tools/a8dj-benchmark.sh --minutes 0.01 >/dev/null 2>&1 &   # not run(): $! must be the script
sleep 1; kill -TERM $!; wait $! || true
cmp -s "$A8DJ_CONF" "$dir/before"
rm "$A8DJ_CONF"
SLOW=1 bash tools/a8dj-benchmark.sh --minutes 0.01 >/dev/null 2>&1 &
sleep 1; kill -TERM $!; wait $! || true
[ ! -e "$A8DJ_CONF" ]
run >/dev/null
[ ! -e "$A8DJ_CONF" ]

echo "PASS: benchmark search, intermediate steps, safe, confirmation fallback and limit, modes and matrix, recommendation, report, config restored (also on SIGTERM)"
