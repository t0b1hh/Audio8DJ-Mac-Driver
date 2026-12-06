# Benchmark: Latenzprofile unbeaufsichtigt messen, Einstellung empfehlen, Report für den Vergleich verschiedener Macs

> Abgeschlossen 2026-12-04. Offene Reste stehen in [`backlog.md`](../backlog.md) (#2, #15–#19, #21).

## Context
Heute habe ich auf einem MacBook Pro Late 2013 (Intel) die Profile von Hand verglichen: Profil umschalten, Selftest-Läufe zählen, Event-Log auswerten. Das hat über eine Stunde gedauert. Ergebnis: `low` (9,65 ms Round Trip bei Puffer 64) hat dort etwa alle 3–4 min einen Aussetzer, `mid` lief sauber, liegt mit 13,65 ms aber über den etwa 10 ms, die für DJing mit Timecode-Vinyl wünschenswert sind. Damit Empfehlungen pro Mac-Klasse auf Daten beruhen, sollen auch andere Nutzer so eine Messung machen und ihr Ergebnis auf GitHub einstellen können.

Ziel: ein Befehl, der ohne Aufsicht läuft (Standardmodus `simple` ≈ 20–50 min, siehe **Modi**). Er misst die Profile, sucht bei Bedarf Zwischenstufen, bestätigt den besten Kandidaten mit einem längeren Lauf und empfiehlt eine Einstellung: ein Preset oder eigene Werte. Der Report ist speicherbar und kopierbar und enthält die Mac-Daten. Start per Kommandozeile oder aus der App; in der App lässt sich die Empfehlung übernehmen.

## Entscheidungen
- **Weg B:** ein einziges Shell-Skript `a8dj-benchmark` enthält die gesamte Messlogik. Die App startet es im Tab „Diagnostics“ im Hintergrund und zeigt den Fortschritt dort an, wie beim vorhandenen Loopback-Test (`runLoopback`, `SettingsWindow.swift:356`). Verworfen wurden A (Terminal-Fenster: wirkt für Laien technisch, und B ist dank `runLoopback` kaum teurer) und C (die Messung nativ in Swift, dann gäbe es sie doppelt).
- **Suche, dann Bestätigung:** Ein sauberer Lauf von 3 min kann bei einem Aussetzer alle 3–4 min Glück sein. Empfohlen wird deshalb nur, was zusätzlich einen Lauf von 10 min ohne Aussetzer übersteht.
- **Latenzziel:** standardmäßig 10 ms Round Trip bei Puffer 32, einstellbar mit `--target-ms`. Zwischenstufen werden nur gesucht, wenn kein Preset das Ziel sauber erreicht.
- **Kein automatisches Öffnen von GitHub.** Der Report wird als Datei auf dem Schreibtisch gespeichert, in die Zwischenablage kopiert und ausgegeben.
- **Einstellungen über `a8dj-ctl latency`** statt über `set-latency.sh`. `a8dj-ctl` wird installiert, `set-latency.sh` nicht. Es kann auch eigene Werte setzen (Preset plus Overrides). Das ist Schritt 1, er kommt vor dem Benchmark.
- **Sichern und Wiederherstellen** über eine Kopie der Config-Datei, nicht über das Parsen des Profils. Das ist einfacher und stellt auch Werte exakt wieder her, die der Benchmark nicht kennt.

## ✅ Schritt 1: `a8dj-ctl latency`
- **`tools/a8dj-ctl.c`**:
  - `a8dj-ctl latency` zeigt die aktive Einstellung: `fast`/`low`/`mid`/`safe`, `low (default)` ohne Latenz-Zeilen, oder `custom: preset=low in_nbuf=6`. Dazu die wirksamen Werte `uframes`, `nbuf`, `in_nbuf`, `in_margin_us`, `out_margin_us`.
  - `a8dj-ctl latency safe|mid|low|fast [key=value …]` setzt das Preset und optional Overrides. Erlaubte Schlüssel sind `uframes`, `nbuf`, `in_nbuf`, `in_margin_us`, `out_margin_us`, mit denselben Grenzen wie `ApplyKey` in `plugin/usb_engine.c` (z. B. `in_nbuf` 2…`NBUF_MAX`). Ein unbekannter Schlüssel oder ein Wert außerhalb der Grenzen ergibt Exit-Code 2 und einen Hinweis, die Datei bleibt unverändert.
  - Schreibregel, erweitert gegenüber `write_profile` in `scripts/set-latency.sh`: Es entfernt die Zeilen `preset|uframes|nbuf|in_nbuf|in_margin_us|out_margin_us` und `# profile:`. Dann hängt es `# profile: X` an, danach `preset=X` (bzw. für `fast` die ausgeschriebenen Werte) und dahinter die Overrides. `hw_latency_*`, `name*`, `midi_*` und Kommentare bleiben stehen. Der Treiber wendet Presets vor einzelnen Schlüsseln an (`usb_engine.c:2754`), Overrides gewinnen also immer.
  - Neu ist, dass auch `in_nbuf` entfernt wird. Das ist eine Verhaltensänderung gegenüber `set-latency.sh`: Ein Profilwechsel setzt `in_nbuf` jetzt zurück, eine vergessene Override-Zeile kann nicht mehr hängen bleiben.
  - Schreiben über temporäre Datei plus `rename`, wie `WriteName` (`tools/a8dj-ctl.c:423`). Dabei denselben `ConfigPath()` und `A8DJ_CONF` für Tests verwenden. Das Rendern als reine Funktion, damit sie testbar ist.
  - Usage-Text ergänzen.
- **`scripts/set-latency.sh`**: wird zur dünnen Hülle. `safe|mid|low|fast` ruft `a8dj-ctl latency X` auf; der Befehl wird im PATH gesucht, sonst `build/bin/a8dj-ctl`. `show` und `--restart` bleiben. So funktionieren `set-latency.command` aus dem ZIP und alle Doku-Verweise weiter.
- **Test:** ein C-Test für die Render-Funktion. Er prüft: Latenz-Zeilen werden ersetzt, andere Zeilen bleiben, `fast` wird ausgeschrieben, Overrides stehen hinter dem Preset, eine leere Datei funktioniert, ungültige Schlüssel und Werte werden abgelehnt. Dazu ein Shell-Test gegen `A8DJ_CONF` nach dem Muster von `tests/ctl_name_test.sh`.
- Die eigene Profil-Logik in `app/Sources/ConfigFile.swift` bleibt vorerst unverändert. Die Werte müssen weiter zu `usb_engine.c ApplyPreset` passen.

## ✅ Schritt 2: `tools/a8dj-benchmark.sh`
Muster: `tools/a8dj-selftest.sh` (Funktion `status`, Parsen der Ausgabe von `a8dj-loopback`, Fakes über `A8DJ_CTL` / `A8DJ_LOOPBACK`).

**Aufruf:** `a8dj-benchmark [--mode quick|simple|medium|full] [--minutes N] [--confirm-minutes M] [--target-ms T] [--out 3] [--in 7]`
- Standard: 48 kHz, gemessen bei Puffer 64, Route Out 3/4 → In 7/8 (dieselbe Verkabelung wie beim Selftest), 3 min pro Kandidat in der Suche, 10 min für die Bestätigung, Ziel 10 ms bei Puffer 32.
- `--minutes`, `--confirm-minutes`, `--target-ms` überschreiben die Werte des Modus.

**Modi** (Stand 2026-12-03, mit dem User abgestimmt; ersetzt `--full`). Die Dauer steht in `--help`, in der App und in der Doku.

| Modus | Inhalt | Dauer |
|---|---|---|
| `quick` | Suche 1 min, Bestätigung 3 min | ≈ 6–15 min |
| `simple` (Standard) | Suche 3 min, Bestätigung 10 min | ≈ 20–50 min |
| `medium` | `simple` + Matrix für fest `fast`, `low`, `mid` (einheitlich, damit Reports verschiedener Macs vergleichbar sind) | ≈ 3–3,7 h |
| `full` | `simple` + Matrix für alle Kandidaten aus der Suche | ≈ 3,5–6,2 h |

- Matrix: 44,1, 48 und 96 kHz × Puffer 32, 64 und 128 × Route 3/4 → 7/8 und 1/2 → 5/6, ohne die schon gemessene Standardkombination. 17 Läufe à 3 min, ≈ 51 min pro Kandidat. Ergebnisse in einer zweiten Tabelle. Die Empfehlung gilt immer für 48 kHz, Puffer 64, Route 3/4 → 7/8.
- `quick`: Die Empfehlung bekommt den Hinweis „quick: short runs may miss dropouts that come every few minutes; confirm with simple.“

**Kandidaten**, geordnet von schnell nach langsam:

| Kandidat | Einstellung | Wann |
|---|---|---|
| fast | `fast` | immer |
| low | `low` | immer |
| low + in_nbuf=6 | `low in_nbuf=6` | Zwischenstufe |
| 1 ms × 5 | `low nbuf=5` | Zwischenstufe |
| mid | `mid` | immer |
| safe | `safe` | nur wenn `mid` nicht sauber |

„Sauber“ heißt: 0 Resyncs, 0 Requeue-Fehler, 0 gestörte und 0 fehlende Blöcke, 0 Überlastungen.

**Ablauf:**
1. **Vorprüfung:**
   - Das Gerät ist verbunden (`connected 1`).
   - `foreignClients` ist leer, sonst Abbruch mit Hinweis auf Chrome/UA Connect.
   - `streaming 0`, sonst „quit audio apps“.
   - Die Kabel prüft ein Lauf von 20 s mit `low`: Liegt der Eingangspegel unter -60 dBFS, bricht das Skript mit einem Hinweis auf die Verkabelung ab.
2. **Sichern:** Die Config-Datei (Pfad wie `ConfigPath()`) nach `$TMPDIR` kopieren und merken, ob es sie gab. `trap` auf EXIT/INT/TERM stellt sie wieder her, auch bei Ctrl-C oder Stop in der App: per `cat` zurück, damit Rechte und Besitzer gleich bleiben. Gab es vorher keine Datei, wird sie gelöscht.
3. **Suche**, in der Reihenfolge der Tabelle oben:
   - `fast`, `low`, `mid` laufen immer, je 3 min.
   - Ist das schnellste saubere Preset beim Round Trip für Puffer 32 über dem Ziel, laufen die Zwischenstufen. Das Skript hört bei der ersten sauberen auf.
   - `safe` läuft nur, wenn `mid` nicht sauber war.
4. **Ein Lauf pro Kandidat:**
   - `a8dj-ctl latency <Einstellung>` setzen und warten, bis `streaming 0` (höchstens 5 s), damit der Treiber die Config übernimmt.
   - `a8dj-loopback --out … --in … --buffer 64 --rate 48000 --seconds <Dauer>` ausführen.
   - Werte erfassen:
     - Round Trip: Zeile `round trip as seen by apps ~ … = X ms`. Der Wert für Puffer 32 ist dieser Wert minus 2 × 32 Frames.
     - Gestörte und fehlende Blöcke.
     - Resyncs: `resyncsIn` + `resyncsOut` aus `a8dj-ctl status`.
     - Requeue-Fehler und größte Lücke: aus `/tmp/a8dj-events.log`, nur der Abschnitt ab der letzten Zeile `=== … start`. Größte Lücke mit einer Nachkommastelle (`1.2 ms`).
     - Wirksame Werte: aus derselben `start`-Zeile (`uframes`, `nbuf`, `in_nbuf`). Weichen sie von der gewünschten Einstellung ab, wird das im Report vermerkt.
   - Fortschritt ausgeben, z. B. `[3/5] low + in_nbuf=6: 3 min … done, 0 resyncs`.
   - Aussetzer sind Messergebnisse (Kandidat nicht sauber), der Benchmark läuft weiter. Abgebrochen wird nur, wenn `a8dj-loopback` selbst mit einem Fehlercode endet (Gerät weg, IO startet nicht, Samplerate nicht setzbar): Meldung, Config zurück, Exit 1, kein Report.
5. **Bestätigung:** Der Kandidat ist der schnellste saubere, der das Ziel erreicht. Erreicht keiner das Ziel, ist es der schnellste saubere überhaupt. Er läuft noch einmal 10 min.
   - Ist er sauber, wird er empfohlen.
   - Sonst ist der nächste Kandidat die nächstlangsamere saubere Stufe in der Reihenfolge fast → low → low + in_nbuf=6 → 1 ms × 5 → mid → safe. Noch nicht gemessene Stufen werden dabei zuerst gesucht (Suchdauer); eine unsaubere wird übersprungen. So kommt auch `safe` dran, wenn `mid` durchfällt. Ziel: die sauberste Einstellung mit der geringsten Latenz (abgestimmt 2026-12-03, durchgehend seit 2026-12-04).
   - Höchstens drei Bestätigungsläufe (2026-12-04: auf dem M3 fielen `low` und `1 ms × 5` durch, `mid` kam bei zwei Läufen nie dran). Danach lautet die Empfehlung „none confirmed“ mit Grund (2026-12-04): „no setting ran without dropouts in the 3 min search.“ oder „low, 1 ms × 5 and mid were clean in the 3 min search but dropped out in the 10 min confirmation.“, dann „Quit other audio and USB programs (Chrome, UA Connect, browser tabs playing video), try another USB port or restart the Mac, then run again; see docs/troubleshooting.md.“
6. **Empfehlung:**
   - Preset: `Recommended: mid (12.3 ms at buffer 32)` plus der Befehl `a8dj-ctl latency mid`.
   - Eigene Werte: `Recommended: custom, low + in_nbuf=6 (8.3 ms at buffer 32)` plus `a8dj-ctl latency low in_nbuf=6` und die Config-Zeilen.
   - Liegt die Empfehlung über dem Ziel, steht dabei: „Note: above the 10 ms target: scratching may feel less direct, beatmatching is less critical.“
   - Zusätzlich gibt das Skript eine maschinenlesbare Zeile für die App aus: `recommend: low in_nbuf=6`.

**Mac-Daten** (ohne Seriennummer, Rechner- oder Nutzernamen):
- `sysctl -n hw.model`, `machdep.cpu.brand_string`, `hw.ncpu`, `hw.memsize` (in GB),
- `sw_vers -productVersion` und `-buildVersion`,
- `uname -m` und ob Rosetta aktiv ist (`sysctl -n sysctl.proc_translated`),
- Treiberversion aus der `Info.plist` des installierten Treiber-Bundles (`CFBundleShortVersionString`), Version von `a8dj-benchmark` (eigene Zeile „Benchmark“ im Report),
- Input-Modus aus `a8dj-ctl get`.

**Report** (Markdown):
```markdown
## hn Audio 8 DJ benchmark

| | |
|---|---|
| Mac | MacBookPro11,1, Intel Core i5-4258U @ 2.40GHz, 4 threads, 16 GB |
| macOS | 15.7.9 (24G830), x86_64 |
| Driver | 0.3.1 |
| Setup | 48000 Hz, measured at buffer 64, out 3/4 -> in 7/8, search 3 min, confirm 10 min, target 10 ms at buffer 32 |
| Date | 2026-12-03 |

| Setting | Run | Round trip (64) | Round trip (32) | Resyncs | Requeue failures | Largest gap | Disturbed | Missing |
|---|---|---|---|---|---|---|---|---|
| fast | 3 min | 8.2 ms | 6.9 ms | 12 | 1 | 6 ms | 9 | 0 |
| low | 3 min | 9.65 ms | 8.3 ms | 3 | 0 | 1 ms | 2 | 0 |
| mid | 3 min | 13.65 ms | 12.3 ms | 0 | 0 | – | 0 | 0 |
| low + in_nbuf=6 | 3 min | 9.65 ms | 8.3 ms | 0 | 0 | – | 0 | 0 |
| low + in_nbuf=6 | 10 min | 9.65 ms | 8.3 ms | 0 | 0 | – | 0 | 0 |

Recommended: custom, low + in_nbuf=6 (8.3 ms at buffer 32)
    a8dj-ctl latency low in_nbuf=6
```
- Speichern unter `~/Desktop/a8dj-benchmark-<hw.model>-<YYYY-MM-DD-HHMM>.md`. Fehlt der Schreibtisch, dann im aktuellen Verzeichnis. Den Pfad am Ende als eigene Zeile `report: <path>` ausgeben, damit die App ihn findet.
- Fortschrittszeilen sofort ausgeben (kein Puffern), denn die App zeigt sie live an.
- `pbcopy` und die Meldung „Report copied to the clipboard“. Scheitert `pbcopy`, wird das nur gemeldet, das Skript bricht nicht ab.
- Den Report ausgeben.
- Die Empfehlung wird **nicht** automatisch gesetzt. Am Ende ist die vorherige Config wiederhergestellt.

**Test:** `tests/benchmark_test.sh` nach dem Muster von `tests/selftest_test.sh`, mit Fakes für `a8dj-ctl`/`a8dj-loopback` und einem Fake-Event-Log. Ergebnisse pro Einstellung werden gesteuert. Prüft:
- Parsen der Werte und der Umrechnung auf Puffer 32,
- Zwischenstufen nur, wenn kein Preset das Ziel sauber erreicht; Stopp bei der ersten sauberen,
- `safe` nur, wenn `mid` nicht sauber ist,
- Bestätigung: der Fallback auf die nächstlangsamere saubere Stufe (nicht gemessene werden gesucht, auch `safe` nach `mid`) und die Grenze von drei Läufen,
- die Modi: Laufdauern, Matrix-Kandidaten bei `medium`/`full`, Hinweis bei `quick`,
- die Empfehlungszeilen (Preset und eigene Werte, Zeile `recommend:`),
- die Config-Datei ist nach dem Ende und nach SIGTERM byte-gleich wie vorher (auch der Fall „es gab keine Datei“),
- der Report enthält keinen `hostname`/`whoami`.

In `tests/Makefile` eintragen.

## ✅ Schritt 3: Paket
- `scripts/package.py`: `a8dj-benchmark` (aus `tools/a8dj-benchmark.sh`) kommt in die Tool-Liste nach `/usr/local/bin`.
- `packaging/install.command`, `packaging/manage.sh` (`TOOLS`) und die Deinstallation um den neuen Pfad ergänzen.
- `tests/package_test.py` erweitern.

## ⏳ Schritt 4: App, Tab „Diagnostics“ (Weg B)
Alles in **`app/Sources/SettingsWindow.swift`**. Das vorhandene Ausgabefeld `loopbackOutput` wird mitbenutzt, es gibt keine zweite Textansicht.

- **Knöpfe:** neben „Loopback test…“ kommt „Benchmark…“, davor ein Auswahlmenü mit den vier Modi samt Dauer, z. B. „simple (20–50 min)“; Standard `simple`. Während der Benchmark läuft, heißt der Knopf „Stop“. Nach dem Ende erscheinen „Copy report“, „Show in Finder“ und „Apply recommendation“. Alle drei sind ausgegraut, solange kein Report bzw. keine Empfehlung da ist.
- **Start:** ein `Process` mit `/usr/local/bin/a8dj-benchmark`, aufgebaut wie `runLoopback`. Die Ausgabe wird aber live übernommen: `pipe.fileHandleForReading.readabilityHandler` hängt jeden Block über die Main Queue an `loopbackOutput` an und scrollt ans Ende. Fehlt das Skript, erscheint dieselbe Fehlermeldung wie bei `a8dj-loopback not found`.
- **Ende** (`terminationHandler`): die Zeilen `report: <path>` und `recommend: …` aus der Ausgabe lesen und merken. Danach den Report-Inhalt aus der Datei in `loopbackOutput` anzeigen und die Knöpfe aktivieren. Ein Exit-Code ≠ 0 bleibt mit der letzten Ausgabe stehen, z. B. „foreign client“ oder „no signal“.
- **Apply recommendation:** trägt die Empfehlung immer als **custom** mit ausgeschriebenen Werten ein (Preset-Werte plus Overrides, z. B. `uframes=8 nbuf=4 in_nbuf=6`; die Presets selbst bleiben unverändert, abgestimmt 2026-12-04). Nicht gesetzte Tuning-Felder (`in_nbuf`, Margins) werden geleert wie bei `a8dj-ctl latency`, die `hw_latency`-Felder bleiben. Danach Wechsel in den Tab „Latency“; gespeichert wird erst mit „Save“, wie bei `adoptMeasurement`. Das Parsen der Zeile `recommend:` ist `ConfigFile.recommendation(fromBenchmarkOutput:)` mit Test in `tests/config_file_test.swift`.
- **Nachfrage am Ende:** Mit Empfehlung fragt ein Dialog „Fill in the recommended latency setting (…)?“ mit „Apply recommendation“ / „Not now“; Übernehmen füllt nur die Felder (wie der Knopf).
- **PATH:** Apps bekommen einen PATH ohne `/usr/local/bin`; die App setzt ihn für den Prozess davor, damit das Skript `a8dj-ctl` und `a8dj-loopback` findet.
- **Stop:** `process.terminate()` schickt SIGTERM. Der `trap` im Skript stellt die Config wieder her, die App wartet auf das Prozessende.
- **Copy report:** `NSPasteboard.general` mit dem Report-Text. Das Skript kopiert den Report zusätzlich selbst per `pbcopy`. Doppelt schadet nicht, und der Knopf funktioniert auch später noch.
- **Show in Finder:** `NSWorkspace.shared.activateFileViewerSelecting([url])`.
- **Gegenseitige Sperren:** Eine neue Variable `benchmarkRunning` wirkt in `refresh()` wie `loopbackRunning`:
  - Loopback-Test, Benchmark und Sprachwechsel sperren sich gegenseitig, denn der Sprachwechsel startet die App neu.
  - Speichern im Tab „Latency“ ist gesperrt, solange der Benchmark läuft, weil er die Config umschaltet. Nach dem Ende liest `refresh()` die Config neu ein.
- **App beendet:** Läuft beim Beenden ein Benchmark, schickt die App `terminate()` an den Prozess (`NSApplication.willTerminateNotification`, die App hat keinen AppDelegate). So stellt der `trap` die Config wieder her. Schließen des Fensters stoppt den Lauf nicht (abgestimmt 2026-12-04).
- **Modus-Menü:** Modusnamen englisch wie die CLI, Einheiten übersetzt: „simple (20–50 min)“, „simple (20–50 Min.)“, „simple（20〜50分）“.
- **Anordnung** (abgestimmt 2026-12-04, zusammen mit 4b in einem Commit): „Open event log“, dann Abschnitt **Tests** mit der gemeinsamen Verkabelung („Cables: output 1/2 to input 5/6 and output 3/4 to input 7/8. Quit audio apps first; the test signal is audible.“), Abschnitt **Loopback test** mit seinen Knöpfen, Abschnitt **Benchmark** mit Hinweis zuerst („Recommends a latency setting in 6 minutes to about 6 hours depending on the mode; quick and simple use only 3/4 to 7/8. The report is saved on the Desktop.“), dann Modus-Menü, Start/Stop und die Report-Knöpfe, darunter das Ausgabefeld.
- **Strings** in `app/Resources/{en,de,ja}.lproj/Localizable.strings`. Die Ausgabe des Skripts bleibt englisch, wie bei `a8dj-loopback`.
- Der Tab „Diagnostics“ wird höher. Prüfen, dass das Fenster weiterhin passt (siehe 0.3.0: „no longer gets cut off at the bottom“).

## ⏳ Schritt 4b: Einheitliche Verkabelung für den Loopback-Test der App
Es gilt überall dieselbe Verkabelung wie beim Selftest: **Out 1/2 → In 5/6** und **Out 3/4 → In 7/8**. Bisher misst der Loopback-Test der App (`runLoopback`, `SettingsWindow.swift:356`) von Out 7/8 nach In 7/8. Wer nach der Selftest-Anleitung verkabelt, sieht dort kein Signal (heute passiert: -240 dBFS).

- `runLoopback` misst beide Routen nacheinander, je 10 s: zuerst `--out 1 --in 5`, dann `--out 3 --in 7`. Beide Ausgaben stehen untereinander in `loopbackOutput`, jeweils mit einer Überschrift für die Route.
- Für „Übernehmen“ (`hwLatencyUs(fromLoopbackOutput:)`) wird der Mittelwert beider Routen genommen. Hat nur eine Route ein brauchbares Ergebnis, zählt diese eine. Haben beide keins, bleibt der Knopf aus wie bisher.
- Der Verkabelungs-Hinweis steht einmal im Abschnitt „Tests“ (siehe Schritt 4, Anordnung), in allen drei Sprachen.
- Doku: `docs/app.md`, `docs/app.de.md`, `docs/app.ja.md` (jeweils Zeile 48) und `docs/cli.md:68` („runs the same test on 7/8“).
- Unverändert bleibt Schritt 11 in `docs/hardware-test.md` / `.de.md`: Er misst bewusst den Kopfhörerausgang 7/8 und folgt damit der Messung von Upstream.
- Der Benchmark nutzt standardmäßig die Route 3/4 → 7/8, mit `medium`/`full` beide Routen. Das passt zu dieser Verkabelung.

## ✅ Schritt 5: GitHub und Doku
- `.github/ISSUE_TEMPLATE/benchmark_result.md`: Titel „Benchmark: <Mac model>“, ein Feld zum Einfügen des Reports, optional die genutzte DAW bzw. DJ-Software und Auffälligkeiten.
- `docs/cli.md`:
  - `a8dj-ctl latency` mit Overrides,
  - `a8dj-benchmark` mit Optionen und Empfehlung,
  - ein kurzer Absatz zum Feintuning (`in_nbuf`, `nbuf`) und zum Latenzziel bei DJing.
- `docs/hardware-test.md` / `.de.md`: Abschnitt zum Benchmark.
- `docs/compatibility.md`: „Ergebnisse beitragen“ mit Link zur Issue-Vorlage.
- `docs/app.md` (3 Sprachen): Benchmark-Knopf und „Apply recommendation“.
- `CHANGELOG.md`: Eintrag im Abschnitt 0.3.1, dazu der Hinweis, dass ein Profilwechsel jetzt auch `in_nbuf` zurücksetzt.

## 🟡 Später: Zwischenstufe als eigenes Profil
Zeigen die Benchmark-Ergebnisse mehrerer Macs, dass eine Zwischenstufe regelmäßig gewinnt (z. B. `low in_nbuf=6`), wird sie ein eigenes Preset in `usb_engine.c ApplyPreset`, `a8dj-ctl latency` und `ConfigFile.swift`. Der Name ist offen. Das ist nicht Teil dieses Plans.

## Gefunden, nicht Teil dieses Plans
- 🟡 `ConfigFile.swift` hat eine eigene Kopie der Profil-Logik (siehe Schritt 1).

## Version
Kommt in 0.3.1 (Branch `hn/0.3.1`). Die Changelog-Einträge gehen in den vorhandenen Abschnitt `## [0.3.1]`.

## Verification
- ✅ `make test`: neue Tests für `a8dj-ctl latency`, `benchmark_test.sh` und das Parsen von `recommend:` grün, bestehende ebenfalls.
- Auf echter Hardware:
  - ✅ M3 Pro: `a8dj-benchmark --minutes 1 --confirm-minutes 2` endet ohne Eingriff, und die Empfehlung ist ein Preset.
  - 🟡 Intel 2013: voller Standardlauf. Die Empfehlung stimmt mit den Handmessungen überein: `low` nicht sauber, Kandidat unter 10 ms oder `mid`.
  - 🟡 Danach ist die Config-Datei byte-gleich wie vorher (`cmp` gegen eine Kopie).
  - ✅ Der Report liegt auf dem Schreibtisch und in der Zwischenablage, seine Werte stimmen mit dem Event-Log überein.
- 🟡 Ctrl-C mitten im Lauf: Die Config ist wiederhergestellt.
- App:
  - 🟡 „Benchmark…“ zeigt den Fortschritt live, danach den Report. „Copy report“ und „Show in Finder“ funktionieren.
  - 🟡 „Apply recommendation“ füllt den Tab „Latency“, nach „Save“ zeigt `a8dj-ctl latency` die Empfehlung.
  - 🟡 „Stop“ mitten im Lauf und das Beenden der App während des Laufs stellen jeweils die Config wieder her.
  - 🟡 Während des Laufs sind Loopback-Test, Sprachwechsel und Speichern im Tab „Latency“ gesperrt.
- ✅ Report prüfen: keine Seriennummer, kein Rechner- oder Nutzername.
