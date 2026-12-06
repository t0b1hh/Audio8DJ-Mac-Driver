# MIDI In / MIDI Out einzeln abschaltbar, MIDI Panic (Settings + a8dj-ctl)

Status: 🟢 umgesetzt 2026-12-04, Hardware-Test 2026-12-05 überwiegend grün (nicht committet). Offen: die Hardware-Tests unter „Hardware-Test 2026-12-05“ und „Später: 2 MIDI-Interfaces“.

## Hardware-Test 2026-12-05 (M3, macOS 15, Profil `low`)
- 🟢 `make hwtest`: alle Checks PASS, inklusive Line-Check und `midiburst` (2112/2112, 3,6 s), Signal −5 dBFS, Round Trip 9,52 ms, keine Aussetzer und keine Resyncs.
- 🟢 Line-Check, Fehlerfall: Kabel an Ausgang B abgezogen. Meldung `output B 3/4: no signal on any input, connect it to input D 7/8`, Abbruch nach wenigen Sekunden.
- 🟢 `a8dj-ctl midiburst 3`: 6336/6336, 10,8 s.
- 🟢 `a8dj-ctl midi out off`: `midiloop` 0/10. Wieder `on`: 10/10.
- 🟢 `a8dj-ctl panic`: Δ `midiOut` = Δ `midiIn` = 4304 Bytes, `midiLost` 0. Wer den Status während der Panic abfragt (~3,6 s), sieht noch Bytes unterwegs. Das ist kein Verlust.
- 🟢 Button „MIDI panic“ in der App: läuft ohne Fehlerdialog.
- 🟡 Panic aus der DAW (Logic, Traktor): Δ `midiOut` = Δ `midiIn`.
- 🟡 `a8dj-ctl midi in off/on`: Daten vom Gerät kommen in den Apps nicht mehr an bzw. wieder an.
- 🟡 Hängende Noten: Note halten, MIDI Out abschalten. Die Note muss enden (Release).
- 🟡 Die Ports bleiben in Traktor sichtbar, während In oder Out aus ist.
- 🟡 Gegenprobe `a8dj-ctl midirate 0` mit `midiburst 3`: sporadisch FAIL erwartet, danach `midirate default`.

## Nachträge 2026-12-05 (nicht im ursprünglichen Plan)
- 🟢 `make hwtest` beginnt mit einem Line-Check (`a8dj-loopback --check` plus ein `midiloop`, etwa 3 s). Fehlt ein Kabel oder steckt es falsch, nennt er Kabel und richtige Buchse und bricht ab. Test: `tests/selftest_test.sh`.
- 🟢 `docs/multicore-cable.md` (en/de): Nachbau des Traktor-Scratch-Multicore-Kabels, nur Cinch. Die Belegung stammt aus dem Handbuch von Traktor Scratch, S. 12–15. Welche Farbe am Interface links ist, ist offen: 🟡 mit einem Originalkabel durchmessen.

Abweichungen bei der Umsetzung:
- `ConfigPath()` aus `a8dj-ctl` ist als `A8DJ_ConfigPath()` nach `plugin/device_name_inc.h` gewandert, damit `a8dj-midid` dieselbe Logik nutzt. Dort stehen auch `A8DJ_ConfValue` und `A8DJ_MidiRateParse`.
- Die App ruft für Panic `a8dj-ctl panic` auf statt selbst `launchctl`. So gibt es nur eine Implementierung.
- `a8dj-ctl midi` zeigt zusätzlich die Bremsrate.
- `a8dj-ctl panic` liest für Tests `A8DJ_MIDID_LABEL`, damit `make test` nie einen laufenden Agenten trifft.
- Beim ersten Config-Lesen nach dem Start des Agents wird kein Release gesendet: Es kann noch nichts gehalten sein.
- Hardware-Test-Doku: neue Schritte 6a (`midiburst`) und 6b (MIDI Out aus/an).

