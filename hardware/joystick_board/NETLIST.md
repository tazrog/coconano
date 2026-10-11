# CoCo 2 joystick board — connections

One board carrying the Tang Nano 20K, the Pico keyboard bridge, the MCP3008
and two joystick ports, replacing the breadboard.

This file is the **design**: every net, and the reasoning behind it. For
assembling one, see [`docs/build_guide.md`](../../docs/build_guide.md).

**100 x 55 mm.** The height is not a free choice: the Tang Nano is 54.04 mm
long with HDMI at one end and USB-C at the other, and both have to reach a
board edge, so the board is as tall as the module and no taller. Everything
else is arranged around that.

**REV 2 (2026-09-27)** adds **one M3 mounting hole**, H1: 3.2 mm, plated, on
`GND`, 6.4 mm pad, at (52.9, 27.5), on the board's centre line. The true centre
(50, 27.5) is the Nano's east header row, so the hole sits in the gap between
the Nano's courtyard (x 49.84) and the MCP3008 socket's (x 55.98). Its
courtyard is redrawn at 3.0 mm radius, the size of an ISO 7045 pan head (the
widest common M3) plus 0.2 mm, instead of the library's washer-sized 6.9 mm
circle. So use **no washer on top**: the head bears on the ground pad. Four
corner holes were tried first; every corner is taken, which made the board
114 mm wide, and the owner chose to stay at 100 mm to save cost. The
silkscreen carries `CoCo2 Nano by tazrog` and `PCB REV 5  2026-10-11`
(`BOARD_NAME`, `BOARD_REV` in `build_pcb.py`).

Left to right: **Pico**, micro-USB overhanging the **south** edge (silk
`micro-USB this end`); **Tang Nano**,
HDMI overhanging the north edge and USB-C the south; then the **MCP3008** with
the two **DIN sockets** flush on the north edge above it. The **reset button**
is a right-angle tactile at the south-east corner with its plunger out of the
south edge, and **J4**, a 1x2 2.54 mm header just west of it, takes an
optional off-board reset button in parallel. (REV 3, 2026-09-28: J4 added.
REV 5, 2026-10-11: the silk `micro-USB this end` inside the Pico's outline,
because a Pico fitted the wrong way round puts 5 V on GP0.) The board is powered from the **Tang Nano's
own USB-C**; there is no separate inlet. Both modules are on
1x20 female headers and lift out; nothing is soldered to either.

Tang Nano pad numbers below are **header positions counted from the USB-C
end**, which is how `docs/joysticks.md` numbers them and how the Sipeed
datasheet v1.3 (p.5) lists them.

- **East header** (pads 1–20): 73 74 75 85 77 15 16 27 28 25 26 29 30 31 17 20 19 18 3V3 GND
- **West header** (pads 21–40): 5V GND 76 80 42 41 56 54 51 48 55 49 86 79 GND 3V3 72 71 53 52

## Power

**The board is powered from the Tang Nano's own USB-C.** There is no separate
inlet: the 5 V header pin, the Schottky and the breakout module that used to
sit under the Pico are all gone, and with them the only part on this board
that ever lived underneath another one. Both DRC courtyard rules are back to
`error` as a result.

**The Pico is powered from the board too**, on the `PICO_5V` net: Nano pad 21
(5 V) to Pico pad 40 (VBUS). Grounds are common; the 3.3 V rails are **not**
tied — two regulators fighting is exactly what that would be — and everything
else on this board runs from the Nano's 3V3.

### VBUS, not VSYS, and no diode

`tools/pico/README.md` is explicit about the pin and about why:

> The keyboard plugs into the Pico's micro-USB socket through an OTG adapter.
> On a stock Pico, pin 40 (VBUS) is wired straight to that socket's VBUS, so
> feeding 5 V in there is what powers the keyboard. **If you power the Pico
> from its own USB port instead, it is a device, not a host, and no keyboard
> will be seen.**

