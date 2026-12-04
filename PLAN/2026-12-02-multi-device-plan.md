# Plan: Mehrere Audio 8 DJ gleichzeitig

🟡 Stand: 2026-12-02, Branch `main` (0.3.0). Entscheidungen getroffen, nichts umgesetzt. Umsetzung per TDD wie bei den bisherigen Plänen (erst roter Test, dann Fix, dann `make test`, `bash tests/sanitize.sh`, `make release`), ein Commit pro Schritt.

## Ziel

- Mehrere angeschlossene Audio 8 DJ erscheinen gleichzeitig als **je ein eigenes CoreAudio-Gerät** mit je 8 Ein- und 8 Ausgängen, eigenen Input-Controls (Mode, Ground Lift, Lock) und eigenen MIDI-Ports.
- Jedes Gerät lässt sich unabhängig starten, stoppen, ab- und anstecken, ohne die anderen zu stören.
- Zuordnung immer über die Seriennummer (gibt es schon: `A8DJ_Stats.serial`, `name.<serial>=`), nie über die Reihenfolge des Ansteckens.

## Nicht-Ziele

- **Kein gemeinsamer Takt, kein eingebautes Aggregat.** Jedes Gerät hat seine eigene Clock. Wer 16 Kanäle in einer DAW braucht, baut in Audio-MIDI-Setup ein Aggregate Device mit Drift-Korrektur. Das macht macOS besser als wir.
- Keine Latenz-Einstellungen pro Gerät. `preset=`, `uframes=` usw. gelten weiter für alle. Erst einbauen, wenn jemand zwei Geräte mit verschiedenen Profilen fahren muss.
- Keine beliebige Anzahl: feste Obergrenze `A8DJ_MAX_DEVICES` (Vorschlag 4).

## Entscheidungen

| # | Frage | Entscheidung |
|---|-------|--------------|
| 1 | CoreAudio-UID | `hnAudio8DJ:<serial>`. Nicht der Gerätename: Der ist änderbar (ein Umbenennen würde die DAW-Zuordnung brechen), nicht eindeutig (zwei neue Geräte heißen beide „hn Audio 8 DJ“) und freier Text. Nicht der Slot (`:0`, `:1`): Nach dem Umstecken wären Geräte vertauscht. Die UID hält die Zuordnung, der Name ist nur die Anzeige. Preis: DAWs müssen das Gerät **einmalig** neu wählen. Gerät ohne lesbare Seriennummer behält `hnAudio8DJ:0`. |
| 2 | Obergrenze | 4 (`A8DJ_MAX_DEVICES`). Statische Arrays, kein dynamisches Allokieren im Treiber. |
| 3 | MIDI im ersten Wurf | Ja, als eigene Phase 5 nach Audio und Controls, damit Audio früher testbar ist. |
| 4 | Hardware zum Testen | Ein zweites Gerät gibt es noch nicht. Phase 1 (Refactor, N = 1) wird auf der Hardware geprüft. Ab Phase 2 nur mit Fake-Geräten in den Tests; die Hardware-Prüfung mit zwei Geräten (Schritt 15, Schritt 24) bleibt offen, bis eins da ist. |

## Was sich ändert, Überblick

| Teil | Heute | Danach |
|------|-------|--------|
| `usb_engine.c` | ein globales `static struct g` plus ~20 lose Statics, `FindDevice` nimmt das erste Gerät | `A8DJ_Engine` als Instanz, ein Array von Engines, Gerät wird per Registry-ID geöffnet |
| `device_link_inc.h` | Control-State, Debounce, History global | Teil der Engine-Instanz |
| `Audio8DJ.c` | feste Object-IDs 3/4/5, ein `gDevicePresent`, ein Client-Set | pro Slot eigene IDs, Clients, IO-Zähler, Zeitstempel, Name |
| `midi.c` / FIFOs | `/tmp/a8dj-midi-tohost` / `-todev` | ein FIFO-Paar pro Seriennummer |
| `a8dj-midid` | ein Port-Paar, feste UniqueIDs | ein Port-Paar pro Gerät, kommen und gehen dynamisch |
| State-Datei | eine Zeile `mode=… lock=…` | eine Zeile pro Seriennummer |
| Status / Log | `/tmp/a8dj-status.txt`, `/tmp/a8dj-events.log` | Status mit Abschnitt pro Gerät, Log-Zeilen mit Seriennummer |
| `a8dj-ctl` & Tools | sucht `hnAudio8DJ:0` | `list`, Option `-d <serial\|name\|index>` |
| App | ein `DriverClient`, ein Gerät | Geräteliste, Auswahl im Settings-Fenster, Untermenü pro Gerät |

