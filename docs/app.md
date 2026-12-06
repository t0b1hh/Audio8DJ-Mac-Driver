# Menu bar app

[Deutsch](app.de.md) · [日本語](app.ja.md)

The app "hn Audio 8 DJ" lives in the menu bar. It talks to the driver through its CoreAudio properties; quitting or restarting it never interrupts audio or MIDI.

## Menu

<img src="assets/app-menu-item.png" width="440" alt="Menu bar menu: status line, input modes, Settings, Quit">

- **Status:**
  - <img src="assets/dot-gray.svg" width="12" height="12" alt="gray"> not connected
  - <img src="assets/dot-green.svg" width="12" height="12" alt="green"> connected
  - <img src="assets/dot-yellow.svg" width="12" height="12" alt="yellow"> dropouts or resyncs in the last 10 s, or another program holds the device
- **Status line:** sample rate, latency profile, MIDI state, dropouts since the stream started.
- **Input mode:** Timecode Vinyl, Timecode CD / Line or Phono. Disabled until the driver knows the device state.

When another program holds the device, the menu names it ([details](troubleshooting.md#other-programs-holding-the-device)):

<img src="assets/app-menu-warning.png" width="500" alt="Menu with a warning that Google Chrome is accessing the device">

## Settings

### Device

<img src="assets/app-device.png" width="560" alt="Settings, Device tab: name, serial number, ground lifts, lock">

- **Name:** the device's own name, stored by serial number (`name.<serial>=` in `/Users/Shared/audio8dj.conf`). Empty means the default name. Applies once no app uses the device; the MIDI ports follow. Same as `a8dj-ctl name "…"`.
- **Inputs:** ground lift per input mode and the lock for the front-panel switch. Applied immediately.
- **MIDI:** MIDI In (device to apps) and MIDI Out (apps to device) can be switched off separately; the ports stay visible in apps, so mappings and routing are kept. Switching off ends notes still held. Applies within about 2 s. Same as `a8dj-ctl midi in|out on|off`.
- **MIDI panic:** ends all notes on the device connected to MIDI OUT (note off for every note, sustain off, all sound off, reset controllers on all 16 channels), also while MIDI Out is off. Same as `a8dj-ctl panic`.

### Latency

<img src="assets/app-latency.png" width="560" alt="Settings, Latency tab: profile and individual values">

- **Profile:** `low` (default), `fast`, `mid`, `safe`, or custom values. Empty fields use the driver default.
- Saved to `/Users/Shared/audio8dj.conf`; applies once no app uses the device. Sample rate and buffer size are set in the DAW.

### Diagnostics

<img src="assets/app-diagnostics.png" width="560" alt="Settings, Diagnostics tab: counters, event log, loopback test, benchmark">

- **Counters:** connection, streaming, MIDI, firmware, resyncs, dropouts, clock deviation, MIDI errors. All zero is the goal.
- **Open event log:** `/tmp/a8dj-events.log`, one line per resync and a summary per second while streaming:

  <img src="assets/log-window.png" width="560" alt="Event log with resync lines">

  Many `resync` lines mean the USB timing is disturbed; see [Troubleshooting](troubleshooting.md).
- **Cabling** for the loopback test and the benchmark, back to front:

  <img src="assets/loopback-cabling.svg" width="560" alt="Loopback cabling: output A 1/2 to input C 5/6, output B 3/4 to input D 7/8, all other sockets empty">

  The `quick` and `simple` benchmark use only B 3/4 to D 7/8. (1) The MIDI cable is only for `make hwtest`.
- **Loopback test:** measures the round trip on both routes of the self-test cabling (output 1/2 to input 5/6 and output 3/4 to input 7/8, 10 s each), then offers the mean hardware part as reported latency. Only without a running audio app; the test signal is audible.
- **Benchmark:** runs `a8dj-benchmark` in the mode chosen in the menu (quick 6–15 min, simple 20–50 min, medium 3–3.7 h, full 3.5–6.2 h; see [cli.md](cli.md#a8dj-benchmark)) and shows its progress live; the button turns into Stop. Then the report is shown and saved on the Desktop; **Copy report** and **Show in Finder** work with it. With a recommendation, a dialog offers to fill it in: **Apply recommendation** enters it as custom values in the Latency tab, **Save** there writes it. While the benchmark runs, the loopback test, the language menu and Save in the Latency tab are locked; quitting the app stops the benchmark and restores the config.

### App

<img src="assets/app-settings.png" width="560" alt="Settings, App tab: language and start at login">

- **Language:** System (default), English, Deutsch, 日本語. The app restarts to switch; audio and MIDI keep running.
- **Start at login:** adds a LaunchAgent in `~/Library/LaunchAgents`.
- **App version, Driver version:** the installed versions; after an update both should match, including the build number (build time, YYMMDDHHMM). "not installed" means the driver is missing.
