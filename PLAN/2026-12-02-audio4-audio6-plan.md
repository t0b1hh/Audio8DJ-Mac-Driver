# Plan: Audio 4 DJ, Traktor Audio 6 / 10 und Komplete Audio 6 MK1

🟡 Stand: 2026-12-02, Branch `main` (0.3.0). Entwurf, nichts umgesetzt. Baut auf `2026-12-02-multi-device-plan.md` auf: gemischte Geräte laufen parallel, also zum Beispiel ein Audio 8 DJ und ein Audio 4 DJ gleichzeitig. Umsetzung per TDD wie bei den anderen Plänen, ein Commit pro Schritt.

**Es gibt kein Testgerät.** Beide Modelle werden nur nach den Linux-Quellen gebaut und mit Fake-Geräten getestet. Bis jemand mit echter Hardware testet, gilt die Unterstützung als „experimentell, ungetestet“ und steht auch so in README und App.

## Ziel

- Ein Audio 4 DJ erscheint als eigenes CoreAudio-Gerät mit seiner Kanalzahl, MIDI-Ports (falls das Gerät welche meldet) und der Umschaltung des Eingangsmodus.
- Traktor Audio 6, Traktor Audio 10 und Komplete Audio 6 MK1 werden in den class-compliant Modus geschaltet, danach übernimmt der Audiotreiber von macOS. Beim Traktor Audio 6 / 10 lassen sich die Phono- und Direct-Thru-Schalter über CLI und App setzen (Audio 6: Kanäle A/B, Audio 10: A–D). Der Komplete Audio 6 MK1 hat laut Linux keine solchen Schalter, bei ihm entfällt das.
- Audio 8 DJ verhält sich genau wie vorher.

## Nicht-Ziele

- Audio 2 DJ und Traktor Audio 2 MK1. Sie wären über caiaq machbar, aber ohne Testgerät noch mehr Blindflug. Erst einbauen, wenn jemand eins hat.
- Geräte, die ohnehin class-compliant sind (Traktor Audio 2 MK2, Komplete Audio 6 MK2): Für sie gibt es nichts zu tun.
- Kein eigener Audiotreiber für die Geräte der 2. Generation.

## Namen und Geräte

Die Namen werden oft vermischt. Maßgeblich ist die USB-Produkt-ID (Systeminformationen → USB → Produkt-ID). Stand nach Produktwissen und Linux-Quellen (Linux kennt pro Modell nur eine ID); ziemlich sicher, aber nicht an Geräten geprüft.

| Name, wie er kursiert | Tatsächliches Gerät | Produkt-ID | Generation |
|---|---|---|---|
| Audio 4 DJ / „Audio 4“ | dasselbe Gerät, offiziell **Audio 4 DJ** | `0839` | 1. Gen., caiaq, wie Audio 8 DJ |
| Audio 8 DJ | **Audio 8 DJ** | `1978` | 1. Gen., caiaq |
| „Audio 6 DJ“ / Audio 6 | gibt es so nicht; gemeint ist **Traktor Audio 6** | `1010` → `1011` | 2. Gen., XMOS |
| Traktor Audio 10 | **Traktor Audio 10** | `1020` → `1021` | 2. Gen., XMOS |
| Komplete Audio 6 | **anderes** Gerät (Studio-Interface). MK1 braucht denselben Umschalt-Befehl, MK2 ist von Haus aus class-compliant | MK1 `1000` → `1001` (Ziel-ID nicht geprüft) | 2. Gen. bzw. neuer |
| Traktor Audio 2 | MK1 über caiaq, MK2 class-compliant, zwei verschiedene Geräte | MK1 `041d` | 1. Gen. bzw. neuer |

## Was die Linux-Quellen zeigen

Geprüft am 2026-12-02 gegen `sound/usb/caiaq/{device.c,device.h,audio.c,control.c}`, `sound/usb/quirks.c` und `sound/usb/mixer_quirks.c` (Linux master).