## Context
Der User möchte MIDI-Eingabe und -Ausgabe getrennt sperren können. Die Ports „<Name> MIDI In/Out“ sollen dabei in Traktor/DAW sichtbar bleiben (Mappings und Routing bleiben erhalten), es fließen nur keine Daten mehr. Schaltbar in der Settings-App und per `a8dj-ctl`.

## Ansatz
Das Sperren passiert nur in `a8dj-midid`; Treiber und USB bleiben unverändert. Gespeichert wird in `audio8dj.conf` (der Treiber ignoriert unbekannte Schlüssel, siehe `ApplyKey` in `plugin/usb_engine.c:2710`).

- `midi_in=0`: Daten vom Gerät erreichen die Apps nicht mehr.
- `midi_out=0`: Daten der Apps erreichen das Gerät nicht mehr.
- Fehlt die Zeile, ist der Kanal an. Einschalten entfernt die Zeile, so wie ein leerer Name die Namenszeile entfernt.
- Gilt global, nicht pro Gerät. Pro Seriennummer erst mit dem Multi-Device-Plan.

## Änderungen
1. 🟢 **`plugin/device_name_inc.h`**: neue Funktion `A8DJ_ConfFlagOff(text, key)`. Sie nutzt `A8DJ_NameSplit` (letzte Zeile gewinnt, Kommentare werden ignoriert) und liefert 1, wenn der Wert `0` ist. Den Dateikopf um die Zeilen `midi_in`/`midi_out` ergänzen.
2. 🟢 **`tools/a8dj-midid.c`**:
   - Neue Flags `atomic_int gMidiInOff, gMidiOutOff`.
   - Im bestehenden 2-s-Takt (`NAME_CHECK_SECONDS`, neben `SyncPortNames`) die Config-Datei lesen und die Flags setzen. Gleiche Pfadlogik wie `ConfigPath()` in `tools/a8dj-ctl.c:404`, inklusive `A8DJ_CONF` für Tests. Zustandswechsel kommen ins Log.
   - `Emit`: bei `gMidiInOff` verwerfen. Der Parser läuft weiter, damit sein Zustand beim Wiedereinschalten stimmt.
   - `DestReadProc`: bei `gMidiOutOff` Pakete verwerfen.
3. 🟢 **`tools/a8dj-ctl.c`**: `a8dj-ctl midi` zeigt den Zustand, `a8dj-ctl midi in|out on|off` schaltet. Schreiben über das vorhandene generische `WriteName(key, value)` (`"0"` = aus, `""` = Zeile entfernen = an). Usage-Text anpassen.
4. 🟢 **`app/Sources/ConfigFile.swift`**: `renderName` zu einem generischen `renderLine(key:value:preserving:)` verallgemeinern. `renderName`/`saveName` bleiben als dünne Wrapper. Dazu `midiOff(_ key:, in:)` und `saveMidi(_ key:, on:)`.
5. 🟢 **`app/Sources/SettingsWindow.swift`**, Tab Device: Überschrift „MIDI“ mit zwei Checkboxen, „MIDI In (device to apps)“ und „MIDI Out (apps to device)“. Werte werden beim Öffnen und in `refresh()` aus der Config geladen, bei Klick gespeichert. Fehlerdialog wie bei `saveName`. Hinweis: wirkt nach etwa 2 s, die Ports bleiben sichtbar.
6. 🟢 **Strings** in `app/Resources/{en,de,ja}.lproj/Localizable.strings`.
7. 🟢 **Docs**: `docs/app*.md` (3 Sprachen), `docs/cli.md`, `CHANGELOG.md` (0.3.1).

## 🟢 Hängende Noten beim Abschalten
Gleiches Vorgehen wie DAWs beim Wechsel des Ziels: gehaltene Noten mitschreiben und beim Abschalten gezielt beenden. Nur CC 123 reicht nicht, manche Geräte ignorieren ihn, und er beendet keine Noten, die nur noch das Sustain-Pedal hält. Note-Offs für alle Noten auf allen Kanälen (128 × 16, etwa 6 KB, rund 2 s über die MIDI-Leitung) kommen auch nicht in Frage.

