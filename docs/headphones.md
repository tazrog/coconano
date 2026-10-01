# A headphone jack on the 1-bit audio pin

The board already has an audio output that does not go through HDMI at all:
FPGA **pin 86**, driven by a sigma-delta modulator at the end of
`src/sound/coco_audio.v`. It carries exactly the same 48 kHz sample stream the
HDMI audio island carries, so it is not a second, worse sound path — it is the
same sound, delivered as a 1-bit pulse train instead of as packets.

Three practical consequences:

- It works when HDMI audio does not. The `DISPLAY` setting can be on
  `PC MONITOR (DVI)`, which sends no HDMI sound at all, and this pin still plays.
- It is mono. There is one channel in the machine and one channel here.
- It needs a filter and a coupling capacitor before it meets a headphone, and
  that is the whole of what follows.

## The parts

Seven components, none of them critical, all of them common.

| Ref | Value | Type | What it does |
|---|---|---|---|
| R1 | 220 Ω | 1/4 W, any tolerance | first filter resistor; also limits pin current |
| R2 | 220 Ω | 1/4 W | second filter resistor |
| C1 | 47 nF | ceramic, 50 V | first pole |
| C2 | 220 nF | ceramic, 50 V | second pole |
| C3 | 220 µF | **electrolytic**, 16 V or higher | blocks the 1.65 V DC off the phones |
| R3 | 1 kΩ | 1/4 W | bleeds C3 and defines the load with nothing plugged in |
| JK | — | PJ-307 3.5 mm stereo jack | the socket you already have |

**On the PCB these have different refs**, because `C1`-`C6` there are already
the ADC's capacitors: R1→R10, R2→R11, C1→C10, C2→C11, C3→C12, R3→R12, JK→J3.
The network is on the east edge of the joystick board; see
`hardware/joystick_board/NETLIST.md`. The board's J3 footprint is a CUI
SJ1-3533NG rather than a PJ-307, because the library has no PJ-307 pattern --
check the part before ordering boards.

No transistor and no op-amp. A buffer would let the thing go louder, but it
would also add its own noise and need a supply, and the measurement below says
there is no need: 50 µW into 32 Ω is a comfortable listening level.

## The circuit

```
  FPGA pin 86  ──[ R1 220R ]──┬──[ R2 220R ]──┬──┤C3├──┬──── JK tip
  (right header,              │               │  220uF │
   13th from the USB-C end)   │               │   +  - ├──── JK ring
                            ═╪═ C1          ═╪═ C2     │
                            47nF            220nF      ├─[ R3 1k ]─┐
                              │               │        │           │
  GND (right header, ─────────┴───────────────┴────────┴───────────┴── GND
   15th from the USB-C end)                                  JK sleeve
```

`C3`'s **positive** terminal faces R2/C2. That node sits at about 1.65 V while
the machine runs; the jack side sits at 0 V.

Tip and ring are tied together on purpose. The source is mono, so both ears get
the same signal. Do not put anything else on the ring, and do not put anything
at all on the sleeve except ground.

## A hum, if the Pico is on its own USB cable

A faint hum with nothing playing is almost always the grounding, not the filter.
The Tang Nano has its own USB-C and the Pico keyboard bridge has its own
micro-USB, and their grounds are joined by the serial link -- two
mains-referenced supplies meeting at one point, with the headphone return
sharing that point.

The test costs nothing: **plug both USB cables into the same hub or charger.**
Ports that share a ground have no potential between them. If the hum goes, that
was it.

On the PCB this is now wired in: `PICO_5V` runs the Nano's 5 V to **Pico pin 40
(VBUS)**, so the Pico and the keyboard both draw from the Nano's USB-C and there
is only one mains-referenced supply on the board.

An earlier version of this note said pin 39 (VSYS), through a Schottky, with
the Pico's micro-USB left unplugged. All three parts were wrong: VSYS runs the
Pico but feeds nothing to the keyboard, the micro-USB is where the keyboard
plugs in through its OTG adapter, and with no second supply on VBUS there is
nothing for a diode to block. Mind the total current instead — a keyboard may
ask for up to 500 mA.

Radiated pickup from the Pico is a different symptom -- a whine or a buzz that
tracks keyboard activity, not a steady hum -- and the two are worth separating
before changing anything. Pin 86 is on the opposite header from the Pico's
serial line (pin 31), so there is not much on the board for it to couple
through.

## On a breadboard, step by step

![Breadboard layout](headphone_breadboard.svg)

*Redraw it with `python3 tools/gen_headphone_diagram.py` if any value changes — the picture is generated from the same numbers as the table above, so the two cannot drift apart.*

The two header pins you need are next to each other on the **right-hand**
header, counting from the USB-C end: **position 13 is pin 86**, and
**position 15 is a ground**. Position 14 (pin 79) is unused — leave it empty.

1. Jumper right-header position 13 to a breadboard row. Call it **row A-in**.
2. Jumper right-header position 15 to the breadboard's ground rail.
3. R1 from **A-in** to a new row, **row A**.
4. C1 from **row A** to the ground rail.
5. R2 from **row A** to a new row, **row B**.
6. C2 from **row B** to the ground rail.
7. C3 from **row B** (its **+** leg) to a new row, **row OUT** (its **−** leg,
   the one marked with the stripe).
8. R3 from **row OUT** to the ground rail.
9. The jack's **tip** and **ring** pins both to **row OUT**; the jack's
   **sleeve** pin to the ground rail.

### The jack will not sit in a breadboard

