# Real CoCo joysticks on the Tang Nano 20K

> **Built and working.** See *Staged bring-up* below — follow it in order and
> each stage fails where the fault is, rather than at the end.
>
> A **USB gamepad on the Pico bridge** ([tools/pico](../tools/pico/)) is the
> alternative and needs no extra hardware at all. The two coexist: the MCP3008
> takes priority when it is answering, and the pad takes over when it is not,
> so pulling the chip needs no rebuild.

How to plug genuine Tandy joysticks into the FPGA. **The HDL side is built and
in the bitstream** — `src/io/coco_joystick.v` for the comparator model and
`src/io/joystick_adc.v` for the SPI ADC reader, with the pins assigned in
`constraints/coco2.cst`. This is the external hardware it expects.

With nothing fitted the ADC's MISO pull-up makes every conversion return a
`1` where the MCP3008 sends its null bit, so the FPGA knows there is no ADC
there and every axis reads centred — which is what an empty joystick port does
anyway. Build the circuit and it comes to life with no bitstream change.

Everything here was checked against *Color Computer 2 NTSC Service Manual
(26-3134 & 26-3136)*, §4.9 (p.37) and §4.15 (p.46).

---

## How a real CoCo reads a joystick

There is no ADC anywhere in a CoCo 2. The custom analog IC (IC3) contains a
**6-bit DAC**, a **4-input analog multiplexer** and a **comparator**, and the
CPU does the conversion in software:

1. Select an axis with `{SelB, SelA}` — PIA0 CB2 and CA2.
2. Write a trial value to the DAC — PIA1 PA7..PA2, six bits.
3. Read the comparator on **PIA0 PA7**: high when the stick voltage exceeds
   the DAC voltage.
4. Binary-search in eight steps.

That is exactly what Colour BASIC's `JOYSTK()` does, and it is why reading a
stick costs real CPU time on a CoCo.

| `{SelB, SelA}` | Axis | BASIC |
|---|---|---|
| 0 | right stick X | `JOYSTK(0)` |
| 1 | right stick Y | `JOYSTK(1)` |
| 2 | left stick X | `JOYSTK(2)` |
| 3 | left stick Y | `JOYSTK(3)` |

The same two select lines also choose the **sound source** (DAC / cassette /
cartridge / none), which matters when audio gets built.

Fire buttons are momentary contacts to ground wired straight onto **PIA0 PA0**
(right) and **PA1** (left) — in parallel with keyboard matrix rows 0 and 1.
That parallel wiring is not a bug to design out; it is why a joystick button
can register as a keypress on real hardware, and the HDL reproduces it.

## The connector

It is a **6-pin DIN 45322 (240°)** — five contacts in a 60° arc plus one in
the centre. Each axis is a **100 kΩ** linear pot wired as a divider between
+5 V and ground, wiper to the connector.

| DIN pin | Manual's wire colour | Function |
|---|---|---|
| 1 | yellow | X axis wiper |
| 2 | green | Y axis wiper |
| 3 | **black** | **ground** |
| 4 | **red** | **fire button, momentary to ground** |
| 5 | white | +5 V supply for the pots |
| 6 (centre) | — | Fire 2, unwired on a standard one-button stick |

Traced directly off Figure 4-16: black runs to pin 3 and red to pin 4, which is
the opposite of what an earlier draft of this document said. Getting those two
the wrong way round shorts the button input to ground permanently, so it is
worth a meter check either way.

> **This document said 5-pin DIN 41524 until 2026-09-09, and it was wrong.**
> Figure 4-16 draws the joystick *assembly*, and a standard Tandy stick has one
> button, so only five conductors are drawn — pin 6 simply is not in the
> picture. A 5-pin DIN 41524 socket will **not** physically accept a CoCo
> joystick plug: the arcs differ. Functions for pins 1–5 are unaffected, so
> wiring done to the old table is still correct; only the socket was wrong.
>
> The five contacts of a one-button stick sit on the **6-pin 60° arc**, which
> is why it still mates with a 6-pin socket. Measuring Figure 4-16's contact
> angles gives four gaps averaging 60.1° and one of 119.5° — six positions,
> one vacant. A DIN 41524 plug would be five contacts at 45° over 180°, which
> is not what the figure shows.
>
> Fire 2 is a CoCo 3 / Deluxe Joystick feature. A CoCo 2 has no input for it —
> PIA0 PA0/PA1 carry one button per port — so the centre contact goes nowhere
> and the PCB leaves it as an unconnected pad.

> **Check your sockets before soldering.** DIN pin numbering is not laid out
> in sequence around the connector, and the manual's figure is a schematic
> drawing rather than a physical view. Identify pins from the numbers moulded
> into the socket, or buzz out a known-good joystick with a meter — do not
> infer them from the picture.
> `hardware/joystick_board/NETLIST.md` has the meter procedure: with a stick
> plugged in, the plug identifies each contact by its resistance signature.

### Confirmed against Tandy's own jack drawings

Figure 4-16 is not the only source, and it is the worst of them. Both Deluxe
Joystick owner's manuals print a **Joystick Controller Jack Pinouts** figure on
their specifications page, and the two-button one is drawn to scale. Ring
detection on a 900 dpi render, angles taken about the centre contact, gives
five contacts at a mean radius of 208 px with 2.0% spread:

| | measured | DIN 45322 (240°) | DIN 41524 (180°) |
|---|---|---|---|
| contact-to-contact gap | **62.9°** | 60° | 45° |
| the vacant gap | **108.2°** | 120° | 180° |
| RMS angle error, best-fit | — | **4.55°** | 23.7° |

