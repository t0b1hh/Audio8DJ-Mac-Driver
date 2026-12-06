# Multicore cable for the Audio 8 DJ

[Deutsch](multicore-cable.de.md)

How to build a copy of the Native Instruments Traktor Scratch multicore cable, one cable per deck. The turntable stays audible directly on the mixer, the timecode signal goes to the interface in parallel, and the Traktor output goes to the mixer's line input. The routing is taken from the Traktor Scratch user manual (pp. 12–15).

## Routing per deck

| Mixer side | Type | Connected to | Interface side |
|---|---|---|---|
| Player TT/CD L/R | 2 × RCA jack | in parallel to Mixer TT/CD and interface IN | IN L/R (red/black), Ch. A or Ch. B |
| Mixer TT/CD L/R | 2 × RCA plug | mixer phono input; for CD players a line input | – |
| Mixer Line/In L/R | 2 × RCA plug | mixer line input | OUT L/R (white/yellow), Ch. A or Ch. B |

Deck A goes to Ch. A (In 1|2, Out 1|2), deck B to Ch. B (In 3|4, Out 3|4). Both cables are built the same way.

## Wiring

<img src="assets/multicore-cable.svg" width="960" alt="Player jacks L and R split to Mixer TT/CD and interface IN; interface OUT goes to Mixer Line/In">

Blue: turntable / timecode, orange: Traktor output. A dot is a connection; lines crossing without a dot are not connected.

Every line is a coax cable: centre conductor to the tip, shield to the sleeve. At the split, join the three centre conductors, and separately the three shields. Ground is left out of the drawing for clarity.

## Parts per deck

- 2 RCA jacks (cable mount, female) for Player L/R
- 4 RCA plugs for TT/CD and Line/In
- 4 RCA plugs for the interface, coloured black, red, white, yellow
- 4-core cable with individually shielded cores, plus 2 short pieces of coax for TT/CD

## Notes

- **Individually shielded cores.** The phono signal and the Traktor output share one cable. Without a shield per core, the line level crosstalks into the weak phono or timecode signal.
- **Capacitance in the phono path.** A moving magnet cartridge tolerates only a few hundred pF of cable capacitance; beyond that it sounds duller. Use low-capacitance coax and keep the pieces from the split to the mixer and to the interface short. This does not matter for the timecode signal, but it does for regular vinyl through the mixer.
- **Double load.** The turntable feeds two inputs in parallel, the mixer's phono input and the interface input. The original cable does the same. It does not affect timecode. With regular vinyl the sound can get slightly softer while the interface is set to phono.
- **Ground wire.** The turntable's ground wire does not go into the cable; it stays on the mixer's ground screw.
- **Colours at the interface.** The manual only names the pairs: input red/black, output white/yellow. It does not say which colour is left. The drawing assumes black and white are left. Label the plugs L and R as well.
- **Check.** Before first use, test every connection with a meter: tip to tip, sleeve to sleeve, and no short between tip and sleeve.