## Schritte

### 🟡 Phase 1: Engine als Instanz (Verhalten unverändert, N = 1)

Der größte und riskanteste Schritt, deshalb allein und ohne neue Funktion.

1. **Engine-Struct** (`plugin/usb_engine.c`, `plugin/device_link_inc.h`):
   - Das anonyme `static struct { … } g` wird zu `struct A8DJ_Engine`. Dazu wandern alle Statics, die zu einem Gerät gehören: `gSerial`, `gForeign`, `gCtlHistory*`, `gLastPollSent`, `gDeb*`, `gSec*`, die Audio-Ringe, die MIDI-Ringe, `nextPrepare` aus `A8DJ_UsbPollDevice`.
   - Global bleiben: Latenz-Config (`gUframes`, `gNbuf`, `gInMarginUs` …, `gConfigStamp`), `gStatusFileMutex`, Konstanten.
   - `g.` wird zu `e->` (mechanisch, rund 500 Stellen). Callbacks (`XferComplete`, `MidiRxComplete`, Run-Loop-Timer) bekommen die Engine über `refcon` bzw. `info`, nicht über eine globale Variable.
   - Öffentliche API in `usb_engine.h`: jede Funktion bekommt `A8DJ_Engine *e` als ersten Parameter. Übergangsweise eine einzige globale Instanz in `Audio8DJ.c`.
   - Test: alle bestehenden Tests (`usb_lifecycle_test.c`, `lifecycle_test.c`, `control_test.c`, `midi_transport_test.c`) laufen unverändert grün, nur auf die neue Signatur angepasst. Danach Hardware-Test nach `docs/hardware-test.md`, Latenz und Resyncs wie vorher.

### 🟡 Phase 2: Mehrere Geräte im USB-Teil

2. **Erkennung** (`plugin/usb_engine.c`): `ReadyDeviceID` wird zu `A8DJ_UsbScan(A8DJ_Found out[], int max, int *needsFirmware)` und liefert alle bereiten Geräte mit Registry-ID und Seriennummer. `ScanForeignClients` und `ReadSerial` schreiben in den passenden Eintrag statt in globale Puffer.
   Test: Fake-Registry mit zwei bereiten Geräten und einem auf EEPROM-Image liefert zwei Einträge und `needsFirmware = 1`.
3. **Öffnen per Registry-ID**: `FindDevice` sucht nicht mehr „das erste“, sondern per `IORegistryEntryIDMatching(e->presentID)`. Sonst greift die zweite Engine das Gerät der ersten.
   Test: zwei Fake-Geräte, Engine B öffnet nie das Gerät von Engine A.
4. **Firmware-Upload für alle**: `PrepThread` lädt in einer Schleife jedes Gerät mit bcdDevice `0x000E`, nicht nur das erste. Läuft weiter global (ein Thread), weil der Upload selten ist.
   Test: zwei Geräte auf EEPROM-Image, beide bekommen den Upload.
5. **Config-Reload**: `A8DJ_UsbReloadConfig` darf nur laden, wenn **keine** Engine streamt (heute: keine Session). Sonst passt die gemeldete Latenz eines laufenden Geräts nicht mehr zur Engine.
   Test: Engine A streamt, Datei ändert sich, kein Reload; nach Stop von A kommt der Reload.

### 🟡 Phase 3: Mehrere Geräte in CoreAudio

