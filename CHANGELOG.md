# Changelog

## [0.3.2]

- App: asks for microphone access (`NSMicrophoneUsageDescription`). Without it macOS gave the loopback test and the benchmark started from the app only zeros on the inputs (`input peak -240.0 dBFS`, frequency response `nan`). Allow it when asked, see `docs/permissions.md`.
- `a8dj-loopback`: without signal the hardware path and the frequency response are reported as "not measured" instead of `0 frames` and `nan`, so the app no longer offers 0 ms as measured latency. Exact digital silence gets a hint to the microphone permission.
- App: Cmd+A, Cmd+C, Cmd+V, Cmd+X and Cmd+Z work in the settings window (Diagnostics output, input fields); the menu bar app had no Edit menu to route them.

## [0.3.1]

- MIDI In and MIDI Out can be switched off separately (`midi_in=0` / `midi_out=0` in `/Users/Shared/audio8dj.conf`, `a8dj-ctl midi in|out on|off`, checkboxes in the Device tab of the settings). The ports stay visible, so mappings and routing are kept; switching off ends notes still held.
- MIDI panic: `a8dj-ctl panic` and a button in the Device tab send note off for every note, sustain off, all sound off, reset controllers and all notes off on all 16 channels to the device at MIDI OUT, also while MIDI Out is off.
- MIDI output brake: the device loses blocks of about 100 bytes when it gets MIDI faster than it plays it out (about 1.3 KB/s, measured with a loopback cable). `a8dj-midid` now paces longer bursts (panic, SysEx dumps) to 1200 bytes/s; single messages and chords still go out at once. Adjustable with `a8dj-ctl midirate` (`midi_out_rate`, 0 = off, 600–3000). The MIDI output queue holds 1 MiB (was 128 KiB), so SysEx dumps sent in one go are no longer cut.
- `a8dj-ctl midiburst [N]` sends the panic message N times at once through the MIDI loopback cable and checks that every message comes back; `make hwtest` runs it once.
- `make hwtest` starts with a line check of about 3 s (`a8dj-loopback --check` and one MIDI loop): if a cable is missing or in the wrong socket, it names the cable and the right socket and stops before the long checks.
- Benchmark: `a8dj-benchmark` measures the latency settings unattended (modes quick, simple, medium, full; about 6 minutes to 6 hours), confirms the best candidate with a longer run, falls back to the next slower clean step and recommends a preset or custom values. Saves a Markdown report on the Desktop (no serial number, computer or user name), copies it to the clipboard and restores the config, also on Ctrl-C. Installed to `/usr/local/bin`. Results can be shared through a new benchmark issue template.
- `a8dj-ctl latency` shows the latency setting and the values the driver runs, and sets a preset with overrides (`a8dj-ctl latency low in_nbuf=6`). `scripts/set-latency.sh` uses it. **Changed:** switching the profile now also resets `in_nbuf` to the default, as it replaces every latency line.
- App: Benchmark in the Diagnostics tab with mode menu, live output, Stop, Copy report, Show in Finder and Apply recommendation (fills the Latency tab with custom values; saved with Save). The loopback test measures both self-test routes (output 1/2 to input 5/6, output 3/4 to input 7/8) instead of 7/8 to 7/8 and adopts their mean; the Diagnostics tab groups cabling, loopback test and benchmark.

- Driver: `nbuf=5` is accepted (was at most 4), so `uframes=8 nbuf=5` gives a step between `low` (1 ms x 4) and `mid` (2 ms x 3); about 1 ms more output latency than `low`, not yet measured. No preset uses it.
- App: the App tab of the settings shows the app and driver versions. The build number is the build time (YYMMDDHHMM), set by the build scripts.
- Build: `scripts/build.sh` notes that building the tools and the app may take several minutes on older systems, and prints `built:` with the output folder when done.
- Self-test: waits up to 5 s for a running audio stream to stop (with a note) before the MIDI-only check, so back-to-back runs no longer fail with `streaming is 1, expected 0`.
- Documentation: the README compares the driver with OpenA8DJ.
- Documentation: tested on a late 2013 Intel MacBook Pro (`make hwtest` passes; `mid` recommended for older Intel Macs, `low` has sporadic resyncs there).
- Documentation: build guide for the Traktor Scratch multicore cable (`docs/multicore-cable.md`, en/de) and a test status table for 0.3.1 in `docs/hardware-test.md`.
- Release: pushing a tag `vX.Y.Z` builds, tests and publishes a GitHub Release with the ZIP, the pkg and `SHA256SUMS.txt` (`.github/workflows/release.yml`); the release notes are the CHANGELOG section of that version.

## [0.3.0]