- **Neue Datei `plugin/midi_notes.h`** (header-only wie `midi_queue.h`). Sie enthält einen Zustand pro Richtung:
  - eine Bitmap aus 16 Kanälen × 128 Noten (256 Bytes),
  - ein Sustain-Flag pro Kanal,
  - das zuletzt gesehene Statusbyte für Running Status.
  - `A8DJ_NotesTrack(state, bytes, n)`: wertet Note-On (Velocity > 0 = an, 0 = aus), Note-Off und CC 64 aus. Running Status wird berücksichtigt; System-/Realtime-Bytes werden übersprungen, SysEx-Inhalte ignoriert.
  - `A8DJ_NotesRelease(state, out, size)`: schreibt die Nachrichten zum Beenden und leert danach den Zustand. Reihenfolge:
    1. Note-Off (`8n kk 00`) für jede gemerkte Note,
    2. CC 64 = 0 auf Kanälen mit gedrücktem Pedal,
    3. CC 123 = 0 auf allen 16 Kanälen als Rückfallebene.
  - Höchstens 2048 × 3 + 16 × 3 + 16 × 3 Bytes, in der Praxis wenige Dutzend.
- **MIDI Out:** `DestReadProc` ruft `A8DJ_NotesTrack` für jedes Paket auf, das durchgelassen wird. Verworfene Pakete erreichen das Gerät nie, also wird für sie nichts mitgeschrieben. Beim Wechsel auf aus kommt das Ergebnis von `A8DJ_NotesRelease` in `gOutputQueue`, bevor `gMidiOutOff` gesetzt wird. Die Queue ist FIFO, die Hauptschleife leert sie also noch zum Gerät.
  - Thread-Sicherheit: `DestReadProc` läuft auf dem CoreMIDI-Thread, der Wechsel passiert in der Hauptschleife. Zugriff auf den Out-Zustand über einen kleinen `os_unfair_lock`.
- **MIDI In:** `Emit` (bekommt vom Parser vollständige Nachrichten) ruft `A8DJ_NotesTrack` auf. Beim Wechsel auf aus werden die Release-Bytes über `Emit` an die Apps geschickt, bevor `gMidiInOff` gesetzt wird. Das läuft alles in der Hauptschleife, kein Lock nötig.
- Einschalten schickt nichts. Während eine Richtung aus ist, wird nichts mitgeschrieben; beim Abschalten wurde der Zustand geleert.

## 🟢 MIDI Panic
Ein Button in den Settings (Tab Device, unter „MIDI“) und `a8dj-ctl panic`. Er schickt allen Geräten am MIDI-Ausgang das Signal zum Beenden, auch wenn MIDI Out gerade aus ist.

- **An der Sperre vorbei:** MIDI wird nicht kurz eingeschaltet. `gMidiOutOff` sperrt nur Pakete der Apps in `DestReadProc`. Die Panic-Bytes gehen direkt in `gOutputQueue`. So kommen keine App-Daten durch, und der 2-s-Takt spielt keine Rolle.
- **Inhalt**, ein Durchgang mit Running Status, pro Kanal n = 0…15:
  1. `8n` + 128 × `kk 00` (Note-Off für alle Noten),
  2. `Bn 40 00` (Sustain-Pedal los),
  3. `Bn 78 00` (All Sound Off),
  4. `Bn 79 00` (Reset All Controllers),
  5. `Bn 7B 00` (All Notes Off).
  - Etwa 4,2 KB, rund 1,3 s bei 31,25 kbit/s.
  - Kein zweiter Durchgang: verdoppelt nur die Dauer, ein Nutzen ist nicht erkennbar.
