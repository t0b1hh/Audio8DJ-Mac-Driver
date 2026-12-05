#!/bin/bash
# selftest_test: a8dj-selftest.sh reads real a8dj-ctl / a8dj-loopback output
# correctly. Runs against fakes that print those formats; no hardware.

set -euo pipefail
cd "$(dirname "$0")/.."

dir=$(mktemp -d "${TMPDIR:-/tmp}/a8dj-selftest.XXXXXX")
trap 'rm -rf "$dir"' EXIT

# Fake a8dj-ctl: streaming follows the fake loopback's marker file.
cat >"$dir/ctl" <<EOF
#!/bin/bash
case "\$1" in
status) s=0; [ -f "$dir/streaming" ] && s=1
        printf 'connected       1\nforeignClients  %s\nmidiLost        0\nresyncsIn       %s\nresyncsOut      0\nstreaming       %s\n' "\${FOREIGN:-}" "\${RESYNCS:-0}" "\$s" ;;
midiloop) echo "midiloop: \${MIDI_BACK:-10}/10 notes came back" ;;
midiburst) if [ -n "\${BURST_FAIL:-}" ]; then
               printf 'midiburst: 2062/2112 messages, 3.6 s\nfirst mismatch at message 503: expected 83 6B 00, got 83 16 00\n'; exit 1
           fi
           echo "midiburst: 2112/2112 messages, 3.6 s" ;;
esac
EOF

# Fake a8dj-loopback: peak, disturbed blocks and line check routes come from the environment.
cat >"$dir/loopback" <<EOF
#!/bin/bash
if [ "\$1" = --check ]; then
    printf 'check out 1-2 -> %s  -14.0 dBFS\\ncheck out 3-4 -> %s  -14.1 dBFS\\n' "\${CHECK_A:-in 5-6}" "\${CHECK_B:-in 7-8}"
    exit
fi
touch "$dir/streaming"; sleep 0.3
cat <<OUT
input peak \${PEAK:--14.2} dBFS

latency:
  hardware path (output sample time -> input sample time): 207 frames = 4.312 ms (correlation 0.97)
  round trip as seen by apps ~ 335 frames = 6.98 ms
IO cycles 900  time jumps 0  CoreAudio overloads 0

dropout check (997 Hz sine, 5.7 s, 1 ms blocks):
  disturbed blocks: \${DISTURBED:-0}  max level change +0.0 dB  max phase change +0 deg  missing blocks 0
OUT
rm -f "$dir/streaming"
EOF

chmod +x "$dir/ctl" "$dir/loopback"
run() { A8DJ_CTL="$dir/ctl" A8DJ_LOOPBACK="$dir/loopback" bash tools/a8dj-selftest.sh 1; }

out=$(run)
grep -q 'PASS  line check: MIDI OUT -> IN, A 1/2 -> C 5/6, B 3/4 -> D 7/8' <<<"$out"
grep -q 'PASS  MIDI without audio: 10/10' <<<"$out"
grep -q 'PASS  MIDI during A 1/2 -> C 5/6: 10/10' <<<"$out"
grep -q 'PASS  MIDI burst: 2112/2112 messages, 3.6 s' <<<"$out"
grep -q 'PASS  B 3/4 -> D 7/8: signal -14.2 dBFS, round trip 6.98 ms' <<<"$out"
grep -q 'all checks passed' <<<"$out"

out=$(PEAK=-80.0 DISTURBED=3 run) && exit 1
grep -q 'FAIL  A 1/2 -> C 5/6: no signal (peak -80.0 dBFS): check the cable' <<<"$out"
grep -q 'FAIL  A 1/2 -> C 5/6: dropouts (disturbed 3, missing 0, overloads 0, resyncs 0)' <<<"$out"
grep -q '4 check(s) failed' <<<"$out"

out=$(BURST_FAIL=1 run) && exit 1
grep -q 'FAIL  MIDI burst: 2062/2112 messages, 3.6 s first mismatch at message 503: expected 83 6B 00, got 83 16 00 (lower the rate: a8dj-ctl midirate)' <<<"$out"
grep -q '1 check(s) failed' <<<"$out"

# Line check: one hint per wrong cable, then stop before the long checks.
out=$(MIDI_BACK=0 CHECK_A="in 7-8" CHECK_B=none run) && exit 1
grep -q 'FAIL  line check: MIDI: connect MIDI OUT to MIDI IN' <<<"$out"
grep -q 'FAIL  line check: output A 1/2 arrives on input 7/8, connect it to input C 5/6 instead' <<<"$out"
grep -q 'FAIL  line check: output B 3/4: no signal on any input, connect it to input D 7/8' <<<"$out"
grep -q 'fix the cabling and run again' <<<"$out"
! grep -q 'MIDI without audio' <<<"$out"

# Driver resyncs alone are dropouts, even when the sine check missed them.
out=$(RESYNCS=5 run) && exit 1
grep -q 'FAIL  A 1/2 -> C 5/6: dropouts (disturbed 0, missing 0, overloads 0, resyncs 5)' <<<"$out"

# Another program holding the device makes every result meaningless: stop first.
out=$(FOREIGN="Google Chrome" run) && exit 1
grep -q 'Google Chrome holds the device' <<<"$out"
! grep -q 'MIDI without audio' <<<"$out"

echo "PASS: selftest parses loopback/MIDI/burst results, pass and fail paths, line check hints"
