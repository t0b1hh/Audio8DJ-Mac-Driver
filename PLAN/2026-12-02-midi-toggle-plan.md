# MIDI In / MIDI Out einzeln abschaltbar, MIDI Panic (Settings + a8dj-ctl)

Status: 🟡 geplant, nicht begonnen.

## Context
Der User möchte MIDI-Eingabe und -Ausgabe getrennt sperren können. Die Ports „<Name> MIDI In/Out“ sollen dabei in Traktor/DAW sichtbar bleiben (Mappings und Routing bleiben erhalten), es fließen nur keine Daten mehr. Schaltbar in der Settings-App und per `a8dj-ctl`.

## Ansatz
Das Sperren passiert nur in `a8dj-midid`; Treiber und USB bleiben unverändert. Gespeichert wird in `audio8dj.conf` (der Treiber ignoriert unbekannte Schlüssel, siehe `ApplyKey` in `plugin/usb_engine.c:2710`).

- `midi_in=0`: Daten vom Gerät erreichen die Apps nicht mehr.
- `midi_out=0`: Daten der Apps erreichen das Gerät nicht mehr.
- Fehlt die Zeile, ist der Kanal an. Einschalten entfernt die Zeile, so wie ein leerer Name die Namenszeile entfernt.
- Gilt global, nicht pro Gerät. Pro Seriennummer erst mit dem Multi-Device-Plan.

## Änderungen
1. 🟡 **`plugin/device_name_inc.h`**: neue Funktion `A8DJ_ConfFlagOff(text, key)`. Sie nutzt `A8DJ_NameSplit` (letzte Zeile gewinnt, Kommentare werden ignoriert) und liefert 1, wenn der Wert `0` ist. Den Dateikopf um die Zeilen `midi_in`/`midi_out` ergänzen.
2. 🟡 **`tools/a8dj-midid.c`**:
   - Neue Flags `atomic_int gMidiInOff, gMidiOutOff`.
   - Im bestehenden 2-s-Takt (`NAME_CHECK_SECONDS`, neben `SyncPortNames`) die Config-Datei lesen und die Flags setzen. Gleiche Pfadlogik wie `ConfigPath()` in `tools/a8dj-ctl.c:404`, inklusive `A8DJ_CONF` für Tests. Zustandswechsel kommen ins Log.
   - `Emit`: bei `gMidiInOff` verwerfen. Der Parser läuft weiter, damit sein Zustand beim Wiedereinschalten stimmt.
   - `DestReadProc`: bei `gMidiOutOff` Pakete verwerfen.
3. 🟡 **`tools/a8dj-ctl.c`**: `a8dj-ctl midi` zeigt den Zustand, `a8dj-ctl midi in|out on|off` schaltet. Schreiben über das vorhandene generische `WriteName(key, value)` (`"0"` = aus, `""` = Zeile entfernen = an). Usage-Text anpassen.
4. 🟡 **`app/Sources/ConfigFile.swift`**: `renderName` zu einem generischen `renderLine(key:value:preserving:)` verallgemeinern. `renderName`/`saveName` bleiben als dünne Wrapper. Dazu `midiOff(_ key:, in:)` und `saveMidi(_ key:, on:)`.
5. 🟡 **`app/Sources/SettingsWindow.swift`**, Tab Device: Überschrift „MIDI“ mit zwei Checkboxen, „MIDI In (device to apps)“ und „MIDI Out (apps to device)“. Werte werden beim Öffnen und in `refresh()` aus der Config geladen, bei Klick gespeichert. Fehlerdialog wie bei `saveName`. Hinweis: wirkt nach etwa 2 s, die Ports bleiben sichtbar.
6. 🟡 **Strings** in `app/Resources/{en,de,ja}.lproj/Localizable.strings`.
7. 🟡 **Docs**: `docs/app*.md` (3 Sprachen), `docs/cli.md`, `CHANGELOG.md` (0.3.1).

## 🟡 Hängende Noten beim Abschalten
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

## 🟡 MIDI Panic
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

### 🟡 Zu prüfen: verkraftet das Gerät 4 KB am Stück?
Der Treiber schickt MIDI in `MIDI_WRITE`-Paketen von höchstens 250 Bytes (`A8DJ_UsbMidiSend`, `plugin/midi.h`). Wie groß der Puffer in der Firmware vor der MIDI-Leitung ist, ist unbekannt. Kommen die Bytes schneller über USB als über die MIDI-Leitung (etwa 3100 B/s), können welche verloren gehen.
- **Hardware-Test:**
  - Ein Kabel von MIDI Out nach MIDI In.
  - Panic auslösen und auf der In-Seite mitzählen, ob alle Bytes in der richtigen Reihenfolge ankommen (2048 Note-Off + 64 CCs). Dafür MIDI In auf an lassen und z. B. `a8dj-midid -v` bzw. `a8dj-ctl midiloop` nutzen.
  - Zusätzlich an einem echten Synth prüfen, dass gehaltene Noten verstummen.
- **Falls Bytes fehlen:** das Senden in `a8dj-midid` bremsen. Also z. B. 96 Bytes pro 30 ms, ungefähr die Leitungsrate, statt alles auf einmal in die Queue. Mit `ponytail:`-Kommentar, wo die Grenze liegt.
- Dasselbe gilt im kleineren Maß für das Release beim Abschalten, im ungünstigsten Fall ebenfalls etwa 6 KB.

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
- `make test` (bzw. `tests/Makefile`) und den Build über `scripts/build.sh` / `build-app.sh` laufen lassen.
- Hardware-Test durch den User nach der Installation: `a8dj-ctl midiloop` mit In/Out an und aus. In Traktor bleiben die Ports sichtbar.
- Commit auf `hn/0.3.1` erst nach Freigabe, kein Push ohne Rückfrage.