A PJ-307's pins are not on a 0.1 inch grid and they are flat tabs rather than
pins. Solder about 75 mm of 22 AWG *solid* hookup wire to each of the three
pins you need and plug the wires into the breadboard. Stranded wire will not
hold in a breadboard socket.

### Which pin is which

A PJ-307 has five pins: tip, ring, sleeve, and two switch contacts that break
when a plug goes in. Vendors number them differently and the markings are often
absent, so identify them with a continuity meter rather than from a drawing:

1. **Sleeve** is the pin with continuity to the threaded metal bushing, with or
   without a plug inserted.
2. Insert a 3.5 mm plug. Touch the meter to the plug's **tip** (the very end)
   and find the socket pin that reads short. That is **tip**.
3. Still with the plug in, touch the plug's **middle band** and find the pin
   that reads short. That is **ring**.
4. The two pins left over are the switch contacts. With the plug **out** each
   one shorts to either tip or ring; with the plug **in** they float. This
   design does not use them — leave them unconnected.

### Substitutions

The type of C1 and C2 barely matters; their value matters a lot, because they
are what shunts the modulator's switching. Ceramic (any dielectric),
polyester/mylar film and polypropylene are all fine, at +/-20%.

| | Design | Also fine | Note |
|---|---|---|---|
| C1 | 47 nF | 22-100 nF | 10 nF still gives 88 dB of carrier rejection |
| C2 | 220 nF | 100-470 nF | above 470 nF the treble starts to go |

**Do not use electrolytics for C1 or C2.** Polarity would actually be satisfied
-- both nodes sit at about +1.65 V, so the + leg would face the node -- but the
values do not exist down there: 47 nF is not made as an electrolytic and 220 nF
is a specialty part. Substituting the smallest one you are likely to own
collapses the filter onto the audio:

| C1 | C2 | poles | 1 kHz | 10 kHz | 15 kHz |
|---|---|---|---|---|---|
| 47 nF | 220 nF | 28.8k / 24.3k | -0.01 dB | -1.2 dB | -2.5 dB |
| 22 nF | 100 nF | 61.6k / 53.4k | 0.00 dB | -0.3 dB | -0.6 dB |
| 10 nF | 100 nF | 135k / 53.4k | 0.00 dB | -0.2 dB | -0.4 dB |
| 100 nF | 470 nF | 13.5k / 11.4k | -0.06 dB | -4.4 dB | -7.9 dB |
| **1 uF** | **1 uF** | 1.4k / 5.3k | -2.0 dB | **-24.0 dB** | **-30.4 dB** |
| 4.7 uF | 4.7 uF | 0.3k / 1.1k | -13.6 dB | -49.8 dB | -56.8 dB |

There is a second reason even at the right value: an electrolytic's ESR and
series inductance make its impedance *rise* above a few hundred kilohertz, so
13.5 MHz is the one frequency it is worst at.

**C3 has to be the electrolytic**, and only C3. 220 uF is far too large for a
ceramic, and it is the one capacitor here with a real DC voltage across it.

The resistances the two poles work against, if you want to recompute for a
different load: C1 sees `R1 || (R2 + Rload)` = 117.5 ohm, and C2 sees
`(R1 + R2) || Rload` = 29.8 ohm, with Rload = 32 ohm.

## What it should measure and sound like

With 32 Ω headphones on the jack, from a 3.3 V pin at `DRIVE=8`:

| | |
|---|---|
| Peak current out of pin 86 | 3.3 V / (440 Ω + 32 Ω) = **7.0 mA**, inside the 8 mA the pin is set for |
| Full-scale output | 3.3 V × 32 / 472 = **224 mV p-p** |
| A Colour BASIC `SOUND` note | about half of that, **114 mV p-p** = 40 mV rms |
| Power into 32 Ω | **50 µW**, which is 82–87 dB SPL on typical phones |
| Bass corner | C3 into 32 Ω = **22.6 Hz** |
| Filter | poles at **28.9 kHz** and **24.3 kHz** loaded; −2.8 dB at 15 kHz |
| Rejection of the modulator's switching | over **100 dB** at 13.5 MHz |

**If it is too quiet**, change R2 from 220 Ω to 100 Ω. That raises the level by
3.1 dB and the pin's peak current to 9.1 mA, which is slightly over the
configured drive — acceptable, but do not go below that. Do not delete R1 and
R2 and wire the phones straight to the pin: 3.3 V across 32 Ω is 100 mA, which
is ten times what the pin can source and would put its switching noise onto the
board's ground for HDMI to pick up.

**If you feed a line input instead of headphones** (10 kΩ or more), the load no
longer dominates and the two poles drop to about 3 kHz and 5 kHz — audibly
muffled. For that case use C1 = 4.7 nF and C2 = 22 nF instead, and R3 is then
what sets the load.

## Why there is no second-order modulator

The obvious worry about a 1-bit output is its noise floor. Measured, by
modelling the modulator at 27 MHz through the RC network above and analysing
32 768 output samples of a 996 Hz tone:

| Modulator | In-band noise | Above 20 kHz |
|---|---|---|
| First order (what is in the RTL) | −87 dBFS, rising to −83.6 dBFS at low level | −92 dBFS |
| Second order | −100 dBFS, flat | −98 dBFS |

Second order is genuinely 13 dB better and it is not worth having. The CoCo's
own sound source is a **6-bit** DAC, whose quantisation floor is about
−36 dBFS. The first-order modulator already sits 50 dB below the noise the
machine itself makes, so the improvement is unreachable by ear, and the part is
at 93% of its CLS budget. If that budget ever frees up, the change is a dozen
lines; until then this is a deliberate choice with a number behind it, not an
oversight.