So VSYS is the wrong pin — it runs the Pico but supplies nothing to the
keyboard — and the Pico's micro-USB carries the **keyboard**, not power.

No series diode either. Nothing else drives VBUS: the OTG keyboard is a load,
not a source, so there are no two supplies to keep apart, and a Schottky would
only take 0.3 V off the keyboard's rail for nothing.

`PICO_5V` routes as 33 mm of 0.3 mm track, mostly on the back layer along the
south edge under both modules. That is about 55 mΩ, so 27 mV at half an amp;
0.3 mm of 35 µm outer copper carries roughly 1.7 A for a 10 °C rise, better
than three times the margin a Pico and a keyboard need.

### The Nano's USB-C now feeds everything

The Nano, the ADC, the joystick ports, the Pico **and the keyboard**. A keyboard
is entitled to ask for 500 mA by specification; most want 20–100 mA. If a
particular one browns the board out, that is the thing to suspect first.

### To reflash the Pico, lift it out of its socket

Both modules are on 1x20 female headers and neither is soldered. Plugging the
Pico's micro-USB into a PC while the board is powered would put the PC's VBUS
straight onto the Nano's 5 V rail — two supplies shorted. Lifting the Pico out
takes a moment and makes that impossible.

| Net | Goes to |
|---|---|
| `GND` | Nano pads 20, 22, 35; Pico pins 3, 8, 13, 18, 23, 28, 33, 38; U3 pins 9, 14 and 5–8 (CH4–CH7); J1/J2 pin 3 and both shield lugs; C1–C6 return; SW1 |
| `+3V3` | Nano pad 19 (3V3); U3 pin 16 (VDD) and pin 15 (VREF); C5, C6; **J1 pin 5 and J2 pin 5** |
| `PICO_5V` | Nano pad 21 (5 V); Pico pin 40 (VBUS) |

### No current limit on the socket supplies any more

R1 and R2 — 100 Ω in series with each socket's pin 5 — have been removed at
the owner's request, and pin 5 now goes straight to the 3.3 V rail.

They were there for two reasons. Tandy's own joystick manuals specify pin 5 as
*“Vcc, current-limited +5VDC”*, so a real machine does not hand a joystick
port an unlimited supply either; and more practically, they meant that if the
socket's hole-to-contact numbering turned out to be the other convention, the
rail landing on the fire switch was 33 mA rather than a dead short across the
Nano's regulator.

**That second protection is gone, so buzzing the sockets out before soldering
is no longer optional.** The procedure is below. Fitting them costs 0.2% of
full scale — an eighth of one count out of 64 — if you change your mind.

## Headphone output

FPGA **pin 86** (Nano pad 33) is a 1-bit sigma-delta carrying the same 48 kHz
stream HDMI gets. It needs a two-pole filter and a coupling capacitor before it
meets a headphone; `docs/headphones.md` has the measurements and the breadboard
version. The board now carries that network on the **east edge**.

The refs here are **not** the refs in that document, because `C1`-`C6` on this
board are already the ADC's capacitors:

| docs/headphones.md | this board | Value | What it does |
|---|---|---|---|
| R1 | **R10** | 220 Ω | first filter resistor; also limits pin current |
| R2 | **R11** | 220 Ω | second filter resistor |
| C1 | **C10** | 47 nF | first pole |
| C2 | **C11** | 220 nF | second pole |
| C3 | **C12** | 220 µF 16 V | DC block |
| R3 | **R12** | 1 kΩ | bleeds C12, defines the load with no plug in |
| JK | **J3** | PJ-307 | the socket |

| Net | Goes to |
|---|---|
| `AUD_RAW` | Nano pad 33 (pin 86); R10 pad 1 |
| `AUD_A` | R10 pad 2; C10 pad 2; R11 pad 1 |
| `AUD_B` | R11 pad 2; C11 pad 2; **C12 pad 1 (+)** |
| `PHONES` | C12 pad 2 (−); R12 pad 1; **J3 pads 2, 3, 4 and 5** |
| `GND` | additionally C10 pad 1, C11 pad 1, R12 pad 2, **J3 pad 1** |

