# Building the CoCo Nano on a Tang Nano 20K

A start-to-finish build of the board on the project's own PCB — one board
that runs the CoCo 2, the CoCo 3 or the Tang09: order the
board, buy the parts, solder it, program the two modules, write a card, and
switch it on.

Everything on the board is **through-hole**, and neither module is soldered
down — both sit on female header and lift out. The smallest feature anywhere
is a 0.3 mm track, so a plain iron and ordinary solder are the whole tool
list.

**Two things are worth doing before you spend money**, and both are in
[Before you order](#before-you-order). Skipping them is how this board has
already scrapped two revisions.

> **There is a printable version of this:**
> [`CoCo_Nano_Build_Manual.pdf`](CoCo_Nano_Build_Manual.pdf), illustrated — a
> picture for every assembly step, and a **breadboard build in three stages**
> for anyone who wants to try the machine before ordering a board. The
> assembled machine is called the **CoCo Nano**. How to use it is in the
> [`CoCo_Nano_Operators_Manual.pdf`](CoCo_Nano_Operators_Manual.pdf). Rebuild
> both PDFs with `tools/make_manual.sh`.

---

## What you end up with

A Color Computer 2 that outputs HDMI, takes a modern USB keyboard, reads
cartridges, disks and tapes off a microSD card, and accepts real Tandy
joysticks through their own DIN sockets. It powers from one USB-C cable and
runs standalone once flashed — no PC attached.

You supply the ROMs. Nothing in this project contains Color BASIC; see
[The BASIC ROM comes off the card](../README.md#roms).

---

## Parts list

### The board

| Qty | Item | Note |
|---|---|---|
| 1 | PCB, 100 × 55 mm, 2-layer, REV 2 | gerbers in [`../hardware/coconanopcb/`](../hardware/coconanopcb/) |

### Modules — not soldered, they sit on header

| Qty | Ref | Part | Note |
|---|---|---|---|
| 1 | U1 | **Sipeed Tang Nano 20K** | the FPGA. Gowin GW2AR-18C |
| 1 | U2 | **Raspberry Pi Pico** | the plain Pico, **not a Pico W** — the board has never been laid out with an aerial in mind |
| 4 | — | 1×20 female header, 2.54 mm, machined pins preferred | two per module |

### On the board

| Qty | Ref | Part | Note |
|---|---|---|---|
| 1 | U3 | **MCP3008-I/P** | DIP-16 **through-hole**. `-I/SL` is the SOIC and will not fit |
| 1 | — | DIP-16 socket, 7.62 mm rows, **machined (turned-pin)** | so the ADC is not soldered either. A stamped leaf socket on the first board lost contact once warm: the stick worked cold and read 31 after some play |
| 2 | J1, J2 | **Lumberg 0105 06** | 6-pin DIN 45322, 240°, right-angle PCB socket |
| 1 | SW1 | **C&K PTS645Vx31-2 LFS** | 6 × 6 mm tactile, **right-angle**. The `31` is the right-angle body; a vertical one will not fit the pads |
| 5 | C1–C5 | 10 nF ceramic disc, **5.00 mm lead pitch** | four joystick channels + ADC VDD |
| 1 | C6 | 1 µF | ADC VREF. Ceramic preferred; electrolytic works — stripe toward ground |

### The headphone output

Optional only in the sense that the board works without it — but the pads are
there, and HDMI audio is unaffected either way.

| Qty | Ref | Part | Note |
|---|---|---|---|
| 2 | R10, R11 | 220 Ω, ¼ W axial | fitted **standing up**, 2.54 mm pitch |
| 1 | R12 | 1 kΩ, ¼ W axial | same footprint |
| 1 | C10 | 47 nF ceramic disc, 5.00 mm pitch | first pole |
| 1 | C11 | 220 nF ceramic disc, 5.00 mm pitch | second pole |
| 1 | C12 | 220 µF 16 V electrolytic, ⌀6.3 mm, 2.50 mm pitch | **the only polarised part on the board** |
| 1 | J3 | **PJ-307** 3.5 mm stereo jack, horizontal | five blade terminals, five locating pins |

Any 220 Ω and 1 kΩ will do — nothing here is precision. What matters is the
two capacitor lead pitches and C12's 6.3 mm body, because that is what the
footprints were drawn for.

### Optional

| Qty | Item | Note |
|---|---|---|
| 4 | 1 MΩ resistor | only if you run **one** joystick — see [The empty second port](#one-joystick-only) |

### Not on the board, but you need them

| Item | Note |
|---|---|
| microSD card | **FAT32.** Size is irrelevant; the catalogue holds 128 entries |
| USB keyboard | wired, or a unifying receiver. It plugs into the **Pico** |
| micro-USB **OTG** adapter | the keyboard's route into the Pico. A plain cable will not do — the Pico has to be the host |
| USB-C cable and a 5 V supply | powers the whole board through the Tang Nano |
| HDMI cable and a display | |
| Tandy joysticks | optional. 26-3008, 26-3012, 26-3012A, 26-3012B all work |

Where to buy, with the distributor notes and what was actually confirmed in a
browser, is in [`../../parts/README.md`](../../parts/README.md).

---

## Before you order

### Measure the headphone jack

The J3 footprint was cut from the manufacturer's drilling plan, and three
views of that plan agree — which is why it is trusted where the DIN socket was
not. Still spend two minutes with calipers on the real part: the **10 mm pin
span** and the **5 mm depth** between the two terminal columns. "PJ-307" is a
common name rather than a guarantee.

### The DIN socket numbering: corrected on a real board

The footprint's pads carry **Lumberg drilling-plan hole numbers**, which are
not the connector's DIN 45322 contact numbers. Hole 2, the middle of the arc,
was always certain: it is Tandy's pin 3, ground. The rest depended on how two
drawings mirror, and **the first production boards had it backwards**: legend
`1=X 2=GND 3=V+` / `4=Y 5=FIRE`. On those boards 3.3 V goes to the stick's X
wiper, so moving the stick left shorts the supply and restarts the FPGA, and
no game sees the stick. **Do not plug a joystick into one.**

Boards from the current files read `1=V+ 2=GND 3=X` / `4=FIRE 5=Y 8=FIRE2`,
confirmed on 2026-09-27 by buzzing a real socket out on a breadboard, pad by pad, and a stick working on it. Buzzing a socket out before you
solder it is still two minutes well spent: with a joystick plugged in, the plug
identifies every contact for you. The procedure is under "Buzzing it out" in
[`../hardware/coconanopcb/NETLIST.md`](../hardware/coconanopcb/NETLIST.md).

---

## Getting the board made

Upload [`../hardware/coconanopcb/coconanopcb-fab.zip`](../hardware/coconanopcb/) —
it holds F.Cu, B.Cu, both silkscreens, both solder masks, Edge.Cuts and
separate PTH/NPTH Excellon drill files.

**Stock 2-layer settings at any fab are within spec**: 1.6 mm, 1 oz copper,
HASL. Every limit on the board has better than twice the margin a typical fab
asks for. The tightest number is 0.45 mm of material beside J3's forward
locating hole, still above the 0.25–0.4 mm usually wanted.

One thing to check on the fab's own preview: the **five NPTH locating holes**
for J3 must come through as unplated, and the **five blade slots** as
1.5 × 0.8 mm routed slots. A fab that rounds those slots to plain 0.8 mm holes
gives you a board the jack will not go into, and nothing else in the flow
would say so.

To regenerate the gerbers after any change, the four `kicad-cli` commands are
at the end of `NETLIST.md`.

---

## Tools

A temperature-controlled iron is nice and not required. You need: a soldering
iron with a fine tip, 0.7 mm or finer solder, side cutters, a **multimeter
with a continuity buzzer** (not optional — see above), and desoldering braid
for the mistake you will make on the DIN sockets.

---

## Assembly

Fit parts in height order, lowest first, so the board sits flat on the bench
while you solder each row.

**1. Resistors R10, R11, R12.** These stand upright: one lead goes straight
down, the other bends over the top and down into the second hole 2.54 mm away.

**2. The DIP-16 socket** for U3. Its notch matches the silkscreen. Tack one
corner pin, check it is flat against the board, then do the rest.

**3. Ceramic discs C1–C5, C6, C10, C11.** No polarity. If C6 is an
electrolytic instead of a ceramic, **its stripe goes to ground**.

**4. The four 1×20 female headers.** These have to end up square, or the
modules will not seat. The trick: push both headers for a module onto that
module's pins first, drop the assembly into the board, solder one pin at each
far corner, check it standing back, then solder the rest and lift the module
off.

**5. C12, the 220 µF electrolytic — the one part that goes in one way
round.** **Pad 1 is +: the west hole, with the rounded-square pad, toward R12
and the Tang Nano.** The striped − leg goes in the east hole, toward C11 and
the board edge. (Electrically + is the R11/C11 node, about 1.65 V; − is the
jack side, 0 V — but on the board R11 and C11 sit to the *east*, on the
stripe's side, so do not read that as a direction.) There
is no extra `+` on the silkscreen, because every position clear of the
neighbouring parts fell inside one of their outlines — the footprint's own
polarity marking is all there is. Backwards, it takes 1.65 V of reverse bias.

**6. J1 and J2, the DIN sockets** — buzzed out first. They go on the north
edge with their connector faces flush with the board edge. The silkscreen
legend — `1=V+ 2=GND 3=X` and `4=FIRE 5=Y 8=FIRE2` — is in the **same numbers
as the pads and the drilling plan**, with each function beside it, so nothing
needs translating at the iron. Those are Lumberg hole numbers, not Tandy pin
numbers; the `8` on the centre contact is what tells you so, since Tandy calls
that one pin 6.

**7. J3, the headphone jack**, on the east edge, barrel out over the edge.

**8. SW1, the reset switch**, at the south-east corner. It is **fitted turned
through 180°** from the way the footprint draws it, so the plunger faces out
of the south edge and can be pressed from outside a case.
**J4**, just west of it, is optional: a 2-pin 2.54 mm header in parallel with
SW1 for a reset button mounted off the board on two wires.

### Before you plug anything in

With no modules fitted, put the meter on continuity and check:

- **3V3 to GND** — must be open
- **5 V to GND** — must be open
- **each DIN socket's pad marked `2=GND` to board ground** — must be closed

Then fit U3 into its socket (notch to the silkscreen), and drop the Tang Nano
and the Pico onto their headers. The Nano goes HDMI to the **north** edge,
USB-C to the **south**. The Pico goes micro-USB overhanging the **south**
edge, where the silkscreen says `micro-USB this end`. Fitted backwards, it
puts 5 V on GP0.

---

## Power, and the one thing not to do

**The whole board runs off the Tang Nano's USB-C.** There is no separate
inlet, no barrel jack and no diode to fit. The Pico is fed from the Nano on
the `PICO_5V` net — Nano pad 21 (5 V) to Pico pin 40 (VBUS) — and the
keyboard is fed from the Pico.

**VBUS, not VSYS, and this is the reason the keyboard works at all.** On a
stock Pico, pin 40 is wired straight to the micro-USB socket's VBUS, so
feeding 5 V in there is what powers the keyboard. A Pico powered from its own
USB port is a *device*, not a host, and will never see a keyboard.

**The Pico's micro-USB socket is where the keyboard plugs in**, through the
OTG adapter. It is not a power input.

> **Do not plug the Pico into a PC while the board is powered.** That puts the
> PC's VBUS straight onto the Nano's 5 V rail — two supplies shorted together.
> **To reflash the Pico, lift it out of its socket first.** It takes a moment
> and makes the mistake impossible.

The 3.3 V rails of the two modules are deliberately **not** tied: that would
be two regulators fighting. Everything else on the board runs from the Nano's
3V3.

---

## Programming the FPGA

The board runs three machines, each its own FPGA project and its own
firmware zip. **You do not need to build one:** pick the machine in the
SD card program (`sdcard/nano_sdcard.py`), press **Flash Nano…** on its Board
tab and choose the zip as it is — or `--cli --profile <machine> --flash`.

| Machine | Folder | Build | Firmware zip |
|---|---|---|---|
| CoCo 2 | `coco2/` | `make` | `release/coco2nano-firmware-<version>.zip` |
| CoCo 3 | `coco3/` | `make` | `release/coco3nano-firmware-<version>.zip` |
| Tang09 | `tang09/` | `make bitstream` | `release/tang09-firmware-<version>.zip` |

To build one yourself, from its folder, with the Nano's USB-C plugged into
your PC, run the build above. It runs Gowin synthesis and place-and-route
headlessly, leaves the bitstream in `impl/pnr/`, and packs it into the
firmware zip. Then:

```bash
make flash
```

`make flash` writes the external SPI flash and survives power cycling; `make
sram` is the volatile version, gone at power off, and is what to use while
iterating. `make firmware` remakes the zip without building. Once flashed the
board runs standalone — unplug it from the PC and it comes up on its own, as
whichever machine was flashed last.

**If this fails with `Cable failed to open via the channel`**, two independent
things cause it and fixing one is not enough: `ftdi_sio` has claimed the JTAG
interface, and the raw USB node is not writable by your user. Both are
released by `sudo ./tools/unbind-ftdi.sh` (in `coco2/` or `coco3/`), and the permanent fix is the udev
rule — see [Programming](../README.md#programming) in the main README, which
also explains why the rule that originally shipped never worked.

---

## Programming the Pico

**Lift the Pico off the board first.** Then hold BOOTSEL, plug it into your
PC, release:

```bash
cp tools/pico/build/coco_kbd.uf2 /media/$USER/RPI-RP2/
```

**The drive vanishing mid-copy is how you know it worked.** `RPI-RP2` is not a
real filesystem — the Pico writes the image and reboots at once, so the window
closes and the file never appears. A `.uf2` it could not use would leave the
drive sitting there instead.

To rebuild the firmware rather than use the one in the tree, `tools/pico/`
has its own README; it needs the Pico SDK and an ARM toolchain in `$HOME`,
neither of which is part of this project.

Put the Pico back on the board, then plug the keyboard into its micro-USB
through the OTG adapter.

---

## The SD card

Format a microSD as **FAT32**. The easy route is the desktop program in
[`../../sdcard`](../sdcard/README.md), which builds the layout,
sorts ROMs by reading them, and warns if a card is past the 128-entry
catalogue. The command-line route is:

```bash
./tools/mkcartsd.sh /path/to/mounted/card
```

Either way you get:

```
/CARTS/*.CCC          cartridge images
/DISKS/*.DSK          RS-DOS floppy images
/TAPES/*.CAS *.WAV    tapes
/ROMS/*.ROM  *.CCC    the machine itself
/CUSTOM/*.ROM *.CCC   every other ROM: HDB-DOS, EDTASM, ...
/COCO2.CFG            512 bytes of settings, written by the machine
```

**`/ROMS` is the operating system, not an extra.** The least it needs is Color
BASIC, 8 KB. With the Extended half beside it you get the full machine, and
with a disk ROM beside those you get one with drives. **Nothing has to be
chosen** — the machine reads `/ROMS` at every power-up and becomes whatever
the card can make. With no BASIC at all, the CPU is held in reset and the menu
says so.

A subfolder counts as **one** catalogue entry, so folders are the way to carry
more than 128 files.

---

## First power-on

Plug in HDMI, then USB-C.

**The first moment is the FPGA reading its own bitstream** out of the board's
SPI flash — 7.26 Mbit at 25 MHz, about 0.3 s, before any of this design
exists (it was three seconds at the old 2.5 MHz rate). Most of what is left is
the display finding the signal; see [Where the boot time
goes](../README.md#power-up).

Then you should see the menu, with the build stamp — `yyyymmdd.NNb` — at the
right-hand end of its title bar, and the machine coming up as whatever
`/ROMS` described.

### Reading the lights

The Nano's six LEDs are **active low**, most significant first:

| | |
|---|---|
| 1 | PLL lock |
| 2 | CoCo running |
| 3 | menu open |
| 4 | keyboard bridge alive |
| 5 | S2 seen |
| 6 | S1 seen |

The **Pico's** own LED is the only sign of life it has, because in host mode
its USB socket belongs to the keyboard and it never appears on a PC:

| LED | meaning |
|---|---|
| fast blink, ~3/s | running, no keyboard or pad found |
| slow blink, ~1 per 2 s | keyboard or gamepad attached and being read |
| dark | not running, or no power |

### The reset button

| Action | |
|---|---|
| tap | warm reset |
| **hold one second** | cold start |

That is what a real CoCo's single reset button does — which is why the folk
remedy for a wedged machine was pressing reset twice. Holding fires the cold
start the moment the second elapses rather than on release, so the machine
going dead under your thumb is the feedback that it worked.

---

## If something is wrong

| Symptom | Look at |
|---|---|
| **Nothing on the display** | [If a display shows nothing](../README.md#if-a-display-shows-nothing) — this has its own section, and the first thing it says is to try DVI mode |
| **Keyboard does nothing, Pico LED blinking fast** | Almost always VBUS: the Pico must *supply* 5 V to the keyboard through pin 40. Check the `PICO_5V` joint at Nano pad 21 and Pico pin 40 |
| **Keyboard does nothing, Pico LED dark** | Firmware not flashed, or no power reaching the Pico |
| **`THERE IS NO BASIC ROM`** | `/ROMS` has nothing the machine can start on. It needs Color BASIC, 8 KB, minimum |
| **A joystick axis reads noise, or the wrong axis moves** | The socket numbering. Buzz it out — see above — then fix the `NETS` table and re-run `build_pcb.py` |
| **One joystick works, the other's axes drift** | Expected. See below |
| **The button does nothing on a Deluxe Joystick** | Its button is on pin 6. The board parallels hole 8 with fire 1 for exactly this, so a cold joint on hole 8 is the thing to check |
| **Faint hum on the headphone output** | Should be gone — the Pico being fed from the Nano removed the ground loop. If it survives, keep the headphone ground short and separate; the network's return goes to Nano pad 35 for that reason |
| **The board browns out when the keyboard is plugged in** | A keyboard may ask for 500 mA by specification; most want 20–100 mA. Suspect the keyboard first |

### One joystick only

With a stick in just one port, the other port's two channels float and read
noise rather than centred. Both ports are always read, so a game that polls
the empty port can see a stick jammed over.

The fix is four 1 MΩ resistors making **two independent dividers** — one per
channel. Two 1 MΩ from J2 pin 5 to J2 pins 1 and 2, and two more from those
pins to J2 pin 3. Solder them into the back of the socket you are not using.

A single divider feeding both channels shorts X to Y; 1 MΩ rather than 10 kΩ
so that a stick actually plugged in later is barely loaded.

Leave them out if both ports are always occupied — a real CoCo does not have
them either.

---

## Where everything is

| | |
|---|---|
| Board files, netlist, the reasoning behind every net | [`../hardware/coconanopcb/NETLIST.md`](../hardware/coconanopcb/NETLIST.md) |
| Where to buy each part | [`../../parts/README.md`](../../parts/README.md) |
| Joystick bring-up, trimming, what the Deluxe's levers do | [`joysticks.md`](joysticks.md) |
| The headphone filter, measured | [`headphones.md`](headphones.md) |
| The keyboard bridge | [`../coco2/tools/pico/README.md`](../coco2/tools/pico/README.md) |
| The SD card program | [`../sdcard/README.md`](../sdcard/README.md) |
| A printed case the size of a CoCo Program Pak | [`../hardware/case/README.md`](../hardware/case/README.md) |
| Operating the finished machine | [`CoCo_Nano_Operators_Manual.pdf`](CoCo_Nano_Operators_Manual.pdf) |
| Building it on a breadboard instead | [`CoCo_Nano_Build_Manual.pdf`](CoCo_Nano_Build_Manual.pdf), part six |
| Everything else | [the main README](../README.md) |
