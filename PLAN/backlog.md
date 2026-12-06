# Backlog: offene Kleinigkeiten

Stand: 2026-12-05. Hier sammeln sich die Reste der abgeschlossenen Pläne in `PLAN/done/`, damit kein Plan nur wegen eines offenen Tests liegen bleibt. Größere Vorhaben behalten ihren eigenen Plan (siehe unten).

Status: ✅ erledigt · ⏳ in Arbeit / umgesetzt, Test offen · 🟡 offen. Wer: **U** = User (Hardware, Apps), **C** = Claude (Code, Doku). Erledigte Zeilen bleiben stehen, bis der nächste Plan sie aufräumt.

Gerät: **A8** = Audio 8 DJ (1. Gen., caiaq, PID `1978`), der einzige Treiber heute. **A4** = Audio 4 DJ (1. Gen., caiaq, `0839`): nur der Eingangsmodus (Byte 0), kein Ground Lift, kein Lock, Zustand nicht zurücklesbar; „später A4“ heißt, die Frage kommt mit dem Audio-4/6-Plan wieder. **A6/A10** = Traktor Audio 6/10 (2. Gen., XMOS): keine caiaq-Steuer-Bytes und kein EP1, #6–#9 gelten dort nicht; ihre eigenen Fragen (Phono/Thru-Schalter, Umschalten auf class-compliant) stehen im Audio-4/6-Plan. „–“ = kein Gerät (Text, Übersetzung).