### Why all four of J3's signal pins are on one net

The PJ-307's own internal schematic (bottom right of
`parts/headphone_jack.png`) settles this. Pin 1 is the long sleeve bar. Pins 2
and 3 are one contact and its break switch, bridged inside the plain PJ-307;
pins 4 and 5 are the other pair, likewise bridged.

This circuit ties tip to ring anyway — the source is mono, so both ears get the
same signal — so **all four go to `PHONES` and which pair is tip and which is
ring stops mattering.** That was the only thing about this part that could not
be read off the drawing with certainty, and wiring it this way removes the
question rather than answering it with a guess. The break switches end up on
the signal too, which is harmless: with contact and switch on one net the
switching does nothing, and no plug-detect is wanted here.

### C12 is the only polarised part on this board

**Pad 1 is +, and it is the WEST pad** — the rounded-square one, toward R12 and
the Tang Nano; pad 2, the − and the stripe, is the east one, toward C11 and the
board edge. Electrically pad 1 is on `AUD_B`, the R11/C11 node, which sits at
about 1.65 V while the machine runs; the jack side is at 0 V. (This used to say
pad 1 "faces R11/C11". It is on their *net*, but physically they are to its
east, on the stripe's side — read as a direction, that was backwards.) Fitted the other way round the capacitor
takes 1.65 V of reverse bias.

There is no extra `+` on the silkscreen — the footprint's own polarity marking
is all there was room for. C12's body is 6.8 mm across with R12 to its west,
C11 to its east and C10's row above, and every position clear of all three fell
inside one of their silkscreens.

### J3's footprint is a real PJ-307

`footprints.pretty/PJ-307_Horizontal.kicad_mod`, drawn from the manufacturer's
drilling plan in `parts/headphone_jack.png`. It briefly carried a CUI
SJ1-3533NG pattern because the KiCad library has no PJ-307 — a **3**-pin
footprint standing in for a **5**-pin part, which would have been a scrap
board. Every dimension in it comes off that plan:

| feature | |
|---|---|
| terminals | five 1.5 × 0.8 mm blade slots — one at x = 3.5, four at x = 8.5 |
| across the body | 2.5 mm centres at −5, −2.5, 0, +2.5, +5 (10 mm span) |
| locating holes | five ⌀1.2 mm, **no net** |
| datum | x = 0 is the mounting-flange face; the barrel protrudes toward −X |
| body | 12 mm wide × 11 mm deep, ⌀6 barrel |

Three views agree independently, which is why this is trusted where the DIN
socket was not: the drilling plan's `1 / 2.5 / 5` chain gives the two terminal
depths, the **side** view dimensions the same pair as `3.5` and `8.5`, and the
**front** view shows five pins spanning `10` mm on `5` mm inner centres.

None of the five ⌀1.2 holes is numbered on the plan, and the internal schematic
has exactly five terminals — so all five are mechanical and carry no net. One
of them sits between terminals 3 and 4 on the centre line; the `PHONES` copper
weaves around it, and KiCad's hole-clearance checks pass.

**Still worth two minutes with calipers before ordering boards** — check the
10 mm pin span and the 5 mm depth between the two terminal columns. That is
cheap, and it is the same lesson the DIN socket taught.

### The audio net has to cross the whole board

Pin 86 is on the Nano's **west** pad row and the jack is on the **east** edge,
so `AUD_RAW` is the longest net here. It only routes if it goes **third**,
straight after `GND` and `+3V3` — see the order comment in `build_pcb.py`.
Left until last it fails outright; put after `KBD_TX` it succeeds and takes
`ADC_DIN` and `ADC_DOUT` down with it.

## The hum, and why it is not fixed on this board

With the headphone network fitted there is a faint hum, and the cause is the
power topology described above: **the Nano has its own USB-C and the Pico has
its own micro-USB, and the grounds are common.** Two mains-referenced supplies
joined at one point is a ground loop, and the audio return shares that point.

**This is fixed on the board now**, by the `PICO_5V` net above: with the Pico's
own USB no longer supplying anything, there is one mains-referenced supply
instead of two and the loop the headphone return was sitting in is gone.

Two earlier pieces of advice here were wrong and are worth recording as wrong,
because both would have left you with no keyboard:

- It said to feed **VSYS (pin 39)**. VSYS runs the Pico but supplies nothing to
  the keyboard; VBUS (pin 40) is the pin that does.
- It said to **leave the Pico's micro-USB unplugged**. That socket is where the
  keyboard plugs in, through the OTG adapter. Unplugging it is unplugging the
  keyboard.

It also said a Schottky was needed to stop VBUS backfeeding. With the Pico's
USB carrying a keyboard rather than a supply there is nothing to backfeed, so
the diode is gone and the keyboard gets the full 5 V.

Still worth knowing, if a hum survives all this: keep the headphone ground
**short and separate**. Nano pad 35 is a ground two positions from pad 33,
which is why the network's return goes there and not to the nearest convenient
pour.

## SPI to the ADC

| Net | Nano | FPGA pin | MCP3008 |
|---|---|---|---|
| `ADC_CS` | pad 1 | 73 | pin 10 CS/SHDN |
| `ADC_CLK` | pad 2 | 74 | pin 13 CLK |
| `ADC_DIN` | pad 3 | 75 | pin 11 DIN |
| `ADC_DOUT` | pad 5 | 77 | pin 12 DOUT |

Pad 4 is FPGA pin 85 and is **not connected** — it is shared with the microSD
slot.

## Joystick axes

The sockets are **6-pin DIN 45322**: five contacts on a 240° arc at 60°
spacing, plus a sixth at the centre of the circle. A 5-pin DIN 41524 (MIDI)
socket will **not** accept a CoCo joystick plug — the arcs differ.

This is now settled from Tandy's own drawings rather than inferred. Both
Deluxe Joystick owner's manuals print a *Joystick Controller Jack Pinouts*
figure on their specifications page, and the two-button manual's is drawn to
scale. Measuring it (ring detection on a 900 dpi render, angles taken about
the centre contact) gives five contacts at a mean radius of 208 px with only
2.0% spread, at 36.9°, 145.2°, 214.6°, 271.3° and 326.4°:

| | measured | DIN 45322 (240°) | DIN 41524 (180°) |
|---|---|---|---|
| contact-to-contact gap | **62.9°** | 60° | 45° |
| the vacant gap | **108.2°** | 120° | 180° |
| RMS angle error, best-fit | — | **4.55°** | 23.7° |

So 240°, decisively. The one-button manual's figure shows the same five arc
contacts with the centre one simply absent — that is the whole difference
between a one-button and a two-button stick — which is why **both generations
plug into this socket**.

### The footprint's two shield lugs

The two pins nearest the board edge, `E1` and `E2`, are the socket's metal
shield lugs, both on `GND`. They are **10.0 mm apart**, centred on the socket
at ±5.0 mm and 2.5 mm in from the edge. The footprint first had them 5.0 mm apart
(±2.5 mm), which the real socket does not fit; corrected 2026-09-26 against the
part in hand. Nothing else moved in that change: the routing, the net list
and the drill count (160 plated, 5 unplated) stayed the same. The pin swap
below, the same day, rerouted the board.

### The pin functions

Straight off the Tandy specifications page, identical in both manuals:

| Pin | Function |
|---|---|
| 1 | Comparator Input (Right-Left) — X wiper |
| 2 | Comparator Input (Up-Down) — Y wiper |
| 3 | Ground |
| 4 | Fire button 1. High when open, low when closed |
| 5 | Vcc, current-limited +5 VDC |
| 6 | Fire button 2 (centre contact) |

Pin 4's "high when open" is why the FPGA fire pins are constrained
`PULL_MODE=UP` and the board fits no pull-up resistors: the switch is a
contact to ground and the pull-up belongs on the computer side, exactly as
here.

Pin 6 is wired **in parallel with pin 4**. The two-button Deluxe manual says
*“the black button does not function with the colour computer or the colour
computer 2”*, since a CoCo 2 has one button per port, on PIA0 PA0 and PA1. But
a Deluxe stick whose button sits on pin 6 would otherwise do nothing at all,
and two switches on one input are just parallel contacts.

### Hole numbers are not pin numbers — and Lumberg's data sheet settles it

**This was wrong until 2026-09-11 and is now fixed.** The `NETS` table assumed
Lumberg hole *N* was DIN 45322 contact *N*. It is not, and the board had ground
and the 3.3 V rail on the wrong contacts.

Lumberg publish the answer on page 2 of the
[0105 data sheet](../../../parts/Lumberg_0105_datasheet.pdf), under
*Pin configurations, solder side view*:

> DIN 45322, solder side, notch at the bottom: **2** top, **5** upper left,
> **4** upper right, **3** lower left, **1** lower right, **8** centre.

That diagram can be trusted, because the DIN 41524 one printed beside it
reproduces the standard MIDI solder-side layout — 3 5 2 4 1 left to right —
exactly. The same page carries the PCB drilling plan, whose hole numbers and
coordinates match this footprint pad for pad.

Read against Tandy's own jack drawing:

| Lumberg hole | Tandy pin | Function |
|---|---|---|
| 3 | 1 | X axis |
| 5 | 2 | Y axis |
| **2** | **3** | **ground** |
| 4 | 4 | fire |
| 1 | 5 | Vcc (+3V3 here) |
| 8 | 6 | fire 2 — paralleled with fire 1 |

**Corrected on the board, 2026-09-26.** The first production boards had the
mirror image: hole 1 = X, 3 = Vcc, 4 = Y, 5 = fire. A real stick showed it at
once: **moving it left reset the FPGA.** The board drove 3.3 V into the X pot's
*wiper*, and at full left the wiper reaches the pot's grounded end, a dead
short on the supply. No game saw either stick, and a breadboard wired from the
manual's socket diagram, which carried the same mirror, did the same until its
wires were reversed. Both pairs swap together, as a mirror must; hole 2
(ground) and hole 8 (centre) cannot move.

**Confirmed 2026-09-27** by the owner, with a real socket buzzed out on a
breadboard and a stick working on it: square pad (1) power, then 2 ground and
3 X along the same row; in the middle row 4, nearer the square, fire and 5 Y;
the single pad 8 tied to fire; the two edge lugs shield ground. That is the
table above exactly, and the Gerbers were checked against it pad by pad from
their own net attributes. (A stick whose plug was rewired for the first
boards failed on the first try, which briefly cast doubt on this. The
rewiring was at fault, not the table.)

**Part of this needs no mirror argument and is therefore certain.** The arc runs
**1–4–2–5–3** from the gap, so hole 2 is the *middle* of the arc, which is
Tandy's pin 3, ground. The old table had ground on hole 3 — an arc *end*, so
Tandy 1 or 5, the X wiper or Vcc — and 3.3 V on hole 5, an inner hole, so Tandy
2 or 4, the Y wiper or the fire switch. Wrong whichever way the drawings mirror,
and with R1 and R2 now removed there was nothing limiting the current.

What *did* rest on the mirror was which of {1, 3} is X versus Vcc, and which
of {4, 5} is Y versus fire. It went the wrong way first, and the table above is
the corrected, board-tested answer. Buzzing a socket before soldering is still
two minutes well spent.

The silkscreen legend is in the same numbers as the pads and the drilling
plan — `1=V+ 2=GND 3=X` / `4=FIRE 5=Y 8=FIRE2` — so nothing needs translating
at the iron.

### Buzzing it out

With a joystick plugged into the socket and a meter on the pads, the plug
identifies every contact for you. Do it in this order:

1. **Pins 3 and 5 (Tandy).** Exactly one pair of pads reads a *fixed* ~50 kΩ
   that does not change as you move the stick — the two pot rails, two 100 kΩ
   tracks in parallel. Call them A and B.
2. **Pin 4.** One pad reads open to everything, then drops to 0 Ω against
   either A or B the moment the red button is pressed.
3. **Pin 3 is whichever of A and B that was** — the fire switch is a contact to
   ground, which is what Tandy's "low when closed" means. The other is pin 5.
4. **Pins 1 and 2.** Of the two pads left, the one whose resistance to pin 3
   sweeps 0–100 kΩ as you move the stick **left and right** is pin 1, X. The
   one that sweeps with **up and down** is pin 2, Y.
5. **Pin 6** is the pad that stays open until the *black* button is pressed, on
   a two-button stick. On a one-button stick that contact is not fitted, so one
   hole reads open forever.

Correcting it, if it still needs correcting, is one edit to the `NETS` table in
`build_pcb.py` and a re-run — the routing is regenerated from scratch every
time.

### The axis nets

| Net | From | To | Cap |
|---|---|---|---|
| `JOY1_X` | J1 hole 3, Tandy pin 1 (yellow) | U3 pin 1 CH0 | C1 10 nF to GND |
| `JOY1_Y` | J1 hole 5, Tandy pin 2 (green) | U3 pin 2 CH1 | C2 10 nF to GND |
| `JOY2_X` | J2 hole 3, Tandy pin 1 (yellow) | U3 pin 3 CH2 | C3 10 nF to GND |
| `JOY2_Y` | J2 hole 5, Tandy pin 2 (green) | U3 pin 4 CH3 | C4 10 nF to GND |

## Fire buttons and panel reset

| Net | From | To | FPGA pin |
|---|---|---|---|
| `FIRE_R` | J1 holes **4 and 8** | Nano pad 29 | 51 |
| `FIRE_L` | J2 holes **4 and 8** | Nano pad 30 | 48 |

**Hole 8 — the centre contact, Tandy pin 6, fire button 2 — is wired in
parallel with fire 1.** A CoCo 2 has one button per port, so fire 2 is dead on
real hardware and this board originally left that contact on no net to match.
Faithful, and also useless: a Deluxe Joystick whose button sits on pin 6 then
does nothing at all. That is exactly the symptom seen on the bench — every axis
working on every stick, the standard joystick's button working, and only the
Deluxe's not.

It costs nothing. Two switches on one PIA input are parallel contacts, which is
what `coco_joystick.v` already models, and a one-button stick has no pin 6
fitted at all, so its centre contact just floats at the pull-up as before.
| `RESET_N` | SW1 pin 1 and J4 pin 1 (square); SW1 pin 2 and J4 pin 2 to GND | Nano pad 32 | 49 |

No pull-ups: those three FPGA pins are constrained `PULL_MODE=UP`.

SW1 is a **right-angle** tactile switch at the south-east corner, its plunger
facing out of the board edge so it can be pressed from outside a case. The
footprint draws its actuator toward -Y, so it is fitted turned through 180
degrees, and `build_pcb.py` checks that its pads ended up north of its body.

J4 is wired in parallel: a push button across its two pins resets the machine
exactly as SW1 does.

## Keyboard bridge

| Net | From | To | FPGA pin |
|---|---|---|---|
| `KBD_TX` | Pico pin 1 (GP0 / UART0 TX) | Nano pad 14 | 31 |

One wire only — nothing is sent back to the Pico.

## Decoupling

| Ref | Value | Across |
|---|---|---|
| C5 | 10 nF | U3 pin 16 (VDD) to GND |
| C6 | 1 µF | U3 pin 15 (VREF) to GND — **polarised if electrolytic, stripe to GND** |

Both sit 5 mm south of the DIP, on 6 mm centres. They cannot go on the ADC's
own 2.54 mm pin pitch: a 5 mm disc body is twice that wide, so side by side on
adjacent pins their courtyards overlap. 5 mm of trace to a decoupling cap is
of no consequence at 844 kHz.

The ADC's six ground pins (9, 14 and the unused CH4–CH7 on 5–8) are
**solid-connected** to the ground pour rather than thermal-relieved. Boxed in
at the west end of the DIP, one of them could only reach an island of copper
through its spokes; solid is also simply the better ground for an ADC.

## The empty second port

No resistors are fitted on this board. With a joystick in only one port the
other port's two channels float and read noise rather than centred: once the
MCP3008 answers, `adc_valid` is high and **all four** axes come from it, so the
FPGA's centred fallback no longer applies.

The fix is a divider parking the floating channels near mid-scale — but it
takes **two independent dividers**, one per channel. A single divider with its
midpoint on both CH2 and CH3 shorts X to Y, which is how the first draft of
this file had it.

Put them at the unused socket rather than on the board: two 1 MΩ from J2 pin 5
to J2 pins 1 and 2, and two more from those pins to J2 pin 3. Solder them into
the back of the DIN socket you are not using, or leave J2 unpopulated and add
them when you fit it. 1 MΩ rather than 10 kΩ so that a joystick actually
plugged into J2 is barely loaded: a 100 kΩ pot presents at most 25 kΩ, against
which a 500 kΩ source is nearly nothing.

Leave them out if both ports are always occupied — a real CoCo does not have
them either.

## The board

100 x 55 mm, two layers, 1.6 mm, hand-solderable throughout: every part is
through-hole and the smallest feature is a 0.3 mm trace with 0.2 mm clearance.

- West: U2 (Pico), micro-USB flush north
- Centre: U1 (Tang Nano), HDMI flush north and USB-C flush south
- North-east: J1 and J2, connector faces flush with the board edge
- East: U3 and the six capacitors
- South-east: SW1, plunger out of the south edge; J4 just west of it
- GND is a pour on both layers; nothing else is on the back but the tracks of a few crossings and 24 vias (226 tracks, REV 5)

### Two things the pour could not do

**A ground pin connected to nothing.** Along a module header row the pour
keeps a dead band about 1.5 mm either side on *both* layers, because nearly
every pad in a 20-pin row carries no net and each one still demands clearance.
A GND pin whose neighbours are all unused therefore has no copper touching it
at all — U1 pad 35, a ground pin on the Tang Nano, was exactly that, and it is
the sort of fault that a working board hides until something needs a return
path.

No zone setting fixes it, because the obstruction is the neighbouring pads.
Dropping the zone clearance to 0.2 mm and solid-connecting the module GND pads
both helped and neither was sufficient. Handing GND to the router as a real
net did work, but it wants the same few corridors as everything else and took
the ones the SPI nets needed. What the pin actually needs is 2.5 mm of copper
to reach pour that is already there, so `build_pcb.py` draws it a stub — and
picks the direction and layer itself by testing candidates against the tracks
already laid, because the first two choices crossed FIRE_L and ADC_DOUT
respectively.

**Zone clearance is 0.2 mm, not 0.3.** At 0.3 the thread of copper between two
header pins is 0.24 mm wide and the filler drops it. 0.2 mm gives 0.44 mm, and
is the clearance the rest of the board already uses.

Generated entirely by `build_pcb.py` (placement, nets, routing, pour) with
`route.py` as the A* grid router — there is no schematic, the netlist in this
file *is* the source. `build_pcb.py` owns the board outline and hands the
router its grid, so the two cannot drift apart.

19 nets, 219 tracks, 22 vias, every net routed, **DRC clean: 0 violations, 0
unconnected items**. `check_pcb.py` compares the finished board against
`netlist.json` on top of that — see "The board is production-checked" in the
main README.

Routing order matters here and is not arbitrary. The Tang Nano's two pad rows
are **walls**: 2.54 mm pitch on 1.7 mm pads leaves 0.14 mm between them once
clearance is taken, less than one grid cell, and through-hole pads block both
layers. So every net reaching its west row has to go round the end of the
module, and with the module flush north and south those corridors are all
there is. `RESET_N`, `FIRE_L` and `FIRE_R` are routed first for that reason —
left until last they simply failed. The router's edge keepout came down from
1.5 mm to 1.0 mm for the same reason.

## Fabrication

`fab/` holds the plotted output and `coco2_joystick-fab.zip` is the upload
bundle: F.Cu, B.Cu, both silkscreens, both solder masks, Edge.Cuts, and
separate PTH/NPTH Excellon drill files. Stock 2-layer settings at any fab —
1.6 mm, 1 oz copper, HASL — are within spec.

Regenerate with:

    flatpak run --command=python3 org.kicad.KiCad build_pcb.py
    flatpak run --command=kicad-cli org.kicad.KiCad pcb drc \
        --severity-error --severity-warning --exit-code-violations \
        -o coco2_joystick-drc.rpt coco2_joystick.kicad_pcb
    flatpak run --command=kicad-cli org.kicad.KiCad pcb export gerbers --output fab/ \
        --layers F.Cu,B.Cu,F.Silkscreen,B.Silkscreen,F.Mask,B.Mask,Edge.Cuts \
        coco2_joystick.kicad_pcb
    flatpak run --command=kicad-cli org.kicad.KiCad pcb export drill --output fab/ \
        --excellon-separate-th --format excellon coco2_joystick.kicad_pcb
    (cd fab && zip -q ../coco2_joystick-fab.zip *)

`pcb drc` without `--exit-code-violations` returns 0 whatever it finds, so the
flag matters if this is ever scripted.

## Bill of materials

Distributor links, and why a cheaper DIN socket is a risk, are in
[`parts/README.md`](../../../parts/README.md) at the top of the project.

| Ref | Part | Note |
|---|---|---|
| U1 | Sipeed Tang Nano 20K | on 2 x 1x20 female header, so it lifts out |
| U2 | Raspberry Pi Pico | on 2 x 1x20 female header |
| U3 | MCP3008-I/P | DIP-16, fit a **machined (turned-pin)** socket: a stamped one lost contact when warm on the first board |
| J1, J2 | Lumberg 0105 06 | 6-pin DIN 45322 240° right-angle PCB socket |
| SW1 | right-angle tactile, PTS645Vx31-2LFS | plunger out of the south edge |
| J4 | 1x2 pin header, 2.54 mm | optional: off-board reset button, in parallel with SW1 |
| C1–C5 | 10 nF ceramic disc | 5.00 mm lead pitch, 5 mm body |
| C6 | 1 µF | ceramic preferred; electrolytic works, mind the polarity |
| R10, R11 | 220 Ω | headphone filter; DIN0207 axial, 2.54 mm pitch, mounted vertically |
| R12 | 1 kΩ | bleeds C12; same footprint |
| C10 | 47 nF ceramic disc | headphone filter, first pole; 5.00 mm lead pitch |
| C11 | 220 nF ceramic disc | second pole; 5.00 mm lead pitch |
| C12 | 220 µF 16 V electrolytic | DC block; ⌀6.3 mm radial, 2.50 mm pitch. **The only polarised part on the board** — pad 1 is +, the west pad (toward R12) |
| J3 | PJ-307 3.5 mm stereo jack | horizontal/edge-mount, 5 blade terminals + 5 locating pins |

Nothing powers the board but the Tang Nano's own USB-C, so there is no inlet
connector, no diode and no series resistors to buy.

Also needed, not on the board: 4 x 1x20 2.54 mm female header (two per
module), and optionally four 1 MΩ resistors if you run one joystick.