- **Nur Richtung Gerät:** Hängende Noten in der DAW behebt deren eigener Panic-Button.
- **Danach** wird der mitgeschriebene Out-Zustand aus `midi_notes.h` geleert.
- **Erzeugt** wird der Inhalt in `midi_notes.h` mit `A8DJ_NotesPanic(out, size)`, ohne Zustand.
- **Auslösen:** über ein Signal, nicht über die Config-Datei (einmaliges Ereignis, keine Einstellung).
  - App und `a8dj-ctl panic` rufen `launchctl kill SIGUSR1 gui/<uid>/de.hn-worx.a8dj.midid` auf.
  - `a8dj-midid` setzt im Signal-Handler nur ein `volatile sig_atomic_t`-Flag. Die Hauptschleife (wacht spätestens nach 500 ms per `poll` auf, besser sofort über `gWake`) legt dann die Bytes in die Queue. Unter dem Out-Lock wird der Zustand geleert.
  - Läuft der Agent nicht, meldet die App einen Fehler und `a8dj-ctl` gibt Exit-Code 1 zurück.
- **Offen:** ob der Button auch ins Menüleisten-Menü soll, dort wäre er im Notfall schneller erreichbar.

### 🟢 Geprüft: verkraftet das Gerät 4 KB am Stück?
Der Treiber schickt MIDI in `MIDI_WRITE`-Paketen von höchstens 250 Bytes (`A8DJ_UsbMidiSend`, `plugin/midi.h`). Wie groß der Puffer in der Firmware vor der MIDI-Leitung ist, ist unbekannt. Kommen die Bytes schneller über USB als über die MIDI-Leitung (etwa 3100 B/s), können welche verloren gehen.
- **Hardware-Test:**
  - Ein Kabel von MIDI Out nach MIDI In.
  - Panic auslösen und auf der In-Seite mitzählen, ob alle Bytes in der richtigen Reihenfolge ankommen (2048 Note-Off + 64 CCs). Dafür MIDI In auf an lassen und z. B. `a8dj-midid -v` bzw. `a8dj-ctl midiloop` nutzen.
  - Zusätzlich an einem echten Synth prüfen, dass gehaltene Noten verstummen.
- **Bremse (fest eingeplant, Messung unten):** Die Hauptschleife von `a8dj-midid` leert `gOutputQueue` höchstens mit 48 Bytes pro 40 ms (≈ 1,2 KB/s, einstellbar über `midi_out_rate`, siehe unten) in die FIFO zum Treiber, statt alles auf einmal. Das gilt für den gesamten Ausgabeweg, also Panic, Release und App-Daten wie SysEx-Dumps. Die Panic-Bytes laufen ohnehin durch dieselbe Queue. Mit `ponytail:`-Kommentar, wo die Grenze liegt: gemessen an einem Gerät, das Gerät gibt mit ~1,3 KB/s aus.
- Dasselbe gilt im kleineren Maß für das Release beim Abschalten, im ungünstigsten Fall ebenfalls etwa 6 KB.