| | Audio 8 DJ | Audio 4 DJ | Traktor Audio 6 |
|---|---|---|---|
| USB-ID | `17cc:1978` | `17cc:0839` | `17cc:1010`, nach dem Umschalten `17cc:1011` |
| Linux-Treiber | `snd-usb-caiaq` | `snd-usb-caiaq` | `snd-usb-audio` mit Boot- und Mixer-Quirk |
| Kanalzahl | aus `GET_DEVICE_INFO` | aus `GET_DEVICE_INFO` | USB Audio Class 2.0 |
| Paketformat | aus `data_alignment` in `GET_DEVICE_INFO` (`read_in_urb_mode0/2/3`) | ebenso, Wert unbekannt | Sache von macOS |
| Sampleraten | 44.1, 48, 88.2, 96 kHz | 44.1, 48, 88.2, 96 kHz | Sache von macOS |
| Controls | Eingangsmodus (Byte 0), Ground Lift (Byte 3, Bits 0–2), Lock (Byte 5, Bit 0) | **nur** Eingangsmodus (Byte 0, Wert 0–2) | Phono A/B, Direct Thru A/B (Vendor-Requests) |
| Control-State zurücklesen | `READ_IO` beim Start | **nein**: Linux wertet `READ_IO` nur beim A8DJ als Control-State aus, beim A4DJ geht die Antwort an den Input-Dispatch | Lesen per Vendor-Request beim Init |
| Firmware-Upload | dieser Treiber lädt eine eigene Firmware (`0x000E` → `0x0018`); Linux lädt nie etwas | Linux lädt nie etwas; ob der A4DJ mit seiner EEPROM-Firmware läuft, ist ungeprüft | keine |

Korrekturen am eingefügten Text:

- Das Audio 4 DJ hat **keinen** Ground Lift und **keinen** Software-Lock, nur den Eingangsmodus. Den Zustand kann der Treiber nicht zurücklesen, nur schreiben.
- Das Traktor Audio 6 ist nicht „einfach class-compliant“. Es meldet sich zuerst herstellerspezifisch (`17cc:1010`), dann bindet kein Treiber von macOS. Erst der Vendor-Request `bRequest 0xaf, wValue 1, wIndex 0` (OUT, Device) und ein Reset lassen es mit neuen Deskriptoren als `17cc:1011` wiederkommen. Diesen Request muss jemand schicken, auch unter macOS. Das sind wenige Zeilen, ein Audiotreiber ist dafür nicht nötig.
- Dass das Paketformat beim A4DJ mit dem des A8DJ übereinstimmt, ist **nicht** belegt. Unsere Engine kodiert fest das Format des A8DJ (vier Streams, 16-Byte-Blöcke mit Prüfbytes, `WireChannel`), also vermutlich caiaq-Mode 3. Welchen `data_alignment` der A4DJ meldet, steht nicht im Quellcode, das meldet das Gerät erst zur Laufzeit.

## Offene Entscheidungen

Noch nicht abgesegnet; vor Beginn der Umsetzung klären.

| # | Frage | Empfehlung |
|---|-------|------------|
| 1 | UID des A4DJ | `hnAudio4DJ:<serial>`. Tools und App finden die Geräte dann nicht mehr über das UID-Präfix, sondern über die Geräteliste des Plug-ins (`kAudioHardwarePropertyTranslateBundleIDToPlugIn`, dann `kAudioPlugInPropertyDeviceList`). Das ist unabhängig vom Modell. |
| 2 | Wer schaltet die Geräte der 2. Generation um (Traktor Audio 6 / 10, Komplete Audio 6 MK1) | Der Presence-Worker im HAL-Plug-in. Er läuft schon in coreaudiod, darf USB-Geräte öffnen und sieht neue Geräte ohnehin alle 250 ms. Kein neuer Daemon. |
| 3 | Wer setzt die Schalter des Traktor Audio 6 / 10 | Ebenfalls das Plug-in, über eine eigene Property am Plug-in-Objekt (`hnTA`, pro Seriennummer). Das Gerät selbst gehört dem Audiotreiber von macOS, dort können wir keine Property anhängen. |
| 4 | A4DJ ohne Upload | Wie Linux: keinen Firmware-Upload versuchen, das Gerät gilt sofort als bereit. Für den A4DJ gibt es kein Image, und Linux kommt ohne aus. |
| 5 | Unbekannter `data_alignment` | Die Engine liest ihn aus `GET_DEVICE_INFO`. Bei einem Wert, für den es keinen Codec gibt, wird das Gerät **nicht** veröffentlicht und der Status sagt `unsupported data_alignment N`. Lieber kein Gerät als Rauschen auf den Lautsprechern. |

## Schritte

Voraussetzung: Phasen 1 bis 3 des Multi-Device-Plans (Engine als Instanz, mehrere Geräte im USB-Teil, Slots in CoreAudio).

### 🟡 Phase A: Modelltabelle