240°, decisively — and the sixth contact measures dead on the centre of the
circle. The one-button manual's figure is the same five arc contacts with the
centre one absent, which is the whole physical difference between the two
generations. Its geometry is drawn much more loosely (36.8° mean gap, 213°
vacant), and figures like that one and 4-16 are why this took two attempts.

The same page gives the functions, and they agree with the table above:

| Pin | Tandy's wording |
|---|---|
| 1 | Comparator Input (Right-Left) |
| 2 | Comparator Input (Up-Down) |
| 3 | Ground |
| 4 | "Fire" button. High when open, Low when closed |
| 5 | Vcc, current-limited +5VDC |
| 6 | Fire button 2 (two-button sticks only) |

"High when open" settles the pull-up question: the switch is a contact to
ground and the pull-up lives on the computer side, which is why the FPGA fire
pins are constrained `PULL_MODE=UP` and the board fits no resistors there.

"Current-limited" is worth copying. The joystick board feeds each socket's pin
5 through **100 Ω** rather than straight off the rail — 0.2% of full scale
against a 100 kΩ pot, and a pressed button on a mis-numbered socket becomes
33 mA instead of a short across the Tang Nano's regulator.

## Which Tandy joysticks work

All of them, and none of them needs anything different from the FPGA — every
Tandy stick is the same five-wire passive arrangement, two 100 kΩ pots and a
switch, so there is one circuit to support.

| Catalogue | Name | Buttons | Adjustments |
|---|---|---|---|
| **26-3008** | Joystick Controllers (pair) | 1, red | none |
| **26-3012 / 26-3012A** | Deluxe Joystick | 1, red | X and Y centre trim, X and Y free-float switches |
| **26-3012B** | Deluxe Joystick | 2, red + black | same |

### 26-3008

The plain black trapezoidal pair, one red button, spring self-centring, no
adjustments of any kind. Nothing to set up: plug it in and each axis should
sweep `00`–`3F` with `20` at rest.

### 26-3012 / 26-3012A — and the 5-pin trap

**The 26-3012 manual calls it a "5-Pin connector". Do not buy a 5-pin
socket.** Its own specifications page, two pages later, draws the jack as the
six-position 240° arc measured above. Tandy is counting *conductors*, not
positions: a one-button stick wires five of the six. The two-button manual
says "6-Pin connector" for what is the same shell. A DIN 41524 (MIDI) socket
will not accept either one.

Two things on this stick have no equivalent on a 26-3008, and both matter
during bring-up:

- **Free-floating mode.** Two switches on the underside, marked `FREE`, one
  per axis. In *Spring Center Return* the lever springs back; in *Free-Floating*
  it stays where you left it. To change mode the manual is specific: hold the
  stick **at a corner**, then move the switch — moving it with the stick
  upright "will virtually freeze the lever motion in the straight-up position."
- **Electrical centre trim.** Two levers on the control-stick housing, one per
  axis, that shift where the pot sits at rest.

**Set both mode switches away from `FREE` before you run the bring-up checks
below.** In free-floating mode a stick left off-centre at power-up reads as a
hard deflection, which looks exactly like a stuck axis or a miswired channel —
and a game that polls the stick as it loads will take it as an input.

Once it is centring, the trim levers are the calibration this design otherwise
does not have. Let the stick rest and run

```basic
10 PRINT JOYSTK(0);JOYSTK(1);JOYSTK(2);JOYSTK(3):GOTO 10
```

then trim each lever until the pair for your port reads 32. (`JOYSTK(0)` has to
be read first — it is the call that samples all four axes; 1 to 3 return what
it cached. Centre is 32 of 63, which is the same value the old diagnostic page
showed as hex `20`.) That is a better answer than trimming in the FPGA: it is
per-stick, it survives a rebuild, and it is what Tandy intended the levers for.

### 26-3012B

Two buttons, red and black. It works as a one-button stick and that is not a
limitation of this design — the manual states plainly that "the black button
does not function with the colour computer or the colour computer 2." Fire 2
is the centre contact, pin 6, and a CoCo 2 has nothing to read it with: PIA0
PA0 and PA1 carry one button per port and the rest of PA is keyboard rows.
The PCB drills and plates that hole and leaves it on no net.

If you ever want it anyway — as a menu button rather than as anything a CoCo
program could see — it is a wire from the socket's centre contact to a spare
FPGA pin, plus a net in `build_pcb.py`.

### What about the 3.3 V supply?

Tandy's pin 5 is +5 V; this board supplies +3.3 V. It makes no difference: the
pot is a divider and the MCP3008's `VREF` is the same 3.3 V, so the ratio —
and therefore the code — is identical. A 5 V wiper into a 3.3 V ADC input
would instead risk the ADC. See *Supply the pots from 3.3 V, not 5 V* below.

## Can the keyboard bridge board do this instead?

Not as things stand, whichever board is running the bridge. The sticks are
**potentiometers**, so something has to measure a wiper voltage, and that is
the same reason the FPGA needs an external ADC.

The original Pi Zero bridge could not have: its GPIO is digital only and there
is no ADC anywhere on the board. The Pico does have one -- three channels,
12-bit -- so in principle it could read pots and send them in the `0xA7` frame
the gamepad already uses. **Nobody has built or tested that**, and two things
would have to be faced first: the CoCo has four axes to the Pico's three
channels, and that frame's axes are six bits, which is exactly the width that
cost `JOYSTK` its top code until 2026-09-15 (a gamepad's 63 is doubled to 127
on the way in). The MCP3008 on the FPGA's own SPI pins stays the answer for
real sticks.

Three ways round it, in the order worth trying:

**A USB gamepad in the bridge.** Zero extra hardware, and it is already
implemented: the bridge reads the pad's axes and sends them down the same wire
as the keyboard, in a `0xA7` frame. Axes arrive already digital, so no ADC is
involved at any point. This is the recommended answer if you do not
specifically want the original sticks. See [tools/pico](../tools/pico/).