#### Messstand 2026-12-04 (Loopback-Kabel, 0.3.1, ohne Audio)
Testprogramm `burst` (Scratchpad, nicht im Repo): schickt den Panic-Inhalt über `a8dj-midid` und vergleicht auf MIDI In Nachricht für Nachricht.
- **1 Durchgang (4,3 KB) in einem Paket:** meist PASS, aber 2 von 7 Läufen FAIL. **3 Durchgänge (12,9 KB):** sporadisch FAIL, etwa jeder zweite Lauf.
- **Verlust:** immer eine Lücke von etwa 100 Bytes am Stück, an wechselnder Stelle.
- **Treiber verwirft nichts:** `midiOut` steigt um alle gesendeten Bytes, `midiIn` um etwa 100 weniger, `midiLost` = 0. Die Bytes gehen also im Gerät verloren (Ausgabe oder Empfang, mit dem Loopback nicht trennbar).
- **Gerät bremst selbst:** 12,9 KB brauchen immer etwa 9,8 s, also rund 1,3 KB/s statt 3,1 KB/s Leitungsrate. Der synchrone `WritePipeTO` blockiert offenbar, bis das Gerät wieder annimmt. Der ursprüngliche Planwert für die Bremse (96 Bytes pro 30 ms ≈ 3,2 KB/s) lag über der Geräterate und wurde am 2026-12-04 auf 48 Bytes pro 40 ms geändert.
- `midiSendFails` steigt bei jedem Lauf, zählt aber jeden Wiederholversuch. Der letzte Fehler ist `-2` „EP1-Reader nicht gestellt“, kein Timeout des Geräts.
- Der Treiber wartet nach `MIDI_WRITE` nicht auf das ACK des Geräts (`midiAcks` wird nur gezählt). Ob das ACK die eigentliche Flusskontrolle ist, ist offen.
- **Gedrosselt unter der Geräterate:** 12/12 PASS (je 3 Läufe à 12,9 KB bei 600, 800, 1000 und 1200 B/s, Pakete à ~48 Bytes, nur ganze Nachrichten). Verlust gibt es also nur, wenn sich im Gerät ein Rückstau bildet. Die Rate selbst und das gleichzeitige Echo auf MIDI In sind dafür nicht die Ursache. Eine Bremse auf ~1,2 KB/s würde den Verlust nach diesem Stand beheben. 1200 B/s liegt knapp unter den ~1,3 KB/s des Geräts, die Reserve ist klein.

#### Einschätzung Praxis
- Normales Spielen, Controller und Clock liegen weit unter 1,3 KB/s und sind nicht betroffen.
- Betroffen sind große Bursts: Panic und Release (4–6 KB) nur gelegentlich und mit kleinem Schaden, weil CC 120/123 pro Kanal zusätzlich drin sind. **SysEx-Dumps** sind der eigentliche Anwendungsfall, dort macht eine Lücke den Dump unbrauchbar.
- Der Loopback ist die doppelte Last (Senden und Echo gleichzeitig). Ein Synth am MIDI Out, bei dem MIDI In nichts empfängt, sieht den Verlust vielleicht gar nicht.
- **Panic blockiert das nicht**, Panic kann wie geplant gebaut werden.

### 🟡 Später: Burst-Verlust eingrenzen mit 2 MIDI-Interfaces
Niedrige Priorität, wird erst wichtig, wenn jemand SysEx-Probleme meldet. Ein fremdes Class-Compliant-Interface (z. B. einfaches USB-MIDI-Kabel) vorher allein per Loopback prüfen, dass es selbst verlustfrei ist. `burst` braucht dafür wählbare Ports statt der festen IDs von `a8dj-midid`.

| Aufbau | misst |
|---|---|
| A8DJ Out → fremdes In | nur die Ausgabe des A8DJ |
| fremdes Out → A8DJ In | nur den Empfang des A8DJ |
| beide gleichzeitig | Last in beide Richtungen, mit Referenz |

- **Verlust nur bei A8DJ Out:** Ausgabepuffer im Gerät läuft über. Lösung: Bremse im Treiber oder in `a8dj-midid` unter ~1,3 KB/s.
- **Verlust nur bei A8DJ In:** Empfang leidet, wenn gleichzeitig gesendet wird. Lösung eher auf EP1 im Treiber (Reader, auf ACK warten).
- **Kein Verlust bei nur einer Richtung:** liegt an der Kombination, in der Praxis selten.
- Die gedrosselte Messung (12/12 PASS mit Echo) spricht schon für die Ausgabe-Seite. Dieser Test wäre nur noch die Bestätigung.
- Danach entscheiden, ob der Standardwert der Bremse angepasst wird.

