# Command line

The installer puts `a8dj-ctl`, `a8dj-loopback` and `a8dj-benchmark` into `/usr/local/bin`. `a8dj-ctl` and `a8dj-loopback` talk to the installed driver through CoreAudio; the driver owns the USB interface, so they work while a DAW is running. The release ZIP also contains `set-latency.command` and `watch-status.command` (`scripts/set-latency.sh` and `tools/a8dj-watch.sh` in the source).

Exit codes of `a8dj-ctl`: 0 success, 1 device, property or file error, 2 usage error.

## a8dj-ctl

| Command | What it does |
|---|---|
| `a8dj-ctl status` | Driver status: connection, streaming, MIDI, firmware, latency settings, counters (resyncs, dropouts, MIDI errors), `serial`, `name`, `foreignClients` (other programs holding the device) |
| `a8dj-ctl get` | Input controls: `known`, `mode` (0 TC vinyl, 1 TC CD/line, 2 phono), ground lifts, `lock` |
| `a8dj-ctl raw` | The six raw control bytes |
| `a8dj-ctl set KEY=VALUE …` | Change controls: `mode=tc-vinyl\|tc-cd\|phono`, `liftVinyl=0\|1`, `liftCdLine=0\|1`, `liftPhono=0\|1`, `lock=0\|1`. `mode` alone also applies the ground lift preset of that mode |
| `a8dj-ctl watch` | Prints the controls whenever they change (front-panel switch, app), until Ctrl-C |
| `a8dj-ctl midiloop` | MIDI loopback test: cable MIDI OUT to MIDI IN; sends ten notes and counts how many come back. Needs no audio app |
| `a8dj-ctl midiburst [N]` | MIDI burst test, same cable: sends the MIDI panic message (4.3 KB) N times (1–10) at once and checks that every message comes back in order. The output brake (`midirate`) paces it. Exit code 1 on loss |
| `a8dj-ctl midi` | Shows MIDI In, MIDI Out and the output brake |
| `a8dj-ctl midi in\|out on\|off` | Stops or resumes one direction (`midi_in=0` / `midi_out=0` in the config). The ports stay visible in apps, so mappings and routing are kept. Switching off ends notes still held; applies within 2 s |
| `a8dj-ctl midirate [N\|default]` | Shows or sets the MIDI output brake in bytes/s (`midi_out_rate`): `0` = off, otherwise 600–3000, default 1200. The device plays MIDI out at about 1.3 KB/s and loses bytes in longer bursts it gets faster; single messages are never delayed |
| `a8dj-ctl panic` | MIDI panic: all notes off, sustain off, all sound off and reset controllers on all 16 channels of the device at MIDI OUT, also while MIDI Out is off. Exit code 1 if the MIDI agent is not running |
| `a8dj-ctl usb` | USB interfaces and endpoints per alt setting; read-only, does not open the device |
| `a8dj-ctl name` | Shows the device name and serial number |
| `a8dj-ctl name "A8 Live"` | Names the connected device (by serial number); `""` removes its own name |
| `a8dj-ctl name --default "Studio"` | Name for every device without its own name |
| `a8dj-ctl latency` | The latency setting in the config (`low (default)`, a preset, or `custom: preset=low in_nbuf=6`) and the values the driver runs |
| `a8dj-ctl latency safe\|mid\|low\|fast [KEY=VALUE …]` | Sets a preset, optionally with overrides: `uframes=8\|16\|24\|32`, `nbuf=2..5`, `in_nbuf=2..8`, `in_margin_us`, `out_margin_us` (0–100000). Replaces all latency lines, so keys not given go back to the default. Applies once no app uses the device |

### Examples

```sh
# Is the device there, and is anything disturbing it?
a8dj-ctl status

# Switch deck inputs to phono, lock the front-panel switch
a8dj-ctl set mode=phono
a8dj-ctl set lock=1

# Phono without ground lift
a8dj-ctl set mode=phono liftPhono=0

# Follow the front-panel switch live
a8dj-ctl watch

# Name this device for the live setup
a8dj-ctl name "A8 Live"
```

### Device name

Names are stored in `/Users/Shared/audio8dj.conf`:

```
name=Studio                 # every device without its own name
name.SN-XXXXXXXXXX=A8 Live  # one device, by USB serial number
```

The CoreAudio device and the MIDI ports ("<name> MIDI In/Out") take the name once no app uses the device. Some apps show the new name only after a restart, and some ask once to select the device again because they remember it by name. The CoreAudio UID stays `hnAudio8DJ:0`, and the MIDI ports keep fixed unique IDs.

## Loopback cabling

The loopback test of the app, `a8dj-benchmark` and `make hwtest` use the same two cables, back to front:

<img src="assets/loopback-cabling.svg" width="560" alt="Loopback cabling: output A 1/2 to input C 5/6, output B 3/4 to input D 7/8, all other sockets empty">

Output A 1/2 goes to input C 5/6, output B 3/4 to input D 7/8. The `quick` and `simple` benchmark use only B to D. (1) The MIDI cable is needed only by `make hwtest` and `a8dj-ctl midiloop`/`midiburst`.

## a8dj-loopback

Measures through a physical cable from an output pair to an input pair: round-trip latency, dropouts (a steady sine checked every millisecond) and frequency response. Quit audio apps first; the test signal is audible.

```
a8dj-loopback [--out 7] [--in 7] [--buffer 64] [--seconds 30]
              [--rate 48000] [--level -12] [--wav file.raw]
a8dj-loopback --check
```

`--check` is a line check of about 1.5 s: a short sine on output 1/2, then 3/4, and per output the input pair it arrives on (`check out 1-2 -> in 5-6  -14.0 dBFS`, or `-> none` below -40 dBFS). `make hwtest` runs it first.

Channels are 1-based; the pair `n`, `n+1` is used. Example for a cable from output A (1/2) to input C (5/6):

```sh
a8dj-loopback --out 1 --in 5 --seconds 20
```

The line "round trip as seen by apps" is what a DAW waits. The settings window runs the same test on 1/2 -> 5/6 and 3/4 -> 7/8 and can adopt the mean of the hardware part as reported latency.

## a8dj-benchmark

Measures the latency settings unattended and recommends the fastest one that runs without dropouts. Cabling as for the self-test ([diagram](#loopback-cabling)): output 3/4 to input 7/8 (`medium` and `full` also use output 1/2 to input 5/6). Quit audio apps, Chrome, UA Connect and browser tabs playing video first.

```
a8dj-benchmark [--mode quick|simple|medium|full] [--minutes N] [--confirm-minutes M]
               [--target-ms T] [--out 3] [--in 7]
```

| Mode | Runs | Duration |
|---|---|---|
| `quick` | search 1 min, confirm 3 min | about 6–15 min |
| `simple` (default) | search 3 min, confirm 10 min | about 20–50 min |
| `medium` | `simple` plus 44.1/48/96 kHz × buffer 32/64/128 × both routes for `fast`, `low`, `mid` | about 3–3.7 h |
| `full` | the same matrix for every candidate measured | about 3.5–6.2 h |

The search runs `fast`, `low` and `mid` at 48 kHz, buffer 64; `low + in_nbuf=6` and `1 ms × 5` (`low nbuf=5`) when no preset is clean within the target (10 ms at buffer 32); `safe` when `mid` is not clean. The best candidate then runs once more for the confirmation time; if it drops out, the next slower clean step follows (at most three confirmations). A run is clean with no resync, requeue failure, disturbed or missing block and no CoreAudio overload.

The output ends with the recommendation, for example `Recommended: mid (12.2 ms at buffer 32)` and the `a8dj-ctl latency` command to apply it, or `none confirmed` with the reason. The Markdown report is saved on the Desktop and copied to the clipboard; it contains no serial number, computer or user name. The previous config is restored afterwards, also on Ctrl-C. Results are welcome as a [benchmark issue](https://github.com/t0b1hh/Audio8DJ-Mac-Driver/issues/new?template=benchmark_result.md).

**Fine tuning.** `in_nbuf` deepens only the IN queue: capture latency stays the same, late callbacks get more room before the clock resyncs. `nbuf` deepens the OUT queue and adds 1 ms output latency per step at `uframes=8`. For scratching with timecode vinyl, a round trip below about 10 ms at buffer 32 feels direct; above it, beatmatching still works fine.

## Latency profiles

```sh
bash scripts/set-latency.sh low     # 1 ms x 4 (default)
bash scripts/set-latency.sh fast    # 1 ms x 3, 0.5 ms input slack
bash scripts/set-latency.sh mid     # 2 ms x 3
bash scripts/set-latency.sh safe    # 2 ms x 4, most tolerant
bash scripts/set-latency.sh show    # configuration, live status, event log tail
```

The profile is written to `/Users/Shared/audio8dj.conf` (through `a8dj-ctl latency`) and applies once no app uses the device; `--restart` restarts coreaudiod to apply it at once. The DAW buffer size is separate.

## Watching counters

`bash tools/a8dj-watch.sh` prints a line whenever a driver counter moves (resyncs, starvation, MIDI errors). Run it, reproduce a click, and see which counter ticked. The driver's event log is `/tmp/a8dj-events.log`.

## Hardware self-test (source tree)

With loopback cables (MIDI OUT to IN, output A to input C, output B to input D), `make hwtest` first checks the cabling, then MIDI without audio, both audio routes (level, round trip, dropouts) and MIDI during streaming. See [hardware-test.md](hardware-test.md).