A **DB9 adapter with an original Mega Drive or Atari stick** works through this
route too, and is the closest thing to period-correct hardware without building
anything: the adapter presents the D-pad as `ABS_X`/`ABS_Y` and the buttons as
`BTN_TRIGGER` upwards, which is exactly what the bridge expects. Only the CoCo
sticks themselves, being analogue, need the ADC.

**RC charge timing, on the FPGA rather than the Pi.** You can measure a
resistance with no ADC by timing how long a capacitor takes to charge through
it. It has to be the FPGA that does the timing, not the Pi — Linux scheduling
jitter is tens of microseconds, which would leave about four usable bits and a
visibly shaky crosshair, while the FPGA counts at 27 MHz.

It also needs the pot wired as a **rheostat**, not the divider the CoCo uses:
wiper to the FPGA pin, DIN pin 3 to ground, and DIN pin 5 (+5 V) left
unconnected. Charging a capacitor from a divider settles at the divider's
voltage rather than the rail, so if that voltage sits below the input threshold
the timer never finishes.

The catch is that it saves less than it looks. It still needs four FPGA pins
and four capacitors — the same as the MCP3008 — so the whole saving is one
£1.50 chip, in exchange for a threshold that drifts with temperature and needs
calibrating at both end stops. Not implemented here for that reason.

**An MCP3008 on the Pi's SPI instead of the FPGA's.** Works, but it is still an
MCP3008; it only moves which board it plugs into.

## What to build

The Tang Nano 20K has no ADC and no analog comparator, so the analog half of
IC3 has to be external. The cheapest faithful substitute is an SPI ADC: read
all four axes digitally and let the FPGA do the comparison, which software
cannot distinguish from the real comparator.

### Parts

| Qty | Part | Note |
|---|---|---|
| 2 | 6-pin DIN 45322 240° socket | one per joystick — **not** the 5-pin MIDI type |
| 1 | MCP3008 | 8-channel 10-bit SPI ADC, DIP-16 |
| 5 | 100 nF ceramic | four for the wipers, one for MCP3008 decoupling |
| 2 | 10 kΩ resistor | fire-button pull-ups — see the note below |
| 2 | 100 Ω resistor | in series with each socket's pin 5 — see below |
| 1 | 1 µF ceramic | VREF decoupling |

An MCP3208 (12-bit) drops in if you would rather have the headroom; only the
top 6 bits are used either way.

### Supply the pots from 3.3 V, not 5 V

Run DIN pin 5 from **+3.3 V**, and the MCP3008's `VDD` and `VREF` from the same
3.3 V rail.

The pot is a ratiometric divider, so with the ADC referenced to the same rail
that feeds the pot, the digital code is **identical** to what a 5 V supply
would give. Feeding a 5 V wiper into a 3.3 V ADC input would instead risk the
ADC and, through it, the FPGA. There is no accuracy argument for 5 V here and a
real hardware-damage argument against it.

Put **100 Ω in series** with each socket's pin 5 while you are at it. Tandy's
own joystick manuals specify that pin as *"Vcc, current-limited +5VDC"*, so
the real machine does not hand a joystick port an unlimited supply either.
Against a 100 kΩ pot — 50 kΩ with both axes across it in parallel — 100 Ω is
0.2% of full scale, an eighth of one count out of 64, and it turns a
mis-numbered socket from a short across the regulator into 33 mA. On a
breadboard, where a probe slip does the same thing, it is the cheapest
insurance on the board.

### The fire-button pull-ups are optional

Pins 51 and 48 are constrained `PULL_MODE=UP`, so the FPGA's own pull-ups
already hold them high and the buttons work with no resistors at all. Those
internal pull-ups are weak — tens of kΩ, and not specified tightly — which on a
breadboard's long unshielded wires can pick up enough noise to register a shot
that never happened. The 10 kΩ externals are cheap insurance; leave them out
for a first test and add them if you see phantom fire.

### Source impedance

A 100 kΩ pot presents up to 25 kΩ at mid-travel, which is above the ~10 kΩ the
MCP3008 wants for full-speed 10-bit sampling. The MCP3008's sample-and-hold has
a ~20 pF internal cap that must charge from the source in a window of 1.5 SPI
clocks -- about 1.8 µs at the 844 kHz this design runs -- and 25 kΩ into 20 pF
is a 0.5 µs time constant, so that window is only about 3.5 τ. Incomplete
settling on a multiplexed ADC is not just noise: the residue depends on what
the *previous* channel read, so X pulls Y's reading toward it.

The cap on each wiper removes that. It is a local reservoir: the 20 pF takes
its charge from the cap rather than from the pot, and the cap refills through
the 25 kΩ during the ~150 µs before that channel comes round again. Only the
top 6 bits are used either way, which gives the whole arrangement plenty of
margin.

If you want it textbook-clean, buffer each wiper through a rail-to-rail op-amp
(an MCP6004 covers all four).

#### Choosing the wiper cap

The only requirement is that it be far larger than the 20 pF it feeds, so the
value is not critical -- use whatever is in the drawer.

| Value | Droop per sample | Recharge τ | Verdict |
|---|---|---|---|
| **100 nF** | 0.02% | 2.5 ms | **specified here** -- the same part as the decoupling cap |
| 47 nF | 0.04% | 1.2 ms | fine |
| 22 nF | 0.09% | 0.55 ms | fine |
| 10 nF | 0.20% | 250 µs | fine |
| 4.7 nF | 0.42% | 120 µs | fine |
| 2.2 nF | 0.90% | 55 µs | marginal, 0.6 LSB at 6 bits |
| 1 nF | 1.96% | 25 µs | too small, over 1 LSB |