## 🟢 Bremse einstellbar (`midi_out_rate`)
- **Config-Schlüssel** `midi_out_rate=<Bytes/s>` in `audio8dj.conf`, im selben Stil wie `midi_in`/`midi_out`.
  - Fehlt die Zeile, gilt der Standard 1200.
  - `0` = Bremse aus.
  - **Erlaubt:** `0` oder 600–3000. Die Grenze gilt für alle Ausgaben.
    - Untergrenze 600: Darunter könnten sich dichte Automation oder Aftertouch stauen und hörbar zu spät kommen. Panic würde zu lange dauern, und die Queue könnte volllaufen. Einen Tippfehler wie `12` statt `1200` fängt die Grenze auch ab.
    - Obergrenze 3000: Darüber liegt der Wert über der Leitungsrate und ist sinnlos.
- **Ziel: keine Einschränkung in der Praxis** für Spielen, DAW-Automation, DAW-Panic und SysEx-Dumps. Mit Standardwert und 64 Bytes Guthaben gibt es keine zusätzliche Latenz. Bursts sind nur ~8 % langsamer als das, was das Gerät ohnehin schafft.
- **Queue auf 1 MiB:** `A8DJ_MIDI_QUEUE_CAPACITY` in `plugin/midi_queue.h` von 128 KiB auf 1 MiB.
  - Viele Apps schicken einen SysEx-Dump in einem Rutsch, die Queue muss ihn dann ganz fassen. Ist sie voll, verwirft `DestReadProc` Pakete. Das ist schon heute so, weil das Gerät per NAK auf ~1,3 KB/s bremst, und hat mit der Bremse nichts zu tun.
  - 1 MiB deckt Patch-Bänke (einige KB bis ~100 KB) sicher ab. Mit `ponytail:`-Kommentar: Sample-Dumps im MB-Bereich bräuchten mehr.
  - `tests/midi_transport_test.c` prüft die Kapazität über das Makro und braucht keine Anpassung. Beide Instanzen sind `static` (Test und `gOutputQueue`), 1 MiB liegt also nicht auf dem Stack.
- **DAW-Panic** (z. B. Logic, Traktor) läuft über `DestReadProc` → `gOutputQueue` → Bremse und kommt damit vollständig an (~6 KB ohne Running Status, ~5 s). Ist MIDI Out aus, sperrt `gMidiOutOff` sie wie alle App-Daten. Dann bleibt unsere eigene Panic, die an der Sperre vorbeigeht.
- **`tools/a8dj-midid.c`:** Der Wert wird im bestehenden 2-s-Takt zusammen mit `midi_in`/`midi_out` gelesen. Die Hauptschleife gibt pro Durchgang höchstens so viele Bytes an die FIFO, wie die Rate seit dem letzten Schreiben erlaubt (Zeitstempel per `mach_absolute_time`). Wartet noch etwas, verkürzt sie den `poll`-Timeout entsprechend.
  - **Keine zusätzliche Latenz im normalen Spiel:** Das Guthaben wächst in Pausen mit, ist aber auf 64 Bytes begrenzt. Einzelne Noten, Akkorde und Clock gehen also sofort raus. Erst bei längeren Bursts (Panic, Release, SysEx) greift die Rate. Ohne Begrenzung würde nach einer Pause ein beliebig großer Burst ungebremst durchgehen. Ohne Guthaben müsste jede Note auf den nächsten Takt warten.
  - Die Bremse gilt für **alle** Ausgaben durch `gOutputQueue`, nicht nur für Panic. Ein ungültiger Wert kommt ins Log, dann gilt der Standard.
- **`tools/a8dj-ctl.c`:** `a8dj-ctl midirate` zeigt den Wert, `a8dj-ctl midirate <n>` setzt ihn, `a8dj-ctl midirate default` entfernt die Zeile. Ein Wert außerhalb des Bereichs gibt Exit-Code 2 mit Fehlermeldung. Schreiben über `WriteName`.
- **Keine Einstellung in der App.** Ohne Messung kann niemand einen sinnvollen Wert wählen.
- **Docs:** `docs/cli.md` und `docs/troubleshooting.md` mit dem Hinweis „SysEx-Dump unvollständig? `a8dj-ctl midiburst` laufen lassen, `midirate` senken.“