| # | Status | Kategorie | Gerät | Bezeichnung | Beschreibung | Wer | Quelle |
|---|---|---|---|---|---|---|---|
| 1 | 🟡 | Code | A8 | Toten Code entfernen | `kBoxUID` (`plugin/Audio8DJ.c`), `publishTick`, `dllB`, `dllC` in `g` und das unerreichbare `case 192000` in `RateCode` (`plugin/usb_engine.c`). Code 3 für 192 kHz im Doc-Kommentar von `RateCode` festhalten. Kein neuer Test, Build und Tests bleiben grün. | C | cleanup #2 |
| 2 | 🟡 | Code | A8 | Profil-Werte nur an einer Stelle | `ConfigFile.swift` (`profile(_:)`) hat eine eigene Kopie der Preset-Werte aus `usb_engine.c` `ApplyPreset`; beim Ändern eines Presets müssen beide angepasst werden. Mindestens ein Test, der beide vergleicht. | C | benchmark, „Gefunden“ |
| 3 | 🟡 | Messung | A8 | `fast` nach Reboot | `fast` nach einem Neustart 5 min messen (`a8dj-loopback` oder `a8dj-benchmark --mode quick`). | U | cleanup |
| 4 | ✅ | Hardware-Test | A8 | `make hwtest` mit `low` grün | Ohne Chrome, UA Connect und Video-Tabs im Browser. 2026-12-04 auf dem M3 noch Resyncs (19 / 4 pro Route); ein Firefox-Tab mit Video war ein Störer. 2026-12-05 auf dem M3 alle Checks PASS, 0 Resyncs. | U | cleanup |
| 5 | 🟡 | Hardware-Test | A8 | Intel-Mac mit Big Sur | Schritte 1–7 und 11 aus `docs/hardware-test.md` auf macOS 11. Bisher nur Intel mit Sequoia getestet. | U | cleanup, design #6, plan Task 7 |
| 6 | 🟡 | Hardware-Analyse | A8 | A/B getrennt schaltbar? | Gilt der Eingangsmodus (Byte 0) für A und B gemeinsam? Falls getrennt möglich, bekommt jede Seite eine eigene Auswahl. Hardware-Test Schritt 4. | U | design #1 |
| 7 | 🟡 | Hardware-Analyse | A8, später A4 | Moduswechsel beim Streaming | Knackt oder bricht der Ton ab, wenn der Modus während des Streamings wechselt? Falls ja, warnt die App. Hardware-Test Schritt 8. | U | design #3 |
| 8 | 🟡 | Hardware-Analyse | A8 | Phono-Gain | Ist die Phono-Gain-Stufe über Byte 1, 2 oder 4 steuerbar? Nur dann bekommt sie einen Regler. Hardware-Test Schritt 13. | U | design #4 |
| 9 | 🟡 | Hardware-Analyse | A8, später A4 | EP1 und Sleep | Hat der dauerhaft offene EP1 Nebenwirkungen auf Sleep/Wake oder den Stromverbrauch? Hardware-Test Schritt 12. | U | design #5 |
| 10 | ⏳ | Hardware-Test | A8 | Protokoll ausfüllen | Ergebnistabelle in `docs/hardware-test.md` für die übrigen Schritte (0, 2, 3, 5, 7, 9, 10, 15, 16) ausfüllen. | U | plan Task 7 |
| 11 | ⏳ | Hardware-Test | A8 | App gegen die Spec | Eingangswahl, Ground Lift, Sperre, Latenz speichern, Icon-Zustände in der Menüleiste. | U | plan Task 8 |
| 12 | 🟡 | Hardware-Test | A8 | Installer über Fremdtreiber | pkg auf einem Mac mit installiertem sawada- oder OpenA8DJ-Treiber installieren; danach ist nur „hn Audio 8 DJ“ in Audio-MIDI-Setup sichtbar. | U | plan Task 9 |
| 13 | ⏳ | Hardware-Test | A8 | Gerätename umbenennen | `a8dj-ctl name "…"` bzw. Feld in der App: CoreAudio-Gerät und MIDI-Ports heißen danach so, sobald keine App das Gerät nutzt. | U | device-name |
| 14 | 🟡 | Hardware-Test | A8 | Gerätename in DAWs | Übernehmen Traktor, Bitwig und Ableton die Namensänderung live oder erst nach Neustart? Ergebnis in `docs/compatibility.md`. | U | device-name |
| 15 | 🟡 | Hardware-Test | A8 | Benchmark in der App | „Benchmark…“ zeigt den Fortschritt live, danach den Report; Copy report, Show in Finder; Dialog und „Apply recommendation“ füllen den Tab „Latency“ als custom, nach Save zeigt `a8dj-ctl latency` die Werte. | U | benchmark Schritt 4 |
| 16 | 🟡 | Hardware-Test | A8 | Benchmark stoppen | „Stop“ mitten im Lauf und Beenden der App stellen die Config wieder her; während des Laufs sind Loopback-Test, Sprachwechsel und Save gesperrt. | U | benchmark Schritt 4 |
| 17 | 🟡 | Hardware-Test | A8 | Loopback-Test beide Routen | Der Loopback-Test der App zeigt auf 1/2 → 5/6 und 3/4 → 7/8 ein Signal; „Use as HW latency“ übernimmt den Mittelwert. | U | benchmark Schritt 4b |
| 18 | 🟡 | Messung | A8 | Benchmark auf dem Intel-Mac | Voller Lauf (`simple`) auf dem MacBook Pro 2013. Erwartet: `low` nicht sauber, Empfehlung unter 10 ms oder `mid`. Report als Issue bzw. in `docs/compatibility.md`. | U | benchmark |
| 19 | 🟡 | Hardware-Test | A8 | Config nach dem Benchmark | Nach einem Lauf und nach Ctrl-C ist `/Users/Shared/audio8dj.conf` byte-gleich (`cmp` gegen eine Kopie). | U | benchmark |
| 20 | 🟡 | Übersetzung | – | Japanisch gegenlesen | `app/Resources/ja.lproj/Localizable.strings`, `docs/app.ja.md`, `README.ja.md` und die Alt-Texte von jemandem mit Japanisch-Kenntnissen prüfen lassen (z. B. Issue mit `help wanted`). `tests/localization_test.swift` prüft Schlüssel und Platzhalter. Danach im CHANGELOG vermerken; heute weist nur der CHANGELOG (0.3.0) darauf hin, die README nicht. | U/C | app-language |
| 21 | 🟡 | Idee | A8 | Zwischenstufe als Preset | Gewinnt in den Benchmark-Reports mehrerer Macs regelmäßig eine Zwischenstufe (z. B. `low in_nbuf=6`), wird sie ein eigenes Preset in `ApplyPreset`, `a8dj-ctl latency` und `ConfigFile.swift`. Name offen. | C | benchmark, „Später“ |

## Eigene Pläne (größere Vorhaben)

| Plan | Status | Inhalt |
|---|---|---|
| `2026-12-02-midi-toggle-plan.md` | 🟡 | MIDI In/Out einzeln abschaltbar, MIDI Panic |
| `2026-12-02-multi-device-plan.md` | 🟡 | mehrere Audio 8 DJ gleichzeitig |
| `2026-12-02-audio4-audio6-plan.md` | 🟡 | Audio 4 DJ, Traktor Audio 6/10, Komplete Audio 6 MK1 (baut auf Multi-Device auf) |
| `future-settings-sidebar.md` | 🟡 | Settings mit Seitenleiste, zusammen mit Multi-Device |