A 6-bit LSB is 1.56%, so anything from 4.7 nF up has real margin. The upper
limit is about 470 nF: at 1 µF the recharge constant reaches 25 ms and a fast
stick flick would visibly lag.

**Ceramic or film, not electrolytic.** A small electrolytic's ~1 µA leakage
across the 25 kΩ source is a 25 mV offset, about half an LSB, and it drifts
with temperature.

**With no caps at all**, change `HALF` in `src/io/joystick_adc.v` from 16 to 64.
SCK drops to 211 kHz and the sample window stretches to ~7 µs -- fourteen time
constants, settled even at full 10-bit resolution. All four axes then take
600 µs instead of 150 µs, still three orders of magnitude faster than anything
reads them, and 211 kHz stays well above the part's 10 kHz minimum clock. The
caps are still worth fitting for noise picked up on a metre of unshielded
joystick cable.

### Wiring

#### Per joystick socket

| DIN pin | Goes to |
|---|---|
| 1 | MCP3008 channel (X), plus 100 nF to GND |
| 2 | MCP3008 channel (Y), plus 100 nF to GND |
| 3 | GND |
| 4 | FPGA fire input, plus a 10 kΩ pull-up to +3.3 V |
| 5 | +3.3 V through 100 Ω |

#### Channel assignment

| MCP3008 | Source | BASIC |
|---|---|---|
| CH0 | JK1 (right) pin 1 — X | `JOYSTK(0)` |
| CH1 | JK1 (right) pin 2 — Y | `JOYSTK(1)` |
| CH2 | JK2 (left) pin 1 — X | `JOYSTK(2)` |
| CH3 | JK2 (left) pin 2 — Y | `JOYSTK(3)` |
| CH4–CH7 | unused, tie to GND | |

```
  DIN pin 5  ────── 100 Ω ─────────────  +3.3 V
  DIN pin 3  ─────────────────────────  GND

  JK1 pin 1  ──┬── MCP3008 CH0     Joy 0     right X
  JK1 pin 2  ──┼── MCP3008 CH1     Joy 1     right Y
  JK2 pin 1  ──┼── MCP3008 CH2     Joy 2     left  X
  JK2 pin 2  ──┴── MCP3008 CH3     Joy 3     left  Y
               │
             100 nF to GND on each

  JK1 pin 4  ──┬── FPGA pin 51 ──┬── 10 kΩ ── +3.3 V     right fire
  JK2 pin 4  ──┴── FPGA pin 48 ──┴── 10 kΩ ── +3.3 V     left  fire
                                                          (buttons short to GND)
```

### FPGA pins

These are what is in the bitstream now.

| Signal | FPGA pin | Header position |
|---|---|---|
| MCP3008 `CS/SHDN` | **73** | left header, 1st from the top |
| MCP3008 `CLK` | **74** | left header, 2nd |
| MCP3008 `DIN` (FPGA out) | **75** | left header, 3rd |
| MCP3008 `DOUT` (FPGA in) | **77** | left header, 5th |
| Right fire (JK1 pin 4) | **51** | right header, 9th |
| Left fire (JK2 pin 4) | **48** | right header, 10th |
| +3.3 V | — | left header, 19th (or right header, 16th) |
| GND | — | left header, 20th (or right header, 2nd / 15th) |

Position **4 on the left header is pin 85, which is skipped**: it is brought
out but shared with the microSD slot, as is pin 80. Do not use either while a
card is in.

The MCP3008's `VDD`, `VREF` and `AGND`/`DGND` go to the same 3.3 V and ground
as the pots. Put the 100 nF across `VDD`–`DGND` right at the chip.

### The whole header, for reference

Reading each header from the top (USB-C end), with what this design uses:

**Left:** `73`✱ `74`✱ `75`✱ 85⚠ `77`✱ 15 16 27 28 25 26 29 30 31 17 20 19 18 3V3 GND

**Right:** 5V GND 76 80⚠ 42 41 56 54 `51`✱ `48`✱ 55 49 86 79 GND 3V3 72 71 53 52

✱ = joystick interface  ⚠ = shared with microSD, leave alone

Pins 55, 49 and 79 are the only ones still free.

## How the HDL reads it

`src/io/joystick_adc.v` round-robins channels 0–3 in 24-clock MCP3008 frames at
844 kHz — all four axes in about 150 µs, which is three orders of magnitude
faster than anything reads them. The top **seven** bits of each 10-bit
conversion reach the comparator; see below for why it is not six.

The fire buttons are plain FPGA inputs rather than spare ADC channels. That is
how real hardware does it — momentary contacts straight onto PIA0 PA0 and PA1,
in parallel with keyboard matrix rows 0 and 1 — and it also means you can test
them with a meter. They get a 2 ms glitch filter, which a real CoCo does not
have; a bouncing contact there costs a spurious keypress as well as a double
shot.

> **A Deluxe Joystick's button doing nothing is a missing ground wire**, not a
> logic fault: it returns through the connector **shell**, not through pin 3.
> A real CoCo's socket shell is bonded to the chassis, so it works there and
> does nothing on a breadboard whose shield lugs are floating — while its axes,
> and a standard 26-3008's button on the same socket, both work fine. Ground
> the socket's shield lugs (wires 19a and 24a in the wire list below). With a
> meter: hold the button and look for continuity between the plug's shell and
> pin 4; on a 26-3008 that continuity is between pin 3 and pin 4 instead.

### Seven bits against the DAC's six

The pot is a divider across the whole supply; the DAC's full-scale code is
63/64 of its reference. So on real hardware a stick pushed hard over sits
**above** even DAC code 63, and the comparator is still high there.