## 🟢 Burst-Messung `a8dj-ctl midiburst`
- **`tools/a8dj-ctl.c`:** neuer Befehl `midiburst [Durchgänge]`, Standard 1, neben `midiloop` und mit denselben Ports (`FindEndpoint`).
  - Erzeugt den Panic-Inhalt, am besten mit `A8DJ_NotesPanic` aus `midi_notes.h`, damit nicht zwei Varianten existieren.
  - Schickt ihn in **einem** Paket. Die Bremse in `a8dj-midid` wird also mitgetestet, der Befehl drosselt nicht selbst.
  - Vergleicht auf MIDI In Nachricht für Nachricht (Running Status auflösen) und wartet, bis 1 s lang nichts mehr kommt.
  - Ausgabe: `midiburst: 2112/2112 messages, 3.6 s` bzw. die erste Abweichung. Exit-Code 0 bei PASS, sonst 1.
  - Vorlage ist das Scratchpad-Programm `burst.c` dieser Sitzung (nicht im Repo).
- **`tools/a8dj-selftest.sh`:** ein fester Check nach `midi_check` ohne Audio, also nicht optional, weil das MIDI-Kabel für `make hwtest` sowieso gesteckt ist. Dauert bei 1200 B/s etwa 4 s. PASS/FAIL wie die übrigen Checks. `tests/selftest_test.sh` um PASS- und FAIL-Ausgabe von `midiburst` erweitern.
- **Nicht** in den Benchmark und nicht in `a8dj-loopback`, das sind Audio-Werkzeuge. Keine automatische Ratensuche.
- **`docs/hardware-test*.md`** (de/en): Schritt „`a8dj-ctl midiburst` → PASS“ nach Schritt 6 ergänzen.

## Verifikation
- `tests/device_name_test.c`: Asserts für `A8DJ_ConfFlagOff` (fehlt, `0`, `1`, Kommentar, letzte Zeile gewinnt).
- `tests/config_file_test.swift`: `renderLine` und `midiOff`, andere Zeilen bleiben erhalten.
- `tests/ctl_name_test.sh` um `a8dj-ctl midi out off/on` mit `A8DJ_CONF` auf eine Temp-Datei erweitern.
- **Neuer Test `tests/midi_notes_test.c`** (in `tests/Makefile` eintragen), mit Asserts für:
  - Note-On/Off,
  - Velocity 0 als Note-Off,
  - Running Status,
  - gehaltenes Sustain-Pedal,
  - Realtime-Byte mitten in einer Nachricht,
  - die Release-Reihenfolge und -Länge,
  - dass ein zweites Release nur noch CC 123 liefert,
  - Länge und Aufbau von `A8DJ_NotesPanic` (Running Status, Reihenfolge der CCs).
- `tests/ctl_name_test.sh` bzw. ein eigener Test: `a8dj-ctl panic` ohne laufenden Agenten liefert Exit-Code 1.
- `tests/ctl_name_test.sh`: `a8dj-ctl midirate 1200` / `default` / ungültige Werte (Exit-Code 2), andere Zeilen bleiben erhalten.
- Hardware, DAW-Panic: Loopback-Kabel, MIDI In und Out an. In Logic bzw. Traktor die Panic auslösen. Das Δ von `midiIn` muss gleich dem Δ von `midiOut` sein (`a8dj-ctl status` vorher und nachher).
- Hardware: `a8dj-ctl midiburst 3` mit Standardrate 3× PASS. Mit `midirate 0` ist sporadisch FAIL wie am 2026-12-04 zu erwarten, das ist die Gegenprobe.
- `make test` (bzw. `tests/Makefile`) und den Build über `scripts/build.sh` / `build-app.sh` laufen lassen.
- Hardware-Test durch den User nach der Installation: `a8dj-ctl midiloop` mit In/Out an und aus. In Traktor bleiben die Ports sichtbar.
- Commit auf `hn/0.3.1` erst nach Freigabe, kein Push ohne Rückfrage.
