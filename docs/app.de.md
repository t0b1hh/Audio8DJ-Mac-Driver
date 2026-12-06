# Menüleisten-App

[English](app.md) · [日本語](app.ja.md)

Die App „hn Audio 8 DJ“ sitzt in der Menüleiste. Sie spricht über die CoreAudio-Properties mit dem Treiber. Beenden oder Neustarten der App unterbricht Audio und MIDI nie. Die Screenshots zeigen die englische Oberfläche.

## Menü

<img src="assets/app-menu-item.png" width="440" alt="Menü: Statuszeile, Eingangsmodi, Einstellungen, Beenden">

- **Status:**
  - <img src="assets/dot-gray.svg" width="12" height="12" alt="grau"> nicht verbunden
  - <img src="assets/dot-green.svg" width="12" height="12" alt="grün"> verbunden
  - <img src="assets/dot-yellow.svg" width="12" height="12" alt="gelb"> Aussetzer oder Resyncs in den letzten 10 s, oder ein anderes Programm hält das Gerät
- **Statuszeile:** Samplerate, Latenzprofil, MIDI-Zustand, Aussetzer seit Start des Streams.
- **Eingangsmodus:** Timecode Vinyl, Timecode CD / Line oder Phono. Gesperrt, bis der Treiber den Zustand des Geräts kennt.

Hält ein anderes Programm das Gerät, nennt das Menü es ([Details, englisch](troubleshooting.md#other-programs-holding-the-device)):

<img src="assets/app-menu-warning.png" width="500" alt="Menü mit Warnung, dass Google Chrome auf das Gerät zugreift">

## Einstellungen

### Gerät

<img src="assets/app-device.png" width="560" alt="Einstellungen, Tab Gerät: Name, Seriennummer, Ground Lift, Sperre">

- **Name:** der eigene Name des Geräts, gespeichert über die Seriennummer (`name.<Seriennummer>=` in `/Users/Shared/audio8dj.conf`). Leer heißt Standardname. Greift, sobald keine App das Gerät nutzt; die MIDI-Ports ziehen mit. Entspricht `a8dj-ctl name "…"`.
- **Eingänge:** Ground Lift pro Eingangsmodus und die Sperre des Schalters am Gerät. Wirkt sofort.
- **MIDI:** MIDI In (Gerät zu den Apps) und MIDI Out (Apps zum Gerät) lassen sich getrennt abschalten. Die Ports bleiben in den Apps sichtbar, Mappings und Routing bleiben also erhalten. Beim Abschalten werden noch gehaltene Noten beendet. Wirkt nach etwa 2 s. Entspricht `a8dj-ctl midi in|out on|off`.
- **MIDI-Panic:** beendet alle Noten am Gerät an MIDI OUT (Note-Off für jede Note, Sustain aus, All Sound Off, Reset Controllers auf allen 16 Kanälen), auch wenn MIDI Out aus ist. Entspricht `a8dj-ctl panic`.

### Latenz

<img src="assets/app-latency.png" width="560" alt="Einstellungen, Tab Latenz: Profil und Einzelwerte">

- **Profil:** `low` (Standard), `fast`, `mid`, `safe` oder eigene Werte. Leere Felder nutzen den Treiber-Standard.
- Gespeichert in `/Users/Shared/audio8dj.conf`; greift, sobald keine App das Gerät nutzt. Samplerate und Puffergröße stellt die DAW ein.

### Diagnose

<img src="assets/app-diagnostics.png" width="560" alt="Einstellungen, Tab Diagnose: Zähler, Ereignis-Log, Loopback-Test, Benchmark">

- **Zähler:** Verbindung, Streaming, MIDI, Firmware, Resyncs, Aussetzer, Clock-Abweichung, MIDI-Fehler. Ziel ist überall null.
- **Ereignis-Log öffnen:** `/tmp/a8dj-events.log`, eine Zeile pro Resync und während des Streamings eine Zusammenfassung pro Sekunde:

  <img src="assets/log-window.png" width="560" alt="Ereignis-Log mit Resync-Zeilen">

  Viele `resync`-Zeilen bedeuten gestörtes USB-Timing, siehe [Troubleshooting (englisch)](troubleshooting.md).
- **Verkabelung** für Loopback-Test und Benchmark, von der Rückseite (back) zur Vorderseite (front):

  <img src="assets/loopback-cabling.svg" width="560" alt="Loopback-Verkabelung: Ausgang A 1/2 auf Eingang C 5/6, Ausgang B 3/4 auf Eingang D 7/8, alle anderen Buchsen frei">

  Der Benchmark mit `quick` und `simple` nutzt nur B 3/4 auf D 7/8. (1) Das MIDI-Kabel braucht nur `make hwtest`.
- **Loopback-Test:** misst den Roundtrip auf beiden Routen der Selftest-Verkabelung (Ausgang 1/2 auf Eingang 5/6 und Ausgang 3/4 auf Eingang 7/8, je 10 s) und bietet den mittleren Hardware-Anteil als gemeldete Latenz an. Nur ohne laufende Audio-App, das Testsignal ist hörbar.
- **Benchmark:** startet `a8dj-benchmark` im gewählten Modus (quick 6–15 Min., simple 20–50 Min., medium 3–3,7 Std., full 3,5–6,2 Std.; siehe [cli.md, englisch](cli.md#a8dj-benchmark)) und zeigt den Fortschritt live; der Knopf wird zu „Stopp“. Danach erscheint der Report, gespeichert auf dem Schreibtisch; **Report kopieren** und **Im Finder zeigen** arbeiten damit. Mit Empfehlung bietet ein Dialog an, sie einzutragen: **Empfehlung übernehmen** trägt sie als custom-Werte im Tab „Latenz“ ein, **Speichern** dort schreibt sie. Während des Laufs sind Loopback-Test, Sprachmenü und Speichern im Tab „Latenz“ gesperrt; Beenden der App stoppt den Benchmark und stellt die Config wieder her.

### App

<img src="assets/app-settings.png" width="560" alt="Einstellungen, Tab App: Sprache und Start beim Anmelden">

- **Sprache:** System (Standard), English, Deutsch, 日本語. Zum Umschalten startet die App neu, Audio und MIDI laufen weiter.
- **Beim Anmelden starten:** legt einen LaunchAgent in `~/Library/LaunchAgents` an.
- **App-Version, Treiber-Version:** die installierten Versionen; nach einem Update sollten beide gleich sein, auch die Build-Nummer (Build-Zeit, JJMMTTHHMM). „nicht installiert“ heißt, der Treiber fehlt.