1. **Modelle** (`plugin/usb_engine.c`): eine statische Tabelle statt `PID_RUN` / `BCD_UPLOADED`:
   ```c
   typedef struct {
       uint16_t    pid;
       const char *uidPrefix, *defaultName;
       uint16_t    readyBcd;      // 0: ready as enumerated, no upload
       uint8_t     controls;      // A8DJ_CTL_MODE | A8DJ_CTL_LIFT | A8DJ_CTL_LOCK
       bool        readIoState;   // READ_IO reply is the control state
   } A8DJ_Model;
   ```
   Einträge: A8DJ (`0x1978`, Upload, alle Controls, `readIoState`) und A4DJ (`0x0839`, kein Upload, nur Modus). `DeviceMatching` matcht nur noch den Vendor; die Tabelle entscheidet. Die Engine-Instanz bekommt einen `const A8DJ_Model *model`.
   Test: Fake-Registry mit A8DJ (EEPROM und bereit), A4DJ und einem unbekannten NI-Gerät. Erkannt werden A8DJ (nur der bereite) und A4DJ, das unbekannte nicht.
2. **Firmware nur für das A8DJ**: `PrepThread` lädt nur Geräte hoch, deren Modell `readyBcd != 0` hat.
   Test: ein A4DJ löst nie einen Upload aus.

### 🟡 Phase B: Kanalzahl und Paketformat

3. **`GET_DEVICE_INFO` auswerten** (`Handshake`): `num_analog_audio_in/out`, `num_digital_audio_in/out`, `num_midi_in/out` und `data_alignment` in die Engine übernehmen (Layout wie `struct caiaq_device_spec` in Linux `device.h`). Beim A8DJ müssen 8/8 und der heute fest kodierte Mode herauskommen, sonst Abbruch mit Log.
   Test: Fake-Antworten für A8DJ und A4DJ; eine zu kurze Antwort wird abgelehnt.
4. **Kanalzahl variabel**: `A8DJ_CHANNELS` bleibt als Maximum für Puffer und Ringe, dazu kommt `e->channels`. `DecodeFrames`, `EncodeStream`, Ringe und `Audio8DJ.c` (`kChannelsPerDirection`, Stream-Format, Kanalnamen, `mElement`-Prüfung) nutzen den Wert des Slots.
   Test: Ein Slot mit 4 Kanälen meldet ein Stream-Format mit 4 Kanälen und 4 Kanalnamen.
5. **Codecs nach `data_alignment`**: der heutige Codec wird zu „Mode 3“. Mode 0 und 2 kommen dazu, Vorlage ist das Verhalten von `read_in_urb_mode0/2` und `fill_out_urb_mode_0` in Linux `audio.c` (nur als Protokollwissen, kein Code übernommen, wie beim Control-Layout). Welcher Mode beim A4DJ nötig ist, zeigt erst das Gerät. Deshalb alle drei, mit Tests auf Byte-Ebene.
   Test: für jeden Mode Round-Trip Encode → Decode mit bekannten Samples, Vorzeichen bei 24 Bit, Kanalreihenfolge.

### 🟡 Phase C: Controls des A4DJ

6. **Nur Modus, ohne Zurücklesen** (`plugin/device_link_inc.h`, `a8dj_control.h`):
   - `A8DJ_UsbControlSet` lehnt Felder ab, die das Modell nicht hat. Beim A4DJ wird nur Byte 0 geschrieben. Die übrigen Bytes bleiben so, wie Linux sie schickt (der A4DJ bekommt dort `WRITE_IO` mit dem ganzen gecachten State, also Nullen außer Byte 0). Beim A8DJ ändert sich nichts.
   - Ohne `readIoState` gilt der zuletzt geschriebene oder in der State-Datei gemerkte Modus als bekannt. Nach dem Anstecken schreibt der Treiber den gemerkten Modus einmal.
   - Der Debounce für den Frontschalter entfällt beim A4DJ, weil der Treiber den Schalter nicht sieht.
   Test: Ein A4DJ akzeptiert den Modus und lehnt Lift und Lock ab; nach dem Anstecken wird der gemerkte Modus geschrieben; beim A8DJ sind die Bytes unverändert.
7. **`hnCT` meldet, was es gibt**: Das Dictionary bekommt `model` und `controls` (zum Beispiel `["mode"]`). App und CLI blenden aus, was fehlt.

### 🟡 Phase D: Traktor Audio 6 / 10 und Komplete Audio 6 MK1

Eine kleine Tabelle `{ bootPid, runPid, name, thruChannels }` mit Traktor Audio 6 (`1010`/`1011`, 2), Traktor Audio 10 (`1020`/`1021`, 4) und Komplete Audio 6 MK1 (`1000`/`1001`, 0). Alles Weitere ist für alle drei gleich.

