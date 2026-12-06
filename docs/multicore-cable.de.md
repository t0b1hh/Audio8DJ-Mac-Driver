# Multicore-Kabel für das Audio 8 DJ

[English](multicore-cable.md)

Bauanleitung für einen Nachbau des Multicore-Kabels von Native Instruments für Traktor Scratch, pro Deck ein Kabel. Der Plattenspieler bleibt direkt am Mixer hörbar, das Timecode-Signal geht parallel ins Interface, und der Ausgang von Traktor geht auf den Line-Eingang des Mixers. Die Signalführung stammt aus dem Benutzerhandbuch von Traktor Scratch (S. 12–15).

## Signalführung pro Deck

| Mixer-Seite | Art | Verbunden mit | Interface-Seite |
|---|---|---|---|
| Player TT/CD L/R | 2 × Cinch-Buchse | parallel zu Mixer TT/CD und Interface IN | IN L/R (rot/schwarz), Ch. A bzw. Ch. B |
| Mixer TT/CD L/R | 2 × Cinch-Stecker | Phono-Eingang des Mixers, bei CD-Spielern ein Line-Eingang | – |
| Mixer Line/In L/R | 2 × Cinch-Stecker | Line-Eingang des Mixers | OUT L/R (weiß/gelb), Ch. A bzw. Ch. B |

Deck A kommt an Ch. A (In 1|2, Out 1|2), Deck B an Ch. B (In 3|4, Out 3|4). Beide Kabel sind gleich aufgebaut.

## Schaltplan

<img src="assets/multicore-cable.svg" width="960" alt="Player-Buchsen L und R verzweigen zu Mixer TT/CD und Interface IN; Interface OUT geht auf Mixer Line/In">

Blau: Plattenspieler / Timecode, orange: Traktor-Ausgang. Ein Punkt ist eine Verbindung; Linien, die sich ohne Punkt kreuzen, sind nicht verbunden.

Jede Linie ist ein Koaxkabel: Innenleiter an die Spitze, Schirm an die Hülse. Am Abzweig werden die drei Innenleiter verbunden und getrennt davon die drei Schirme. Die Masse ist der Übersicht halber nicht eingezeichnet.

## Material pro Deck

- 2 Cinch-Kupplungen (Buchse, Kabelmontage) für Player L/R
- 4 Cinch-Stecker für TT/CD und Line/In
- 4 Cinch-Stecker für das Interface, farbig: schwarz, rot, weiß, gelb
- 4-adriges Kabel mit einzeln geschirmten Adern, plus 2 kurze Koax-Stücke für TT/CD

## Hinweise

- **Einzeln geschirmte Adern.** Phono-Signal und Traktor-Ausgang laufen im selben Kabel. Ohne eigenen Schirm pro Ader spricht der Line-Pegel auf das schwache Phono- bzw. Timecode-Signal über.
- **Kapazität im Phono-Weg.** Ein MM-Tonabnehmer verträgt nur einige hundert pF Kabelkapazität, sonst klingt er dumpfer. Nimm Koax mit niedriger Kapazität und halte die Stücke vom Abzweig zum Mixer und zum Interface kurz. Für das Timecode-Signal ist das unkritisch, für normales Vinyl über den Mixer nicht.
- **Doppelte Last.** Der Plattenspieler speist zwei Eingänge parallel, den Phono-Eingang des Mixers und den Eingang des Interface. Das Original-Kabel macht das genauso. Für Timecode stört das nicht. Bei normalem Vinyl kann der Klang etwas weicher werden, wenn das Interface auf Phono steht.
- **Massedraht.** Der Erdungsdraht des Plattenspielers gehört nicht ins Kabel, er bleibt an der Masseschraube des Mixers.
- **Farben am Interface.** Das Handbuch nennt nur die Paare: Eingang rot/schwarz, Ausgang weiß/gelb. Welche Farbe links ist, steht dort nicht. In der Zeichnung ist schwarz links und weiß links angenommen. Beschrifte die Stecker zusätzlich mit L und R.
- **Prüfen.** Vor dem ersten Einsatz jede Verbindung durchmessen: Spitze zu Spitze, Hülse zu Hülse, und kein Kurzschluss zwischen Spitze und Hülse.