6. **Slots** (`plugin/Audio8DJ.c`): `struct Slot` mit `engine`, `registryID`, `present`, `clients`, `ioRunningCount`, `sampleRate`, `streamInputActive/OutputActive`, Zeitstempel-Anker, `name`, `controlGenSeen`. Array `gSlots[A8DJ_MAX_DEVICES]`, weiter unter `gIOMutex`.
7. **Object-IDs**: Slot `i` bekommt Device `3 + 3i`, Input-Stream `4 + 3i`, Output-Stream `5 + 3i`. Slot 0 behält damit 3/4/5. Ein Helfer `SlotForObject(id, &kind)` ersetzt alle Vergleiche mit `kObjectID_Device` / `kObjectID_Stream_*` (rund 30 Stellen). `kObjectID_Box` entfällt, weil ungenutzt.
8. **UID und Name**: `kAudioDevicePropertyDeviceUID` liefert `hnAudio8DJ:<serial>` (Entscheidung 1). `TranslateUIDToDevice` prüft alle Slots. Der Name kommt pro Slot aus `A8DJ_ResolveName` mit der Seriennummer des Slots. Haben zwei Geräte denselben Namen, hängt der Treiber ` 2`, ` 3` an, damit DAWs sie unterscheiden.
9. **Presence-Worker**: pro Tick `A8DJ_UsbScan`, dann Abgleich per Registry-ID mit den Slots. Ein verschwundenes Gerät wird wie heute zurückgezogen und erst im nächsten Tick neu vergeben, das gilt jetzt pro Slot. Ein neues Gerät nimmt den ersten freien Slot. `DeviceList` / `OwnedObjects` liefern alle anwesenden Slots, `NotifyPresence` meldet die Änderung einmal für alle.
10. **IO-Pfad**: `StartIO`, `StopIO`, `GetZeroTimeStamp`, `DoIOOperation` usw. holen den Slot über die Device-ID und rufen dessen Engine. Kein gemeinsamer Zustand im Echtzeitpfad, jede Engine hat ihren eigenen RT-Thread.
11. **Properties `hnCT` / `hnST`**: hängen schon am Device-Objekt, also automatisch pro Gerät. `hnST` bekommt zusätzlich `slot`.
    Tests (`tests/lifecycle_test.c`): zwei Fake-Geräte erscheinen als zwei Devices mit unterschiedlichen IDs und UIDs; Abziehen von A lässt B samt laufendem IO unberührt; A wieder anstecken gibt A seine alte UID; `TranslateUIDToDevice` findet beide; Doppelname bekommt Suffix.

### 🟡 Phase 4: Dateien pro Gerät

12. **State-Datei** (`A8DJ_STATE_PATH`): Format `SN-KT9FS65MTQ mode=2 liftVinyl=0 …`, eine Zeile pro Seriennummer. Eine alte Zeile ohne Seriennummer gilt als Default für Geräte ohne eigene Zeile. Geschrieben wird atomar über temporäre Datei und `rename`, weil jetzt mehrere Engines schreiben (unter einem gemeinsamen Mutex).
    Test (`tests/control_test.c`): Parsen mit zwei Seriennummern, alte Zeile als Fallback, Schreiben einer Seriennummer lässt die andere stehen.
13. **Status und Log**: `/tmp/a8dj-status.txt` bekommt einen Abschnitt `[SN-…]` pro Gerät. Jede Zeile in `/tmp/a8dj-events.log` beginnt mit der Seriennummer. Eine Datei, weil die App „Event-Log öffnen“ sonst mehrere Dateien bräuchte.

### 🟡 Phase 5: MIDI

14. **FIFOs** (`plugin/midi.c`, `tools/a8dj-midid.c`): `/tmp/a8dj-midi-tohost-<serial>` und `-todev-<serial>`. `midi.c` behält **einen** Thread, der per `poll` über alle FIFOs der anwesenden Geräte geht. Die Seriennummer im Pfad wird vorher auf `[A-Za-z0-9-]` geprüft, weil sie vom Gerät kommt.
    Test (`tests/midi_transport_test.c`): zwei Geräte, Bytes landen nur im FIFO des richtigen Geräts; Seriennummer mit `/` wird abgelehnt.