8. **Umschalten** (`plugin/usb_engine.c`, Presence-Pfad): Taucht eine `bootPid` aus der Tabelle auf, öffnet der Worker das Gerät, schickt `0xaf / wValue 1 / wIndex 0`, setzt es zurück und lässt es los. Höchstens ein Versuch pro Registry-ID, danach Backoff wie beim Link (2 s, verdoppelt bis 30 s), damit ein störrisches Gerät nicht im Kreis resettet wird. Danach bindet macOS das Gerät mit seiner `runPid`.
   Test: Fake-Geräte `1010`, `1020` und `1000` bekommen je genau einen Request mit diesen Werten; ein zweites Erscheinen derselben Registry-ID innerhalb des Backoffs bekommt keinen.
9. **Schalter** (nur Traktor Audio 6 / 10): Property `hnTA` am Plug-in-Objekt. Das Dictionary hat pro Seriennummer `phonoA`…, `thruA`… für so viele Kanäle, wie `thruChannels` sagt (A/B bzw. A–D). Lesen per Vendor-Request IN (`bRequest 0x02` Phono / `0x01` Direct Thru, `wIndex 0x03/0x05/0x07/0x09` für A–D, 1 Byte), Schreiben per Vendor-Request OUT mit dem Wert in `wValue`. Die Requests gehen über `DeviceRequest`, ohne das Interface zu öffnen, das gehört dem Audiotreiber von macOS. Ob macOS das zulässt, ist **ungeprüft** (siehe Risiken).
   Test: Fake-Gerät `1011`; Setzen von `phonoB` schickt `bRequest 0x02, wValue 1, wIndex 0x05`. Fake-Gerät `1021`; `thruD` schickt `bRequest 0x01, wIndex 0x09`. Ein Komplete Audio 6 MK1 erscheint nicht in `hnTA`.
10. **Gemerkte Schalter**: Pro Seriennummer in der State-Datei, beim Wiederauftauchen einmal schreiben, wie beim A8DJ.

### 🟡 Phase E: CLI und App

11. **CLI** (`tools/a8dj-ctl.c`): `list` zeigt Modell und Kanalzahl. `set` lehnt Controls ab, die das gewählte Gerät nicht hat, mit einer klaren Meldung. Für Traktor Audio 6 / 10: `a8dj-ctl -d <serial> set phonoA=1 thruB=0` geht an `hnTA`. Umgeschaltete Geräte der 2. Generation stehen in `list` mit dem Hinweis „class-compliant, Audio über macOS“.
12. **App**: Die Geräteauswahl aus dem Multi-Device-Plan zeigt das Modell. Das Settings-Fenster blendet Ground Lift und Lock beim A4DJ aus und zeigt beim Traktor Audio 6 / 10 die Schalter (4 bzw. 8) statt des Modus. Der Komplete Audio 6 MK1 erscheint nur mit Status, ohne Einstellungen. Neben dem Modellnamen steht „experimentell“, solange es ungetestet ist.
13. **Doku**: README (en, de, ja), `docs/compatibility.md` (Tabelle mit Modell, Stand und „ungetestet“), `docs/hardware-test.md` mit einem Abschnitt pro Modell, damit jemand mit dem Gerät gezielt testen kann. Erster Punkt immer: die USB-Produkt-ID aus Systeminformationen, weil die Namen oft vermischt werden (siehe „Namen und Geräte“). Danach: welche `GET_DEVICE_INFO`-Werte kommen, ob Audio sauber ist, ob der Modus schaltet, ob das Gerät der 2. Generation mit seiner neuen ID wiederkommt und in Audio-MIDI-Setup erscheint.

## Risiken

- **Kein Testgerät.** Paketformat, Kanalreihenfolge und Startsequenz des A4DJ sind aus Linux abgeleitet, nicht gemessen. Mittlere bis hohe Wahrscheinlichkeit, dass der erste echte Test Fehler zeigt. Die Doku muss den Test so beschreiben, dass ein Nutzer mit Gerät brauchbare Logs liefert.
- **A4DJ ohne Upload**: Möglich, dass der A4DJ mit seiner EEPROM-Firmware dieselben Macken hat, wegen derer das A8DJ hier eine eigene Firmware bekommt. Ein Image für den A4DJ haben wir nicht.
- **Schalter von Traktor Audio 6 / 10 unter macOS**: Ob man Vendor-Requests an ein Gerät schicken darf, das dem Audiotreiber von macOS gehört, ist offen. Wenn nicht, bleibt nur das Umschalten, und die Schalter entfallen.
- **Eventuell schon umgeschaltet**: Möglich, dass neuere Firmware gleich mit der `runPid` startet. Dann ist Schritt 8 überflüssig, aber harmlos.
- **Phase B ändert den Audio-Pfad des A8DJ** (variable Kanalzahl, Codec-Auswahl). Danach Hardware-Test mit dem A8DJ nach `docs/hardware-test.md`, bevor Phase C beginnt.