- Device name configurable per device by USB serial number: `name=` and `name.<serial>=` in `/Users/Shared/audio8dj.conf`, `a8dj-ctl name`, name field in the app settings. Applies between sessions; the status reports `name` and `serial`.
- MIDI ports are named after the device and have fixed unique IDs; `a8dj-ctl midiloop` finds them by ID.
- Menu bar app in English, German and Japanese (Japanese needs review by a native speaker); language menu in the settings, default follows macOS with English as fallback.
- Settings window with tabs Device, Latency, Diagnostics and App; the window no longer gets cut off at the bottom.
- Documentation: screenshots of the app, `docs/app.md` (English, German, Japanese) and `docs/cli.md`, a Logic Pro page with the channel name mapping, tested hardware in `docs/compatibility.md`; the Japanese README is now a summary pointing to the English one.
- Build: test binaries go to `build/tests/`; scripts got header comments and a clearer layout, `set-latency.sh` runs with `set -euo pipefail`.

## [0.2.0] - hn Audio 8 DJ fork

- Fork of sawada256/Audio8DJ-Mac-Driver with its own identity: device `hn Audio 8 DJ` (UID `hnAudio8DJ:0`), MIDI ports `hn Audio 8 DJ MIDI In/Out`, bundle IDs `de.hn-worx.a8dj.*`.
- macOS 11 Big Sur is the minimum (was 12), Universal arm64 + x86_64.
- MIDI works without audio streaming: a device link keeps the USB interface and EP1 open while no app streams; the stream takes over on StartIO.
- Input controls: input mode (TC vinyl / TC CD-line / phono), ground lift per mode, front-panel switch lock via EP1 WRITE_IO; device state polled with READ_IO; last known state persisted (`/Users/Shared/hn-audio8dj.state`) and restored per connection.
- Custom CoreAudio properties `'hnCT'` (control) and `'hnST'` (status) on the device.
- Default latency profile is `fast`; `safe`/`mid`/`low` reset the input slack explicitly.
- New tools: `a8dj-ctl` (status, get/set controls, watch, MIDI loop test); `a8dj-loopback` is now installed.
- Menu bar app `hn Audio 8 DJ` with settings window.
- Installer detects, backs up and removes the sawada256 and OpenA8DJ drivers.

## [Unreleased upstream changes included in this fork]

- Start-time overload fixed (StartIO now returns after the first device frame). Resync gaps shortened (now+2..now+4; measured 3 ms → 1 ms for the common case), retired transfers requeued promptly, MIDI OUT drops fixed with retries (200-byte SysEx verified on a loopback). Idle MIDI thread wakeups cut from 500/s to 5/s. Channel names published. New opt-in key `in_nbuf`.
- MIDI IN timestamps were always 0, so Cubase placed every recorded note at the start of the take (held notes became long notes up to the stop). Packets now carry the host time they were received.

- Output latency no longer counts the USB queue lead twice; device latency is reported from `hw_latency_in_us` / `hw_latency_out_us`.
- Lost or rescheduled IN packets now advance the clock (as silence) instead of shifting it, which had made drift correction starve the device's output FIFO; OUT skips the same gap.
- Clock is filtered with bus-frame time and a delay-locked loop, keeping callback jitter out of zero timestamps.
- Late capture reads return silence instead of repeating the newest sample.
- Sample-rate changes while running restart USB at the new rate instead of failing.
- Float to 24-bit output uses 2^23 scaling with rounding (bit-exact for 24-bit sources).
- Diagnostics: per-direction resync counts, last-second clock error / completion delay / margins in the status file, and a timestamped event log at `/tmp/a8dj-events.log`.
- Diagnostics fixes: capture margin reports the actual shortfall instead of saturating at -LONG_MAX; output with no CoreAudio writer (input-only use) is counted as idle, not as starvation, with idle/resume events logged.
- New `fast` profile (1 ms × 3, 0.5 ms input slack): 6.7 ms round trip at a 32-frame buffer, 6.0 ms at 16, measured on a loopback.
- The driver re-reads the config while the device is idle and applies it through a configuration change; no coreaudiod restart. The queue never drops below 3 ms (1 ms × 2 measured unschedulable).
- New loopback measurement tool `a8dj-loopback` (latency, dropouts, frequency response).
- New `in_margin_us` / `out_margin_us` keys; `set-latency.sh` keeps non-preset settings.

## [0.1.0] - 2026-09-13

Initial release: 8-channel input/output, USB presence monitoring, MIDI bridge, embedded firmware, Universal builds, ZIP/pkg installers, and Japanese/English guides.

Known limitations: [compatibility](docs/compatibility.md).