Six bits on each side made that impossible. The last trial of a successive
approximation is "is the stick above 63", `63 > 63` is false, and the top code
could never come back: every axis stopped at **62**. Colour BASIC's `JOYSTK`
never showed it — 62 out of 63 looks like a stick that is not quite at the end
— but a game that tests for the end of travel saw the stick as not there.
**Downland would not move right**, and the same edge was missing on every other
axis of every other game that reads it that way.

So the stick carries a seventh bit and the DAC is shifted up to meet it:

```verilog
    wire [6:0] dac_hi = {dac, 1'b0};
    ...
        else        cmp_r <= (axis > dac_hi);
```

`127 > 126` is true, the top code comes back, and nothing else moves: a centred
stick still converges on 31/32 and a stick at the bottom on 0.

`tools/joystick_edge_test.py` measures it rather than arguing it: the cart runs
with the fire button held and the stick pushed fully one way, and the machine's
RAM is compared against the same run centred. Downland, hard right, four
seconds — **old reading 1 byte changed, new reading 239**. Hard left, 240 bytes
either way, so nothing about the other end moved.

The converter's own top 3% and bottom 3% are pulled to the stops in
`joystick_adc.v`. A real pot's wiper reaches the rail at the end of its track,
but a converter has offset and gain error, a DIN plug has contact resistance,
and the Deluxe's trim levers shift the whole travel — without that, reaching
the top code needs 99.2% of full scale and "hard right" quietly reads 62
again. Inside the travel the reading is untouched.

A USB gamepad's six-bit axes are doubled on the way in, with 63 mapped to 127
rather than 126, for the same reason.

### Comparator polarity

`coco_joystick` drives PA7 high when the axis value exceeds the DAC value,
which is the sense the successive-approximation loop expects. If the sticks
read inverted or pinned at an extreme, flip the comparison in
`src/io/coco_joystick.v`.

Test it with:

```basic
10 PRINT JOYSTK(0), JOYSTK(1), JOYSTK(2), JOYSTK(3)
20 GOTO 10
```

Centred sticks should read near 32, and each axis should sweep 0–63 end to end.
`JOYSTK(0)` must be read first in a group — Colour BASIC samples all four axes
on that call and the other three return the cached values.

Fire buttons show up as `PEEK(65280)`: bit 0 low for the right button, bit 1
low for the left.

```basic
10 PRINT PEEK(65280) AND 3
20 GOTO 10
```

## Point-to-point wire list

Every connection, one line each: 26 wires and 6 caps. Header positions are
counted from the **USB-C end** of each header.

> **Ground the socket's shield lugs** (wires 19a and 24a). This was missing
> from this list until 2026-09-11 even though the PCB has always grounded them,
> and it is not cosmetic: **not every joystick returns its fire button through
> pin 3.** A Tandy Deluxe Joystick whose switch returns through the connector
> shell instead works perfectly on a real CoCo — whose socket shell is bonded
> to the chassis — and does nothing at all on a breadboard with the lugs
> floating, while its axes and a standard 26-3008's button both work fine.
> That is a genuinely confusing fault and the fix is one wire.

**Power rails**

| # | From | To |
|---|---|---|
| 1 | Left header position 19 (3V3) | breadboard + rail |
| 2 | Left header position 20 (GND) | breadboard − rail |

**MCP3008 power and unused channels**

| # | From | To |
|---|---|---|
| 3 | MCP3008 pin 16 (VDD) | + rail |
| 4 | MCP3008 pin 15 (VREF) | + rail |
| 5 | MCP3008 pin 14 (AGND) | − rail |
| 6 | MCP3008 pin 9 (DGND) | − rail |
| 7–10 | MCP3008 pins 5, 6, 7, 8 (CH4–CH7) | − rail |

**SPI** — note position 4 is skipped, it is FPGA pin 85 and belongs to the
microSD slot

| # | From | FPGA pin | To |
|---|---|---|---|
| 11 | Left header position 1 | 73 | MCP3008 pin 10 (CS/SHDN) |
| 12 | Left header position 2 | 74 | MCP3008 pin 13 (CLK) |
| 13 | Left header position 3 | 75 | MCP3008 pin 11 (DIN) |
| 14 | Left header position 5 | 77 | MCP3008 pin 12 (DOUT) |

**Joystick 1, right stick** — right header position 4 is pin 80, also microSD

| # | Wire | To |
|---|---|---|
| 15 | yellow | MCP3008 pin 1 (CH0) |
| 16 | green | MCP3008 pin 2 (CH1) |
| 17 | black | − rail |
| 18 | white | + rail |
| 19 | red | Right header position 9 (FPGA pin 51) |
| 19a | **socket shield lug(s)** | **− rail** |

**Joystick 2, left stick**

| # | Wire | To |
|---|---|---|
| 20 | yellow | MCP3008 pin 3 (CH2) |
| 21 | green | MCP3008 pin 4 (CH3) |
| 22 | black | − rail |
| 23 | white | + rail |
| 24 | red | Right header position 10 (FPGA pin 48) |
| 24a | **socket shield lug(s)** | **− rail** |

**Caps**

| # | Cap | From | To |
|---|---|---|---|
| 25 | 100 nF | + rail | − rail, beside the chip |
| 26–29 | 100 nF | MCP3008 pins 1, 2, 3, 4 | − rail |
| 30 | 1 µF | MCP3008 pin 15 | − rail |

Cap 25 is the VDD decoupling. It wants to be across pins 16 and 9, but those
are at **opposite ends of the top row**, 18 mm apart, so bridging them directly
needs long stretched legs -- which defeats the point of a decoupling cap.
Pin 16 already reaches the + rail on wire 3 and pin 9 the − rail on wire 6, so
putting it across the rails next to the chip is the same two nodes with a
shorter loop.