15. **Agent** (`tools/a8dj-midid.c`): liest die CoreAudio-Geräteliste, filtert nach UID-Präfix `hnAudio8DJ:`, legt pro Gerät „<Name> MIDI In/Out“ an und entfernt die Ports, wenn das Gerät verschwindet. UniqueID pro Gerät aus einem Hash der Seriennummer; das Gerät in Slot 0 könnte die alten festen IDs aus `midi_ports.h` behalten, damit bestehende Mappings in Traktor & Co. halten.
    Prüfung: auf der Hardware mit zwei Geräten.

### 🟡 Phase 6: CLI (`tools/a8dj-ctl.c`, `a8dj-audio.c`, `a8dj-loopback.c`)

16. `FindDevice` wird zu `FindDevices`, gleiche Logik wie im Agent (UID-Präfix).
17. Neuer Befehl `a8dj-ctl list`: Index, Seriennummer, Name, verbunden/streamt.
18. Globale Option `-d <serial|name|index>` für alle Befehle. Ohne `-d`: genau ein Gerät, dann dieses; mehrere, dann bei `set`/`name`/`midiloop` Fehler mit der Liste, bei `status`/`get` Ausgabe für alle.
19. `a8dj-ctl name` setzt weiter `name.<serial>=`, nur jetzt für das mit `-d` gewählte Gerät. `midiloop` und `make hwtest` nutzen die UniqueID des gewählten Geräts.
    Test: `tests/ctl_name_test.sh` und `tests/selftest_test.sh` um zwei Fake-Geräte bzw. die Argumentprüfung von `-d` erweitern.

### 🟡 Phase 7: App

20. **DriverClient** (`app/Sources/DriverClient.swift`): liefert `[DeviceInfo]` (Object-ID, Seriennummer, Name) statt einer festen ID; hört auf `kAudioHardwarePropertyDevices`. `control(serial)`, `status(serial)`, `setControl(_:serial)`.
21. **Menüleiste** (`StatusMenu.swift`): bei einem Gerät wie heute; bei mehreren ein Untermenü pro Gerät mit Mode-Auswahl und Status.
22. **Settings** (`SettingsWindow.swift`): oben ein Popup zur Geräteauswahl; Controls, Name und Status beziehen sich auf das gewählte Gerät. Latenz-Einstellungen bleiben global und stehen sichtbar unter „Alle Geräte“.
    Tests: `tests/driver_client_test.swift` mit zwei Geräten; `config_file_test.swift` deckt `name.<serial>=` schon ab.

### 🟡 Phase 8: Doku und Hardware-Test

23. README (en, de, ja), `docs/cli.md`, `docs/app.md`, `docs/troubleshooting.md`: mehrere Geräte, `-d`, Aggregate Device für gemeinsamen Takt, einmaliges Neuwählen in der DAW wegen der neuen UID, CHANGELOG-Eintrag als Breaking Change.
24. `docs/hardware-test.md` um zwei Geräte erweitern: beide parallel 5 Minuten streamen (Resyncs, Clock-Fehler pro Gerät), eines im Betrieb abziehen, Aggregate Device in Logic.

## Risiken

- **Phase 1 ist ein großer mechanischer Umbau** von `usb_engine.c` (3179 Zeilen). Ohne Verhaltensänderung und mit Hardware-Test vor Phase 2, sonst sucht man Regressionen und neue Fehler gleichzeitig.
- **USB-Last**: zwei isochrone Streams am selben Controller oder Hub. Bandbreite sollte bei High-Speed reichen, ob die Resync-Rate steigt, zeigt erst die Messung. Unsicher, mittlere Wahrscheinlichkeit für Probleme an Hubs.
- **CPU in coreaudiod**: zwei RT-Threads statt einem. Bei `preset=fast` eventuell knapp.
- **Fremde Clients** (Chrome, UA Connect) stören dann potenziell beide Geräte; die Warnung muss pro Gerät kommen.
- **UID-Wechsel** bricht gespeicherte DAW-Projekte einmalig (Entscheidung 1).
