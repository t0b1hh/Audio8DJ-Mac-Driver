# Hardware-Test hn Audio 8 DJ 0.2.0

[English](hardware-test.md)

Dieses Protokoll klärt die offenen Gerätefragen (`PLAN/backlog.md`, #6–#9) und prüft die neuen Funktionen. Jeder Schritt hat einen Befehl und das erwartete Ergebnis. Bitte die Ergebnisse unten in die Tabelle eintragen und zurückmelden.

## Vorbereitung

1. DAWs und Traktor beenden.
2. Bauen und installieren:
   ```sh
   make build && make install
   ```
   Ist der sawada- oder OpenA8DJ-Treiber installiert, vorher entfernen. Ab 0.2.0 übernimmt das der Installer selbst (Task 9).
3. Audio 8 DJ anstecken und 5 s warten.

## Schnelltest

Kabel: MIDI OUT → MIDI IN, Ausgang A 1/2 → Eingang C 5/6, Ausgang B 3/4 → Eingang D 7/8. Audio-Apps sowie Chrome und UA Connect beenden (sie verursachen Aussetzer), Lautsprecher leise (auf A und B liegt Testsignal), dann:

```sh
make hwtest
```

Beginnt mit einem Line-Check von etwa 3 s: Fehlt ein Kabel oder steckt es falsch, nennt er das Kabel und bricht ab. Danach prüft er MIDI ohne Audio, dann je Strecke Latenz, Pegel und Aussetzer, mit MIDI-Loop während des Audiostroms. Am Ende `all checks passed` oder die Zahl der Fehler. Er deckt die Schritte 6, 9 und 11 ab.

## Benchmark

`make hwtest` misst 20 s pro Strecke; Aussetzer alle paar Minuten rutschen durch. Gleiche Verkabelung, dann:

```sh
a8dj-benchmark --mode quick    # etwa 6–15 min; Standard simple: etwa 20–50 min
```

Misst `fast`, `low`, `mid` und bei Bedarf Zwischenstufen und `safe`, bestätigt den besten Kandidaten mit einem längeren Lauf und endet mit `recommend: …` und dem Report auf dem Schreibtisch. Die Config wird danach wiederhergestellt. Optionen und Modi: [cli.md (englisch)](cli.md#a8dj-benchmark). Den Report bitte als [Benchmark-Issue](https://github.com/t0b1hh/Audio8DJ-Mac-Driver/issues/new?template=benchmark_result.md) posten.

## Schritte

| # | Befehl / Aktion | Erwartet |
|---|---|---|
| 0 | `a8dj-ctl usb` (öffnet das Gerät nicht) | Liste der Interfaces/Alt-Settings mit Endpunkten. **Notieren:** letzte Zeile `EP1 (MIDI/control) on alt 0: yes/no`. Bei `yes` kann der Treiber im Leerlauf ohne reservierte Audio-Bandbreite laufen |
| 1 | `a8dj-ctl status` | `connected 1`, `midi 1`, `streaming 0`, `firmware` ≠ 0, `uframes 8`, `nbuf 4` (Profil `low`), `linkAlt 0` (Leerlauf ohne Audio-Bandbreite; `1` = Firmware antwortet auf alt 0 nicht, Rückfall aktiv: bitte melden) |
| 2 | `a8dj-ctl get` | `known 1`, `mode` passend zur LED (<img src="assets/dot-green.svg" width="12" height="12" alt="grün"> 0 TC Vinyl, <img src="assets/dot-yellow.svg" width="12" height="12" alt="gelb"> 1 CD/Line, <img src="assets/dot-orange.svg" width="12" height="12" alt="orange"> 2 Phono) |
| 3 | `a8dj-ctl watch` laufen lassen, Modus-Schalter am Gerät drücken | Innerhalb von ≤ 0,5 s erscheint ein neuer Block mit geändertem `mode` |
| 4 | `a8dj-ctl set mode=phono`, dann `mode=tc-cd`, dann `mode=tc-vinyl` | LED wechselt jeweils. **Notieren:** Wechseln A und B gemeinsam oder nur einer? |
| 5 | `a8dj-ctl set lock=1`, dann Schalter am Gerät drücken | Modus bleibt (Schalter gesperrt). Danach `a8dj-ctl set lock=0` |
| 6 | MIDI-Kabel von MIDI OUT nach MIDI IN, **keine** Audio-App offen: `a8dj-ctl midiloop` | `midiloop: 10/10 notes came back` |
| 6a | Gleiches Kabel: `a8dj-ctl midiburst 3` | `midiburst: 6336/6336 messages`, etwa 11 s. Mit `a8dj-ctl midirate 0` (Bremse aus) sind sporadische Verluste von etwa 100 Bytes zu erwarten; danach `a8dj-ctl midirate default` |
| 6b | `a8dj-ctl midi out off`, 2 s warten, `a8dj-ctl midiloop`; dann `a8dj-ctl midi out on`, 2 s warten, `a8dj-ctl midiloop` | 0/10, dann 10/10; die Ports bleiben in Traktor sichtbar |
| 7 | Gerät ab- und wieder anstecken, `a8dj-ctl get` | Der zuletzt gesetzte Modus ist wieder aktiv |
| 8 | Traktor starten, Deck spielen lassen, `a8dj-ctl set mode=phono` und zurück | **Notieren:** hörbares Knacken oder Aussetzer? |
| 9 | Während Traktor läuft: `a8dj-ctl midiloop` | 10/10 (MIDI während Audio) |
| 10 | Traktor beenden, innerhalb 1 s `a8dj-ctl midiloop` | 10/10, höchstens einzelne fehlen (Übergabe ≤ 250 ms) |
| 11 | Ausgang 7/8 (Kopfhörer) per Kabel auf Eingang 7/8: `a8dj-loopback --out 7 --in 7 --buffer 32 --seconds 30` bei 44,1 / 48 / 96 kHz (`--rate 96000`) | 0 Aussetzer, 0 Resyncs; Roundtrip notieren |
| 12 | Mac in den Ruhezustand, aufwecken, `a8dj-ctl status` | `connected 1`, `midi 1` |
| 13 | `a8dj-ctl raw` bei jedem Modus notieren | Rohbytes für die Phono-Gain-Suche: Ändern sich Byte 1, 2 oder 4 je nach Situation? |
| 14 | Schritte 1–7 und 11 auf dem Intel-Mac mit Big Sur wiederholen | wie oben |
| 15 | Traktor beenden, dann Modus-Schalter am Gerät drücken, 2 s warten, `a8dj-ctl get` | Der am Gerät gewählte Modus bleibt (wird nicht zurückgesetzt) |
| 16 | `a8dj-ctl set mode=phono`, dann `sudo killall coreaudiod`, 5 s warten, `a8dj-ctl get`; zusätzlich `ls -l /Users/Shared/hn-audio8dj.state` | `mode 2`; die Datei existiert (sonst zeigt `bash scripts/set-latency.sh show` „state-file-not-writable“) |

## Teststand 0.3.1

Stand 2026-12-05, auf dem M3 mit macOS 15 und Profil `low`. Auf dem Intel-Mac noch nicht getestet.

| Funktion | Getestet | Ergebnis |
|---|---|---|
| `make hwtest` mit Line-Check und MIDI-Burst | ja | alle Checks PASS, 0 Aussetzer, 0 Resyncs |
| Line-Check mit fehlendem Kabel (Ausgang B abgezogen) | ja | nennt Kabel und richtige Buchse, bricht ab |
| `a8dj-ctl midiburst 3` | ja | 6336/6336, 10,8 s |
| MIDI Out aus/an (`midiloop`) | ja | 0/10, danach 10/10 |
| MIDI-Panic über `a8dj-ctl panic` | ja | 4304 Bytes hin und zurück, nichts verloren |
| Button „MIDI panic“ in der App | ja | kein Fehler |
| MIDI-Panic aus der DAW (Logic, Traktor) | nein | |
| MIDI In aus/an | nein | |
| Gehaltene Noten enden beim Abschalten von MIDI Out | nein | |
| Ports bleiben in Traktor sichtbar, solange abgeschaltet | nein | |
| `a8dj-ctl midirate 0` als Gegenprobe | nein | |
| Multicore-Kabel ([Bauanleitung](multicore-cable.de.md)) | nein | Farben am Interface nicht geprüft |

## Ergebnisse

| # | Mac / macOS | Ergebnis | Notiz |
|---|---|---|---|
| 0 | | | EP1 auf alt 0? |
| 1 | | | |
| 2 | | | |
| 3 | | | |
| 4 | | | A/B gemeinsam? |
| 5 | | | |
| 6 | | | |
| 7 | | | |
| 8 | | | Knacken? |
| 9 | | | |
| 10 | | | |
| 11 | | | ms bei 44,1 / 48 / 96 |
| 12 | | | |
| 13 | | | Rohbytes |
| 14 | | | |
| 15 | | | |
| 16 | | | Datei vorhanden? |

## Bei Problemen

- `bash scripts/set-latency.sh show` zeigt Config, Status-Datei und Event-Log.
- `log stream --predicate 'eventMessage CONTAINS "Audio8DJ"'` zeigt die Treiber-Logs.
- Zurück zu ruhigeren Latenzen: `bash scripts/set-latency.sh safe`.