> **A decoupling cap reads as a short on a continuity tester.** The meter's own
> current flows through it until it charges, so the beeper sounds. That is a
> working capacitor, not a fault. Use resistance mode instead and watch the
> number *climb* toward open; a real short sits at 0 Ω and never moves. To be
> certain, lift one leg and measure again.
>
> The 1 µF on VREF is the one part here that can short for real: an
> electrolytic fitted backwards conducts. Stripe to the − rail.

### Identifying the joystick wires with a meter

The colours above are the service manual's, for genuine Tandy sticks. Repaired
cables and clones vary, and the pots make the wires self-identifying. On ohms:

- **~50 kΩ and constant as the stick moves** — the supply pair, white and
  black. It reads 50 k rather than 100 k because the two pots sit in parallel
  across it.
- **Varies 0–100 kΩ with left/right** — the X wiper, yellow.
- **Varies with up/down** — the Y wiper, green.
- **Open, and 0 Ω while fire is held** — the button wire, red. *The supply wire
  it shorts to is ground, so that one is black* and the other is white.

That last test is what separates black from white without guessing. Swapping
them is not damaging -- both axes simply read inverted, `3F` where `00` is
expected -- but it is confusing to debug. Nothing in this circuit can damage
anything as long as white reaches the 3.3 V rail and never the 5 V pin.

## Staged bring-up

Each stage has a check that fails loudly, so a fault is found where it is made
rather than at the end with everything connected.

### Stage 0 -- confirm the header numbering

Positions here are counted from the **USB-C end**. This is now confirmed
against *Sipeed Tang Nano 20K Datasheet v1.3*, page 5, which lists both headers
in order with the USB-C connector at the top:

**Left:** 73 74 75 85 77 15 16 27 28 25 26 29 30 31 17 20 19 18 3V3 GND
**Right:** 5V GND 76 80 42 41 56 54 51 48 55 49 86 79 GND 3V3 72 71 53 52

It also agrees with two pins already proven on this board: pin 31 (keyboard
bridge serial, left position 14) and pin 49 (reset button, right position 12).
Counting from the USB-C end to the bridge's TX wire should reach fourteen; if
it reaches seven, the board in front of you is not counted the way the
datasheet draws it and everything below is mirrored.

Board dimensions from the same datasheet, page 6: **54.04 x 22.55 mm**, headers
2x20 at **2.54 mm** pitch.

### Stage 1 -- power rails only

3V3 from position 19 and GND from position 20 to the breadboard rails.
**Check: 3.3 V across the rails.**

Then probe the + rail at the end furthest from the wire. **Many breadboards
have a hidden break in the middle of each power rail**; if that end reads 0 V,
bridge the halves with a jumper. It is the most common breadboard fault there
is and it looks exactly like a dead circuit.

### Stage 2 -- chip in, power only, no caps

Notch left, pin 1 bottom-left, straddling the centre channel. VDD (16) and
VREF (15) to +, AGND (14) and DGND (9) to −.

**Check: 3.3 V measured at the legs**, pin 16 to pin 9 -- not at the rail.
MCP3008 legs come splayed from the factory and ride up out of the holes, and
measuring at the rail cannot see that.

Leaving the caps out until stage 5 keeps a charging capacitor from being
mistaken for a short.

### Stage 3 -- probe the FPGA before connecting to it

With nothing yet attached to them, the four header holes read:

| Hole | FPGA pin | Expect |
|---|---|---|
| position 1 | 73 CS | ~0.8 V |
| position 2 | 74 CLK | ~1.2 V |
| position 3 | 75 DIN | ~0.3 V |
| position 5 | 77 DOUT | 3.3 V |

The FPGA converts continuously whether or not a chip is fitted, so a DMM sees
the average of a square wave. **What matters is that they are not 0 V or
3.3 V**, not the exact figure -- cheap meters filter differently. DOUT is the
exception: it is an input with a pull-up, so a steady 3.3 V is correct there.

A flat rail on CLK means the numbering is wrong or the pin is not what it is
thought to be, and there is no point wiring further.

### Stage 4 -- the four SPI wires

Position 1 → chip pin 10, position 2 → pin 13, position 3 → pin 11,
position 5 → pin 12. Count 1, 2, 3, *skip*, 5; and note DIN/DOUT cross over.

**Check: `SR` reads `A` and `NB` stops climbing.**

`J0`-`J3` show unstable junk at this stage because the analogue inputs are
floating. That is the ADC genuinely converting, not a fault.

This is the checkpoint that matters -- everything after it is analogue.

### Stage 5 -- caps and unused channels

100 nF across the rails beside the chip, 1 µF from pin 15 to −, stripe toward
−, and CH4-CH7 (pins 5-8) to −. **Check: `SR` still `A`.**

### Stage 6 -- one axis

Right stick: yellow → CH0, 100 nF CH0 to −, black → −, white → +.
**Check: `J0` sweeps 00 to 3F, centred near 20.**

**If you are testing with a Deluxe Joystick (26-3012/A/B), set both underside
mode switches away from `FREE` first.** In free-floating mode the lever does
not return to centre, so "centred near 20" is not a test of anything — the
axis reads wherever you last left the stick, which looks identical to a stuck
channel. Hold the stick at a corner to move those switches; the manual warns
that flicking them with the lever upright jams it there. With centring on, the
two trim levers on the stick housing are what you use to land the resting
value exactly on `20`.

### Stage 7 -- the rest

Green → CH1, the second stick to CH2/CH3 with its caps, then the two fire
wires to right-header positions 9 and 10. Count those from the reset button's
wire on pin 49, which is position 12: two holes toward the USB-C end is pin 48
(left fire) and three is pin 51 (right).

