# CoCo 2 joystick board — connections

One board carrying the Tang Nano 20K, the Pico keyboard bridge, the MCP3008
and two joystick ports, replacing the breadboard.

This file is the **design**: every net, and the reasoning behind it. For
assembling one, see [`docs/build_guide.md`](../../docs/build_guide.md).

**REV 7 (2026-12-10): REV 6 plus FujiNet. Built, tested and working (2026-12-26).** An ESP32-DevKitC stands in two
female headers in the south-west corner, its micro-USB at the left edge,
wired to the bit-banger pins and fed from the Nano's 5 V, so one supply runs
the whole machine. See [FujiNet](#fujinet-the-esp32-devkitc-rev-7) below.
Everything else is REV 6, except that mounting hole H3 moved east to make room.

**REV 6 (2026-11-08): 100 x 100 mm, every connector on the rear.** The board
was redrawn from scratch around one rule: cables go in at the back and hands
reach in at the front.

| Where | What |
|---|---|
| **Rear edge**, left to right | **Pico** micro-USB (the keyboard, through its OTG adapter), **Tang Nano** HDMI with **SW4**, the **DISPLAY** button, under it, **J2 JOY LEFT**, **J1 JOY RIGHT** |
| **Right side** | **J3 PHONES** near the rear corner; **J5**, the microSD module (Adafruit 254), its card slot out of the right edge further forward |
| **Left side** | **U4**, the FujiNet ESP32-DevKitC's micro-USB (REV 7), for its console and reflashing. Inside the case: it has no window, so open the case to use it |
| **Front edge** | nothing. RESET was SW1 here, a right-angle tactile with the J4 header in parallel; both went on 2026-11-25, when Pause and End on the keyboard took over the warm and cold reset |

**The Nano's USB-C goes to the rear on a cable.** The Tang Nano has HDMI at
one end and USB-C at the other, so only one of them can be on the rear edge;
HDMI is. Its USB-C faces the front, and the right-angle end of a short
**90° USB-C extension** (male right-angle to straight female, 0.66 ft) goes in
there, the cable leaving to the west. Since 2026-12-11 the cable runs west in
front of the Pico, past H1, into a bay the case adds 15.2 mm (0.6 in) west of
the board, and along its floor to the extension's female end, which the two
case halves clamp at the back of the bay with its socket in the rear wall, in
line with the other connectors (`hardware/coconano_case/gen_coconano_case.py`,
`hardware/coconano_case/README.md`). Until then a 90° cable ran under the Pico
and out of a slot below its micro-USB. The extension carries power and
programming, so it needs its data lines. The board leaves 12 mm in front of
the Nano's USB-C empty for the plug (`build_pcb.py` checks it).

**Why the jack is on the side.** The rear edge would need 102.4 mm of
courtyard for all five rear parts — Nano 23.7, Pico 21.6, two DINs at 22.1
and the jack at 12.9 — and about 98.8 mm of bare bodies, on a 100 mm board.
The owner chose to put the jack on the right side rather than put a second
module port on a cable.

The silkscreen, on the **back**, carries `CoCo Nano by tazrog` and
`PCB REV 7  2026-12-10` (`BOARD_NAME`, `BOARD_REV` in `build_pcb.py`), the
connector map and `BUZZ J1/J2 PINS BEFORE SOLDERING`. Five M3 holes, plated,
on `GND`. Both modules are on 1x20 female headers and lift out; nothing is
soldered to either. The board is powered from the **Tang Nano's own USB-C**;
there is no separate inlet.

Earlier revisions (REV 1-5, 100 x 55 mm, HDMI and micro-USB out of the north
edge, USB-C and reset out of the south, jack on the east) are in git history.
Everything electrical below that is not about the front panel or the SD card
is unchanged from REV 5: the same Nano pads, the same FPGA pins.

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

**The Pico is powered from the board too**, on the `+5V` net: Nano pad 21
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

`+5V` is 0.3 mm track. On REV 5 it was 33 mm, about 55 mΩ, so 27 mV at half an amp;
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
| `GND` | Nano pads 20, 22, 35; Pico pins 3, 8, 13, 18, 23, 28, 33, 38; U3 pins 9, 14 and 5–8 (CH4–CH7); J1/J2 pin 3 and both shield lugs; C1–C6 return; SW4 |
| `+3V3` | Nano pad 19 (3V3); U3 pin 16 (VDD) and pin 15 (VREF); C5, C6; **J1 pin 5 and J2 pin 5** |
| `+5V` | Nano pad 21 (5 V); Pico pin 40 (VBUS); J5 pin 1 (SD module 5V) |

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
version. The board carries that network beside the jack, on the **right side**.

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

**This is fixed on the board now**, by the `+5V` net above: with the Pico's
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

Pin 6 is **fire 2, on its own FPGA pin** (REV 6), read the way a CoCo 3
reads it: PIA0 PA2 for the right stick, PA3 for the left. The two-button
Deluxe manual says *“the black button does not function with the colour
computer or the colour computer 2”*, since a CoCo 2 has one button per port,
on PIA0 PA0 and PA1; the CoCo 3 added the second pair, and that is what this
board now does. A one-button stick has no pin 6 at all, so the pin sits at
its pull-up and reads released, and pins 1-5 are exactly as before.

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
| 8 | 6 | fire 2 — its own pin on REV 6 (paralleled with fire 1 on REV 1-5) |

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
| `FIRE_R` | J1 hole **4** | Nano pad 29 | 51 |
| `FIRE_L` | J2 hole **4** | Nano pad 30 | 48 |
| `FIRE2_R` | J1 hole **8** | Nano pad 13 | 30 |
| `FIRE2_L` | J2 hole **8** | Nano pad 26 | 41 |

**Hole 8 — the centre contact, Tandy pin 6, fire button 2 — has its own
pin (REV 6).** `coco2_top.v` debounces it and puts it where a CoCo 3 has its
second buttons: right stick on **PIA0 PA2**, left on **PA3**, in parallel with
keyboard rows 2 and 3 just as fire 1 is with rows 0 and 1. So a program
written for two-button sticks sees both buttons (`PEEK(65280)`: bit 0 right
fire 1, bit 1 left fire 1, bit 2 right fire 2, bit 3 left fire 2, each 0
while held). BASIC's keyboard scan treats any row held low with no column
driven as a joystick button and reads no key, for fire 2 as for fire 1.

**One-button sticks are unchanged.** They have no pin 6 contact, so the pin
sits at its FPGA pull-up and fire 2 reads released; pins 1-5 are wired as
before. The one thing that does change: on REV 1-5 pin 6 was wired in
parallel with fire 1, so a stick whose only working button is on pin 6 fired
fire 1 there. On REV 6 that button is fire 2, which CoCo 2 games do not
read.

No pull-ups: those three FPGA pins are constrained `PULL_MODE=UP`.

Nano pad 32 (FPGA 49) was `RESET_N`, the front-edge RESET switch SW1 and
the J4 header in parallel with it.  Both are gone (2026-11-25): Pause and End
on the keyboard are the warm and the cold reset, and the pad is unconnected.

## The DISPLAY button

| Net | From | To | FPGA pin | Port in `coco2.cst` |
|---|---|---|---|---|
| `VID_BTN_N` | SW4 pin 1 | Nano pad 12 | 29 | `btn_vid_n` |
| `GND` | SW4 pin 2 | | | |

**No front-panel S1 / S2.** REV 6 had copies of the Nano's two buttons on
the front edge (SW2, SW3, on Nano pads 23 and 25); they were taken off on
2026-11-08. Use the buttons on the Tang Nano itself. Pads 23 and 25 (FPGA 76
and 42) are now unconnected; the firmware still reads them (`btn2_s1_n`,
`btn2_s2_n`, pulled up), so a board that has them keeps working.

**SW4, the DISPLAY button, steps through the display modes.** Each press
moves to the next of the four and saves it:

| Press | Sent |
|---|---|
| (start) | HDMI 480p (NTSC, 60 Hz) |
| 1 | HDMI 576p (PAL, 50 Hz) |
| 2 | PC MONITOR 480p (DVI 640x480, no HDMI sound) |
| 3 | PC MONITOR 576p (DVI, no HDMI sound) |
| 4 | back to HDMI 480p |

Each press also opens the menu on its DISPLAY row, showing the mode it
landed on for three seconds (`menu.v`, `vid_next`). It is the way back from
a display that shows nothing: press, wait a moment, press again. The menu's
settings rows and the S1 / S2 holds change the same saved bits, so all of them
agree; an S2 hold steps through the modes exactly as a press of DISPLAY does.

It is a right-angle tactile, a **PTS645Vx31-2LFS** (RESET's part, when there was one), on the
**rear edge directly under the Tang Nano's HDMI socket**, between the module's
two header rows, its plunger out of the rear edge below the HDMI plug. The
Nano stands 8.5 mm up on its female headers and the switch is 3.9 mm tall, so
it fits underneath. It hangs 1.3 mm past the edge (`TACT_OUT` in `build_pcb.py`: the PTS645's plunger is only 0.56 mm proud of its body), so it can be
pressed with a fingertip through the case. **Solder it before the Nano goes
in.** Its courtyard
overlaps the Nano's on purpose; `coconano_pcb.kicad_dru` excuses exactly that
pair (SW4 and U1) and nothing else, and `build_pcb.py` checks the switch is
clear of both header rows. It replaced a TV / PC slide switch on 2026-11-08,
which used pad 27 (FPGA 56) as well; that pad is now unconnected.

All the panel pins use the FPGA's own pull-ups (`PULL_MODE=UP`): no
resistors. A board without the button (REV 5) reads it as
never pressed.

## The SD card

The module is the **Adafruit 254, "MicroSD card breakout board+"**
(adafruit.com, Digi-Key, Mouser; about $7.50): 31.75 x 25.4 mm, a
**push-push** microSD socket with the card a little over the module's edge,
its own 3.3 V regulator (LP2985, 150 mA), a 74HC4050 level shifter and an
activity LED. Runs from 5 V. J5's footprint (`SD_Adafruit_254_MicroSD`) is
taken from Adafruit's own board file
([adafruit/MicroSD-breakout-board](https://github.com/adafruit/MicroSD-breakout-board),
`microsd.brd`, CC BY-SA): eight pins, 0.1" pitch, **5V 3V GND CLK DO DI CS
CD**. Changed on 2026-11-08 from the UMLIFE 42 x 24 mm module (Amazon
B0989SM146), whose size and pin 2 voltage could not be pinned down. **Check
the pin labels on the module you get against J5's silkscreen before
soldering.**

Its card slot is on the **right edge**, centred between the two right-hand
mounting holes (H5, H4), the module's slot edge flush with the board's.
**No header.** The module lies flat on the board, components up, its eight
header holes over J5's eight pads, and each pair of holes is joined by a short
wire (a cut-off resistor lead) soldered top and bottom. Pins 2 (3V, the
regulator's output) and 8 (CD, card detect) have pads but no net: wire them
anyway, they hold the module down. If the module came with its header already
fitted, desolder it first.

Lying flat puts the module's underside, with its solder joints, on this
board. So **nothing is under it but solder mask**: a rule area keeps tracks,
vias and the ground pour off the top copper from 1.6 mm past J5's pad column
to the right edge, and the router keeps tracks and vias off both layers there
(`SD_KEEPOUT` in `build_pcb.py`; DRC enforces it). A layer of Kapton tape
under the module is still cheap insurance.

| Net | J5 pin | Nano pad | FPGA pin | Port |
|---|---|---|---|---|
| `+5V` | 1 (5V; the module has its own 3.3 V regulator) | 21 | | |
| — | 2 (3V, the regulator's output: not connected) | | | |
| `GND` | 3 | | | |
| `SD_SCK` | 4 (CLK) | 10 | 25 | `sd2_clk` |
| `SD_MISO` | 5 (DO) | 11 | 26 | `sd2_miso` |
| `SD_MOSI` | 6 (DI) | 9 | 28 | `sd2_mosi` |
| `SD_CS` | 7 (CS) | 8 | 27 | `sd2_cs` |
| — | 8 (CD, card detect: not connected) | | | |

These are the FPGA's second SD socket. It
has its own select, and the firmware (20261108.10b on) clocks only one
socket at a time: at power-up it tries the Nano's own slot, and if no card
comes up there it uses this one. With a card in both, the Nano's own slot
is used and J5 is never touched. Either slot works with the other one
empty.

## Keyboard bridge

| Net | From | To | FPGA pin |
|---|---|---|---|
| `KBD_TX` | Pico pin 1 (GP0 / UART0 TX) | Nano pad 14 | 31 |

One wire only — nothing is sent back to the Pico.

## Decoupling

| Ref | Value | Across |
|---|---|---|
| C5 | 100 nF | U3 pin 16 (VDD) to GND |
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

## FujiNet: the ESP32-DevKitC (REV 7)

An **ESP32-DevKitC V4** (the DevKitC-VE, WROVER-E) running FujiNet's
`fujinet-coco-devkitc` firmware, in two **1x19 female headers**, so it lifts
out like the two other modules. It is the bench wiring of
[`docs/fujinet.md`](../../docs/fujinet.md) put on the board: the same two
Nano pads, the same speed resistors, and the Nano's 5 V instead of the
DevKitC's own USB.

**Where.** The south-west corner, the module's long side along the front
edge, its micro-USB at the **left** edge, its face about 0.9 mm past it. It
was put there so a cable could reach it through the case wall; since
2026-12-11 the case has no window for it (it faces the west bay, where the
power extension's cable runs), so the FujiNet console and reflashing mean
opening the case, with the board unpowered. Seen from above with the USB to the west, the
DevKitC's **J2** header (3V3 ... 5V) is the north row and **J3** (GND ...
CLK) the south row. H3, the hole that was in this corner, moved to
(61.5, 95.5), east of the module: a lid post cannot come down through the
DevKitC.

| Net | From | To | |
|---|---|---|---|
| `FUJI_TX` | U1 pad 38 (FPGA 71, PIA1 PA1) | U4 J2-8, **IO33** (the ESP32's RX) | inverted by the FPGA: low is mark |
| `FUJI_RX` | U4 J3-6, **IO21** (the ESP32's TX) | U1 pad 37 (FPGA 72, PIA1 PB0) | likewise; the FPGA pulls it down |
| `+5V` | U1 pad 21 | D1 anode | the Nano's USB-C 5 V, as for the Pico and the SD module |
| `ESP_5V` | D1 cathode | U4 J2-19, **5V** | |
| `GND` | U4 J2-14, J3-1, J3-7 | the pour | |
| `ESP_3V3` | U4 J2-1, the DevKitC's own **3V3** | R15 | never the Nano's `+3V3`: two regulators must not be joined |
| `SPD_COM` | R15 (1 kΩ) | JP1 pin 2 | |
| `SPD_SVP` | U4 J2-3, **SVP** (GPIO 36) | JP1 pin 1, R13 10 kΩ to GND | jumper 1-2: **COCO2**, 57,600 baud |
| `SPD_SVN` | U4 J2-4, **SVN** (GPIO 39) | JP1 pin 3, R14 10 kΩ to GND | jumper 2-3: **COCO3**, 115,200 baud |

**D1, one supply and a USB socket that can still be used.** A 1N5817
Schottky from the board's 5 V to the DevKitC's 5V pin. Without it, plugging a
cable into the DevKitC's micro-USB while the board is on would join the PC's
5 V and the board's 5 V. With it, whichever is higher feeds the ESP32 (the
board's arrives about 0.3 V down, 4.7 V, plenty for the DevKitC's 3.3 V
regulator) and the board's 5 V is never back-fed. The DevKitC's own USB still
works with the board off, for flashing.

**The speed jumper, JP1.** FujiNet reads SVP and SVN once at boot; they have
no internal pulls, so each has a 10 kΩ pull-down, and the jumper takes the
1 kΩ from the DevKitC's 3V3 to one of them: **COCO2** (pins 1-2) for the
CoCo 2 core, **COCO3** (pins 2-3) for the CoCo 3 core. A single jumper cannot
select both. Press the DevKitC's EN button, or power-cycle, after moving it.
JP1 is outside the module, east of it, where a finger reaches it; D1 and
R13-R15 lie flat **under** the module (it stands about 8.5 mm up on its
headers, as the Nano does over SW4), so fit them before the headers.

**Power budget.** The ESP32 draws up to about 0.5 A in WiFi bursts, on top
of the FPGA, the Pico, the keyboard and the SD card, all from the Nano's
USB-C: use a supply of at least **2 A**. Not measured yet.

**The footprint is Espressif's own drawing** (`esp32_devkitc_v4_dimensions.pdf`,
linked from the [DevKitC V4 user guide](https://docs.espressif.com/projects/esp-dev-kits/en/latest/esp32/esp32-devkitc/user_guide.html)):
two 19-pin rows **25.40 mm apart** on 2.54 mm pitch, a 27.94 x 48.26 mm
board, the first pin **1.29 mm** from its USB end, and the WROVER antenna
**6.04 mm** past the far end, over which the board keeps no ground pour (a
rule area on both layers). The 5V / CLK pins sit 1.4 mm in from the board's
left edge, so the micro-USB's face is about 0.9 mm outside it. Buy the
genuine Espressif board: some DevKitC clones put their rows 22.86 mm apart
and will not fit.

**On headers, like the Nano and the Pico.** The DevKitC-VE comes with its
male pins fitted; it plugs into two **1x19 2.54 mm female headers**, 8.5 mm
tall, the same kind as the Nano's and the Pico's 1x20s, so its underside is
11 mm up, as the Pico's is, and it lifts out. Solder D1 and R13-R15 first:
they are under it.

## The board

100 x 100 mm, two layers, 1.6 mm, hand-solderable throughout: every part is
through-hole and the smallest feature is a 0.3 mm trace with 0.2 mm clearance.

- Rear edge: U2 (Pico, micro-USB flush), U1 (Tang Nano, HDMI flush), J2, J1
- Right side: J3, barrel out of the edge; its filter (R10-R12, C10-C12) south of it
- Middle: U3 and C1-C6 below the DIN sockets
- Rear edge, under the Nano's HDMI end: SW4, the DISPLAY button
- Front edge: nothing
- Right side, front half: J5, the microSD module, slot out of the edge
- In front of the Nano's USB-C: nothing, for the 90° plug
- South-west corner: U4, the ESP32-DevKitC, USB at the left edge; D1 and R13-R15 under it, JP1 east of it (REV 7)
- GND is a pour on both layers, except the top copper under the SD module (392 tracks, 51 vias, REV 7);
  the back copper is also kept clear under the back's lettering, which REV 7 moved under the DevKitC

`render.py` makes 3D pictures of the board, bare and populated, in
`renders/` (the USB-C extension's 90° plug is drawn in, to show its space).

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

REV 7: 33 nets, 392 tracks, 51 vias, every net routed, **DRC clean: 0
violations, 0 unconnected items** (REV 6: 25 nets, 295 tracks, 33 vias). `check_pcb.py` compares the finished board
against `netlist.json` on top of that, `check_pins.py` checks the net table
against Sipeed's labels, `coco2.cst` and the datasheets, and `make_fab.sh`
reads every pad's net back out of the Gerbers.

REV 7 is routed by `route.py`, and every footprint is in `footprints.pretty`: the
system KiCad has no stock library. The two switches came from KiCad's own
library (`Button_Switch_THT.pretty`), the rest are generated. REV 7 was built
with KiCad 9.0.8: the two switch footprints are saved in KiCad 9's format
(KiCad 10 reads them too), and `build_pcb.py` fills the pour on the board as
read back from disk, because KiCad 9's filler crashes on one built only in
memory.

### Where to buy the FujiNet parts (REV 7)

| Part | Where |
|---|---|
| ESP32-DevKitC-VE | DigiKey: <https://www.digikey.com/en/products/result?keywords=ESP32-DEVKITC-VE> · Mouser: <https://www.mouser.com/c/?q=ESP32-DevKitC-VE> · Espressif (samples and retail contacts): <https://www.espressif.com/en/company/contact/buy-a-sample> |
| 1x19 female header, 2.54 mm, 8.5 mm (x2) | DigiKey: <https://www.digikey.com/en/products/result?keywords=PPTC191LFBN-RC> · Mouser: <https://www.mouser.com/c/?q=PPTC191LFBN-RC> |
| 1N5817 Schottky, DO-41 | DigiKey: <https://www.digikey.com/en/products/result?keywords=1N5817> · Mouser: <https://www.mouser.com/c/?q=1N5817> |
| 1x3 pin header + jumper | any 2.54 mm break-away header and a 2.54 mm shunt |

Order by the exact code **ESP32-DevKitC-VE**: the listings carry the other
DevKitC variants too.

## Fabrication

`fab/` holds the plotted output and `coconano_pcb-fab.zip` is the upload
bundle: F.Cu, B.Cu, both silkscreens, both solder masks, Edge.Cuts, and
separate PTH/NPTH Excellon drill files. Stock 2-layer settings at any fab —
1.6 mm, 1 oz copper, HASL — are within spec.

Regenerate and check everything with:

    ./make_fab.sh

It needs KiCad 9 or 10 (its `pcbnew` Python and `kicad-cli`), and
`rsvg-convert` or, failing that, `pdftoppm` for the layout pictures,
and stops at the first failure: routing incomplete, any DRC error or
warning, a pad on the wrong net, a Gerber mismatch or a pin-check failure.

## Bill of materials

Where to buy each part and what it costs (2026) are in the Build Manual
([`docs/CoCo_Nano_Build_Manual.pdf`](../../docs/CoCo_Nano_Build_Manual.pdf),
*What it costs, and where to buy it*).

| Ref | Part | Note |
|---|---|---|
| U1 | Sipeed Tang Nano 20K | on 2 x 1x20 female header, so it lifts out |
| U2 | Raspberry Pi Pico | on 2 x 1x20 female header |
| U3 | MCP3008-I/P | DIP-16, fit a **machined (turned-pin)** socket: a stamped one lost contact when warm on the first board |
| J1, J2 | Lumberg 0105 06 | 6-pin DIN 45322 240° right-angle PCB socket |
| SW4 | right-angle tactile, PTS645Vx31-2LFS | DISPLAY. Under the Nano's HDMI end, plunger out of the rear edge; fit before the Nano |
| J5 | Adafruit 254 MicroSD card breakout board+ (push-push socket, regulator, 74HC4050), 8-pin 5V 3V GND CLK DO DI CS CD | **no header**: soldered flat with eight short wires, card slot out of the right edge |
| C1–C4 | 10 nF ceramic disc | 5.00 mm lead pitch |
| C5 | 100 nF ceramic disc | MCP3008 VDD decoupling (10 nF on REV 5; 100 nF is the datasheet's value) |
| C6 | 1 µF | ceramic preferred; electrolytic works, mind the polarity |
| R10, R11 | 220 Ω | headphone filter; 1/4 W axial, 10.16 mm pitch, flat |
| R12 | 1 kΩ | bleeds C12; same footprint |
| C10 | 47 nF ceramic disc | headphone filter, first pole; 5.00 mm lead pitch |
| C11 | 220 nF ceramic disc | second pole; 5.00 mm lead pitch |
| C12 | 220 µF 16 V electrolytic | DC block; ⌀6.3 mm radial, 2.50 mm pitch. **The only polarised part on the board** — pad 1 (square) is +, the west pad |
| J3 | PJ-307 3.5 mm stereo jack | on the right side, barrel out of the edge |
| U4 | Espressif **ESP32-DevKitC-VE** (DevKitC V4 with the ESP32-WROVER-E: 8 MB flash, 8 MB PSRAM, PCB antenna) | FujiNet, on 2 x **1x19** female header; micro-USB at the left edge (REV 7). Not the -32E / -32UE (4 MB, no PSRAM) or the -VIE (external antenna) |
| D1 | 1N5817 Schottky, DO-41 | the board's 5 V to the DevKitC; band (cathode, square pad) to the west. Under U4 |
| R13, R14 | 10 kΩ | SVP and SVN pull-downs; flat, under U4 |
| R15 | 1 kΩ | 3V3 to the speed jumper; flat, under U4 |
| JP1 | 1x3 2.54 mm pin header + a jumper | FujiNet speed: COCO2 (1-2) or COCO3 (2-3) |

Nothing powers the board but the Tang Nano's own USB-C, so there is no inlet
connector to buy. D1 is the only diode, and only to keep the DevKitC's USB
from back-feeding the board.

Also needed, not on the board: 4 x 1x20 2.54 mm female header (two per
module), 2 x 1x19 female header for the DevKitC (8.5 mm tall, e.g. Sullins
PPTC191LFBN-RC), a **90° USB-C extension**, right-angle male to straight
female, 0.66 ft, its female end about 12 x 6.5 x 22 mm (it must carry data, for
programming), a 5 V supply of at least 2 A with its own USB-C cable, five
**M3 x 16 countersunk screws** for the case (`hardware/coconano_case/`), and
optionally four 1 MΩ
resistors if you run one joystick.
