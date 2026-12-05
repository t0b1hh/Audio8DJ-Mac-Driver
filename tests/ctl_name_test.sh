#!/bin/bash
# ctl_name_test: "a8dj-ctl name --default", "latency", "midi" and "midirate"
# rewrite their lines of a config file and keep everything else, including the
# file mode; invalid arguments leave the file unchanged. Uses A8DJ_CONF, so the
# real /Users/Shared/audio8dj.conf is never touched, and A8DJ_MIDID_LABEL, so
# "panic" never reaches a running MIDI agent; no device needed.

set -euo pipefail
cd "$(dirname "$0")/.."

dir=$(mktemp -d "${TMPDIR:-/tmp}/a8dj-ctl-name.XXXXXX")
trap 'rm -rf "$dir"' EXIT

clang -O1 -Wall -Wextra -Werror -Wno-deprecated-declarations -Iplugin -o "$dir/a8dj-ctl" tools/a8dj-ctl.c \
    -framework CoreAudio -framework CoreMIDI -framework CoreFoundation -framework IOKit

export A8DJ_CONF="$dir/audio8dj.conf"
ctl() { "$dir/a8dj-ctl" "$@"; }

printf 'preset=low\n# comment\n' >"$A8DJ_CONF"
chmod 666 "$A8DJ_CONF"
ctl name --default "Studio" >/dev/null
[ "$(cat "$A8DJ_CONF")" = $'preset=low\n# comment\nname=Studio' ]
[ "$(stat -f %Lp "$A8DJ_CONF")" = 666 ]

ctl name --default "A8 Live" >/dev/null
[ "$(grep -c '^name=' "$A8DJ_CONF")" = 1 ] && grep -qx 'name=A8 Live' "$A8DJ_CONF"

ctl name --default "" >/dev/null
[ "$(cat "$A8DJ_CONF")" = $'preset=low\n# comment' ]

rm "$A8DJ_CONF"
ctl name --default "Studio" >/dev/null                 # no file yet: created
[ "$(cat "$A8DJ_CONF")" = 'name=Studio' ]

status=0; ctl name --default >/dev/null 2>&1 || status=$?
[ "$status" = 2 ]

printf 'name=Live\npreset=mid\nin_nbuf=5\nhw_latency_in_us=900\n' >"$A8DJ_CONF"
chmod 666 "$A8DJ_CONF"
ctl latency low in_nbuf=6 >/dev/null
[ "$(cat "$A8DJ_CONF")" = $'name=Live\nhw_latency_in_us=900\n# profile: low in_nbuf=6\npreset=low\nin_nbuf=6' ]
[ "$(stat -f %Lp "$A8DJ_CONF")" = 666 ]
[ "$(ctl latency | head -1)" = 'setting        custom: preset=low in_nbuf=6' ]

ctl latency fast >/dev/null
[ "$(ctl latency | head -1)" = 'setting        fast' ]
[ "$(grep -c '' "$A8DJ_CONF")" = 6 ] && grep -qx 'in_margin_us=500' "$A8DJ_CONF"

cp "$A8DJ_CONF" "$dir/before"
for args in "slow" "low in_nbuf=9" "low name=x" "low preset=mid"; do
    status=0; ctl latency $args >/dev/null 2>&1 || status=$?
    [ "$status" = 2 ] && cmp -s "$A8DJ_CONF" "$dir/before"
done

printf 'name=Live\n# comment\n' >"$A8DJ_CONF"
chmod 666 "$A8DJ_CONF"
[ "$(ctl midi)" = $'in      on\nout     on\nrate    1200 (default)' ]
ctl midi out off >/dev/null
ctl midi in off >/dev/null
ctl midi in off >/dev/null                             # twice: still one line
[ "$(cat "$A8DJ_CONF")" = $'name=Live\n# comment\nmidi_out=0\nmidi_in=0' ]
[ "$(stat -f %Lp "$A8DJ_CONF")" = 666 ]
[ "$(ctl midi | head -2)" = $'in      off\nout     off' ]
ctl midi out on >/dev/null
[ "$(cat "$A8DJ_CONF")" = $'name=Live\n# comment\nmidi_in=0' ]

ctl midirate 900 >/dev/null
grep -qx 'midi_out_rate=900' "$A8DJ_CONF" && [ "$(ctl midirate)" = 900 ]
ctl midirate 0 >/dev/null
[ "$(ctl midirate)" = '0 (brake off)' ]
ctl midirate default >/dev/null
! grep -q midi_out_rate "$A8DJ_CONF"
[ "$(ctl midirate)" = '1200 (default)' ]
echo 'midi_out_rate=12' >>"$A8DJ_CONF"
[ "$(ctl midirate)" = '1200 (midi_out_rate=12 is invalid)' ]

cp "$A8DJ_CONF" "$dir/before"
for args in "midirate 12" "midirate 599" "midirate 3001" "midirate fast" "midi in" "midi up on" "midi in maybe"; do
    status=0; ctl $args >/dev/null 2>&1 || status=$?
    [ "$status" = 2 ] && cmp -s "$A8DJ_CONF" "$dir/before"
done

status=0; A8DJ_MIDID_LABEL=de.hn-worx.a8dj.no-such-agent ctl panic >/dev/null 2>&1 || status=$?
[ "$status" = 1 ]

echo "PASS: a8dj-ctl name --default, latency, midi and midirate write, replace and remove their lines, keep other lines and the mode; panic without agent fails"