If the keyboard starts typing by itself once the fire wires go in, DIN pins 3
and 4 are swapped. The buttons sit in parallel with keyboard matrix rows 0 and
1, exactly as on real hardware, so a button held permanently down also jams a
key down.

### Checking it from BASIC

`PEEK(65280)` reads `$FF00`, PIA0 port A, which is:

| bit | meaning |
|---|---|
| 0 | keyboard row 0 **and** JK1 (right) fire, active low |
| 1 | keyboard row 1 **and** JK2 (left) fire, active low |
| 2-6 | keyboard rows 2-6 |
| 7 | the joystick comparator |

So with no keys pressed the low seven bits read `$7F`, and bit 7 follows the
comparator. Pushing the stick to the end that puts the wiper below the DAC's
current value gives bit 7 = 0:

| stick | no button | fire held |
|---|---|---|
| toward the low end | **127** | **126** |
| toward the high end | **255** | **254** |

126 and 254 are JK1's button on bit 0. JK2's is on bit 1, so it gives 125 and
253 instead.

**If the button only sometimes registers, that was a bug, fixed 2026-09-09.**
The fire buttons were selected by `adc_valid`:

```verilog
assign btn_right_n = adc_valid ? adc_btn_right_n : ~(pad_present & pad_a);
```

so whenever the ADC was unhappy the button reported *released* while it was
being held -- `PEEK` at the wrong moment returned 127 instead of 126. And
`valid` used to clear on a **single** glitched SPI frame, taking four good
frames to come back, so one bad jumper-wire moment opened a 150 us window.
`dbg_bad` being a rate rather than a flag was always the clue that isolated
bad frames happen.

The buttons are on their own FPGA pins and have nothing to do with the ADC.
They are now read directly and combined as what they physically are -- two
switches on one PIA input, so parallel contacts, ANDed active-low:

```verilog
assign btn_right_n = adc_btn_right_n & ~(pad_present & pad_a);
```

`valid` also now needs four *consecutive* bad frames before it drops, the same
margin used to declare the ADC present, so a single glitch no longer yanks
every axis to centre either.

### Only fitting one joystick

Unused channels must be driven to something. Once the MCP3008 answers,
`adc_valid` goes high and **all four** axes come from it, including any with
nothing connected -- so an unwired channel does not give the centred value an
absent ADC used to. With only a reservoir cap to ground it sits near **zero**,
which reads as the stick jammed hard left and hard up. A game that polls JK2
-- and plenty of CoCo titles use JK2 for player one -- takes that as an input
the moment it loads, and starts instead of waiting.

There was a no-parts fix, SETTINGS -> `JOYSTICK PORTS WIRED`, which made the
FPGA substitute centre for JK2's axes. It was removed on 2026-09-29 (settings
bit 7 is retired): every board has both sockets, and the setting was more
often the cause of a dead left port than the cure for a floating one. Both
ports are always read.

**The fix**, if a game is thrown by the empty port: **two independent
dividers**, one per channel.

```
  + rail ──┬── 1M ──┬── 1M ──┬── − rail
           │        └── CH2  │
           │                 │
           ├──── 1M ──┬── 1M ─┘
                      └── CH3
```

One divider with its midpoint on **both** channels -- which is what this
document showed until 2026-09-09 -- shorts Joy 2 X to Joy 2 Y. Harmless while
both are unused, and a hard short between the two wipers the moment a stick is
plugged into JK2.

1 MΩ rather than 10 kΩ so that a joystick actually plugged in is barely
loaded: a 100 kΩ pot presents at most 25 kΩ, against which a 500 kΩ source is
nearly nothing. With 10 kΩ the divider wins and the pot barely moves the
reading.

Grounding them instead is simpler but leaves that port reading 00, a stick
jammed to one corner, which a game polling the left port would act on. Keep
the 100 nF caps either way.

## Confirmed working

Brought up on 2026-09-08 by the staged procedure above: all four channels read,
both fire inputs register, `SR:A` with `NB` frozen. The faults found on the way
were not in the circuit design -- the earlier "short" was the decoupling
capacitor charging under a continuity tester, which is what a working capacitor
does.

## Bring-up on a breadboard

> **The readout this section was written around is gone.** `SETTINGS → JOYSTICK
> TEST` put a live view of every signal in the joystick path on the status row
> — axis values, the shift register's null bit, a bad-frame rate, the raw
> conversion, the comparator. It was built for bringing an MCP3008 up on a
> breadboard, and it has served that purpose: the ADC is on a fabricated board
> now. It was removed because the diagnostic pages themselves are compiled out
> (the design sits at 92% of the CLS), which left the row switching on and
> then drawing nothing — while also blanking the image name that shares those
> columns.
>
> What replaces it for everything a user needs is four numbers from BASIC:
>
> ```basic
> 10 PRINT JOYSTK(0);JOYSTK(1);JOYSTK(2);JOYSTK(3):GOTO 10
> ```
>
> Those are the same six-bit values the comparator sees, 0 to 63, centre 32.
> A stick that moves here is wired; one that does not is not. The fields below
> are kept because they document what each signal in the path *means*, and
> because the page's source is kept in `coco2-backup/` if a future bring-up
> needs it back. (The other diagnostic pages were removed from the RTL on
> 2026-09-29.)

| Field | Means |
|---|---|
| `J0`–`J3` | the six-bit axis values reaching the comparator, `00`–`3F`. These are exactly what `JOYSTK()` returns. Centred sticks sit near `20`. |
| `SR` | where they come from — `A` MCP3008 answering, `P` USB gamepad, `-` neither, so centred |
| `FB` | fire buttons, four states each — see below |
| `NB` | frames whose null bit came back wrong, saturating at `FFF` |
| `RW` | the last conversion at full 10-bit width, `000`–`3FF` |
| `DA` | the CPU's side: DAC trial value, selected axis, comparator bit |

Work through it in that order:

1. **`SR` reads `-` and `NB` climbs to `FFF`.** The FPGA is talking and getting
   nothing back. Power and the four SPI wires — see below.
2. **`SR` reads `A` but `NB` is still climbing.** Intermittent connection.
   A breadboard row that only sometimes grips a DIP leg does this; so does a
   long unshielded `CLK` run next to `DOUT`.
3. **`SR` reads `A`, `NB` has stopped, but an axis does not move.** That
   channel's wiper is not reaching the chip. `RW` tells you whether the ADC is
   converting anything at all.
4. **`FB` stays `--` on a press.** The fire buttons are plain FPGA pins, not
   ADC channels, so they work with the MCP3008 removed entirely. `--` means
   the pin itself never went low: pin 51 / pin 48, or the DIN pin 4 wiring.

   **If one joystick's button works and another's does not, check the shield
   lugs first** — see the note at the top of the wire list. A switch that
   returns through the connector shell needs them grounded; one that returns
   through pin 3 does not, which is why two sticks can behave differently in
   the same socket.
   (DIN pins 3 and 4 swapped ties the input to ground permanently instead,
   which reads as *stuck pressed*.)

   **`FB` showing a lowercase `r` or `l` is a different fault entirely** — see
   the next section.
5. **`DA` never moves.** That is normal until something calls `JOYSTK`. It is
   there to prove the CPU side when the ADC side already looks right.

`NB` counting up a little and then stopping is expected, not a fault: it counts
the frames sent while the chip was still powering up.

### Reading `FB`: four states, not two

`FB` shows the FPGA pin *and* the debounced value the CPU actually gets, which
are not the same thing:

| | meaning |
|---|---|
| `-` | pin high, nothing pressed |
| `R` / `L` | pin low and the press registered — this is what PA0/PA1 carry, and what a game sees |
| `r` / `l` | **pin is low but the filter rejected it.** The stick is fine; the contact is not |
| `?` | debounced low while the pin is high — the line is being held by the gamepad OR, not by this socket |

The lowercase state is the one worth knowing about. A worn or dirty fire
button does not close cleanly; it chatters, and if none of its make periods
lasts longer than the press threshold the press is not merely delayed, it is
**discarded**. The button then does nothing at all while metering fine and
working on a real CoCo, which has no debounce whatsoever.

The filter is asymmetric for that reason: **200 µs to accept a press, 2 ms to
accept a release.** The short attack is still a thousand times longer than any
noise glitch a breadboard wire picks up, so it throws those out, while being
far shorter than the make period of even a badly worn switch. The long release
is the half that does the real work — once a press is latched the output is
held low across the entire bounce, which suppresses double shots and phantom
keypresses on rows 0 and 1 *better* than a symmetric filter did, because the
output no longer oscillates during chatter.

If you see `r` or `l`, clean the switch first: contact cleaner, or just work
the button a few dozen times to wipe the contact. If it persists, lower
`ATT_US` in `src/io/joystick_adc.v` — it is a parameter so that a stick which
needs a shorter threshold can have one.

### Breadboard layout

The MCP3008 is a DIP-16, so it straddles the centre channel with eight legs
each side. Looking down with the notch to the left, pin 1 is bottom-left:

```
            MCP3008  (notch left)
        CH0  1 ---u--- 16  VDD    -> +3.3 V
        CH1  2       15  VREF     -> +3.3 V
        CH2  3       14  AGND     -> GND
        CH3  4       13  CLK      -> FPGA pin 74
        CH4  5       12  DOUT     -> FPGA pin 77
        CH5  6       11  DIN      -> FPGA pin 75
        CH6  7       10  CS/SHDN  -> FPGA pin 73
        CH7  8        9  DGND     -> GND
```

Build it in this order. The readout the steps refer to is gone (see above);
`PRINT JOYSTK(0)` covers the axes, and for the rest this is a record of
what to look at if the page is ever rebuilt from the backup:

1. **Power only.** `VDD` and `VREF` to the 3.3 V rail, `AGND` and `DGND` to
   ground, one 100 nF across pins 16 and 9 with its legs as short as you can
   get them, 1 µF from pin 15 to ground. Tie `CH4`–`CH7` (pins 5–8) to ground.
2. **The four SPI wires.** `SR` should now read `A` and `NB` should stop
   climbing, with every axis at `00` because the inputs are floating near
   ground.
3. **One axis.** JK1 pin 1 to `CH0`, 100 nF from `CH0` to ground. `J0` should
   sweep as you move the stick.
4. **The rest of the axes**, then the two fire buttons.

Take 3.3 V and ground from the header once each and run them to breadboard
power rails rather than daisy-chaining — the pots draw a steady 33 µA each,
which is nothing, but the ADC's sample-and-hold wants a solid ground.

> **The 3.3 V rail is the only one to use.** The Tang Nano brings out 5 V on
> the right header, pin position 1. Do not feed it to the pots or the ADC.
> The pot is a ratiometric divider, so 3.3 V gives an identical digital code,
> and 5 V on a 3.3 V ADC input risks the ADC and the FPGA behind it.

### If all four axes sit at 32 and never move

That is the no-ADC fallback, not a wiring fault in the pots. The FPGA decides
the MCP3008 is absent when the null bit in its reply comes back as `1`, which
is what the input's pull-up gives with nothing driving it. Check `CS`, `CLK`,
`DIN` and `DOUT` first — especially that `DOUT` reaches pin 77 and not pin 85,
which is the easy mistake given they are adjacent on the header.
