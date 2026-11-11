# Full CoCo: the CoCo Nano as a whole computer

The CoCo Nano's electronics and a **61-key mechanical keyboard** (Cherry MX
compatible switches) on one board, in a printed case shaped like a home
computer. The keyboard sits in front and a raised console behind it covers
the electronics.

- **Every part is through-hole.** There are no SMD pads on the board, and
  `check_pcb.py` fails if one appears. The Tang Nano 20K and the Pico are
  modules on female headers, as on the CoCo Nano board.
- **Every connection is on the rear:** HDMI, USB-C power, both joysticks,
  headphones, the Pico's USB port (gamepads or an extra USB keyboard) and
  the reset button.
- **The microSD card goes in the right side,** through an extension lead
  from the Tang Nano's own slot.

Nothing changes in the FPGA. The Pico scans the key matrix and feeds it in
as one more keyboard (see [The keyboard](#the-keyboard)).

| File | |
|---|---|
| `layout.py` | the keyboard: every key, its width, its HID code, its matrix row and column. The single source for the board, the firmware table and the case |
| `footprints.py` | writes `footprints.pretty/` (MX switches, DO-35, DIP-16, Pico, etc.); KiCad's stock library isn't needed |
| `build_pcb.py` | places, routes and pours the board; writes `fullcoco.kicad_pcb` and `netlist.json` |
| `route.py` | the grid router (the CoCo Nano board's, made faster for a board 10x the area) |
| `check_pcb.py` | every pad's net against `netlist.json`, the matrix against `layout.py`, no SMD |
| `make_fab.sh` | all of the above, then DRC (0 errors **and** 0 warnings), Gerbers and drill, the Gerbers' own net attributes checked pad by pad, pictures, `board_geometry.json`, `tools/pico/keymatrix.h` |
| `fullcoco-fab.zip` | Gerbers and drill files to upload to a fab (`fab/` is the same, unzipped) |
| `case/gen_case.py` | writes `case/fullcoco_case.scad` and the four STLs |

## The board

**302 x 175 mm, two layers, 1.6 mm, REV 1.** The rear 70 mm holds the
electronics and the front 105 mm holds the keyboard. A board this size costs
more than the 100 x 55 mm Nano board. JLCPCB, PCBWay and similar fabs make
it, but expect the "large board" price.

Rear edge, left to right seen from the front:

| x (mm) | | |
|---|---|---|
| 17 | RESET | J4 goes to a panel push-button in the rear wall; SW1 (6 mm tactile) is the same contact on the board, for the bench |
| 140 | Pico U2, micro-USB | USB gamepads or a USB keyboard, through an OTG adapter, exactly as before |
| 168 | J3 PHONES | PJ-307 and the same seven-part filter (R10-R12, C10-C12) |
| 196 / 222 | J2 JOY LEFT / J1 JOY RIGHT | Lumberg 0105 06 DIN, the MCP3008 (U3) and C1-C6 below them, wired exactly as on the Nano board, fire 2 in parallel with fire 1 |
| 246 | USB-C power | not on the board: the female end of a USB-C panel extension, screwed into the rear wall |
| 272 | Tang Nano U1, HDMI | HDMI straight out of the rear edge |

**Why two cables.** The Tang Nano has HDMI at one end and USB-C at the
other, so only one of them can reach the rear edge. HDMI does. A **short
USB-C extension with a 90° (left or right angle) plug** goes into the Nano's
USB-C, which faces the keyboard, and its panel-mount socket goes into the
rear wall at "POWER". It carries power and programming, so `make flash` and
the SD-card program's **Flash Nano…** work through the rear socket.
The Nano's microSD slot is under the module at that same USB-C end. A
**microSD extension lead** (card-shaped plug on a flat cable, female socket
on a small board) plugs in there, and its socket sits on the shelf behind
the slot in the right side.

There is room for the USB-C plug: the board leaves 15 mm between the Nano and
the keyboard, and the console's front wall is 10 mm from the Nano's USB-C
socket. **Use a compact 90° plug, no longer than 10 mm from the socket face,
with the cable leaving sideways,** not a straight plug.

Every net from the CoCo Nano board is unchanged: the same Nano pads, so the
same FPGA pins and the same bitstream. `NETLIST.md` in `../coconanopcb/`
is still the reference for the joystick, headphone and power nets. New
on this board are only the matrix nets.

### The keyboard

```
 1  2  3  4  5  6  7  8  9  0  :  -  BREAK CLEAR
 UP   Q  W  E  R  T  Y  U  I  O  P  @  LEFT RIGHT
 DOWN  A  S  D  F  G  H  J  K  L  ;   ENTER   MENU
 SHIFT   Z  X  C  V  B  N  M  ,  .  /    SHIFT
 CTRL ALT F1 F2 [        SPACE        ] MUTE VOL- VOL+
```

Every CoCo 2 key, plus the CoCo 3's four (CTRL, ALT, F1, F2), MENU (opens and
closes the on-screen menu, as F12 does) and the three volume keys. Each row
is 15 units wide (285.75 mm).

**The matrix.** There are 5 rows by 14 columns, with a 1N4148 per switch:
the anode is on the switch's pin 2 and the cathode is on the row. That
gives full n-key rollover with no ghosting. The Pico drives one row low at a
time and reads the 14 columns through its internal pull-ups:

| | Pico GPIO | Pico pins |
|---|---|---|
| ROW0-ROW4 | GP1-GP5 | 2, 4, 5, 6, 7 |
| COL0-COL6 | GP6-GP12 | 9-12, 14-16 |
| COL7-COL13 | GP16-GP22 | 21, 22, 24-27, 29 |

The Pico turns the switches into a USB-style key report, merges it with any
USB keyboards and sends it on to the FPGA. To the CoCo the switches are just
another keyboard (`tools/pico/coco_kbd.c`, "The built-in mechanical keyboard").
`tools/pico/keymatrix.h` is generated from `layout.py`, and
`tools/pico/run_tests.sh` checks it against simulated switches. **Set the
keyboard layout to COCO NATURAL** in the menu's settings: the keys are where a
CoCo has them. In PC MODERN, letters and digits are fine but SHIFT on the
number row follows PC conventions.

On a CoCo 2 core, ALT, F1 and F2 work as the TAPES, CARTS and DISKS menu
shortcuts, because those are the PC keys they send. On a CoCo 3 core they are
its ALT, F1 and F2. CTRL is sent as *right* Ctrl, which only the CoCo 3
reads, so it never opens the CARTS folder by accident.

The firmware is the same for both boards. On the CoCo Nano board those GPIOs
are unconnected: the columns read high and no key is ever seen.

**Rebuild the Pico firmware** (`tools/pico/build.sh`, see its README) and
flash `coco_kbd.uf2` to the Pico before first use. The `.uf2` in older
firmware zips does not scan the matrix.

### Building the board files

```bash
cd hardware/fullcoco
./make_fab.sh
```

This needs KiCad 10 (its `pcbnew` Python and `kicad-cli`) and
`rsvg-convert`. The last build gave 833 tracks and 34 vias, routing
complete, DRC 0 violations and 0 unconnected, all 364 pad connections
confirmed from the Gerbers, smallest drill 0.8 mm and narrowest track 0.3 mm.

## Parts list

**On the board** (all through-hole):

| Qty | Ref | Part |
|---|---|---|
| 61 | SW10-SW70 | Cherry MX compatible switches, **PCB-mount (5-pin)** |
| 61 | D10-D70 | 1N4148, DO-35 |
| 1 | U1 | Sipeed Tang Nano 20K, on 2 x 1x20 female headers (8.5 mm) |
| 1 | U2 | Raspberry Pi Pico (not W, no headers pre-soldered differently), on 2 x 1x20 female headers |
| 1 | U3 | MCP3008-I/P in a DIP-16 socket |
| 2 | J1, J2 | Lumberg 0105 06, 6-pin DIN 45322 right-angle socket |
| 1 | J3 | PJ-307 3.5 mm jack |
| 1 | J4 | 1x2 pin header, 2.54 mm |
| 1 | SW1 | 6 x 6 mm tactile switch, THT |
| 4 + 1 | C1-C4, C5 | 10 nF, 100 nF ceramic, 5 mm pitch |
| 1 | C6 | 1 µF ceramic, 5 mm pitch |
| 1 / 1 | C10 / C11 | 47 nF / 220 nF ceramic, 5 mm pitch |
| 1 | C12 | 220 µF 16 V electrolytic, 6.3 mm, 2.5 mm pitch (square pad is +) |
| 2 / 1 | R10, R11 / R12 | 220 Ω / 1 kΩ, 1/4 W axial, 10.16 mm |

**Keycaps:** any MX set with these sizes: 44 x 1u, 9 x 1.25u, 3 x 1.5u,
1 x 1.75u, 2 x 2.25u, 1 x 2.75u, 1 x 6.25u space bar. Blank caps are fine;
BREAK, CLEAR, MENU, the arrows and the volume keys are 1u-1.5u caps you may
want to relegend.

**Stabilisers:** PCB-mount (Cherry-style, screw-in or snap-in): 3 x 2u for
the two SHIFTs and ENTER, and 1 x 6.25u for the space bar.

**Off the board:**

| Qty | Part |
|---|---|
| 1 | USB-C extension, **90° male** to **panel-mount female** (2 screw holes), ~20-30 cm, USB 2.0 data is enough |
| 1 | microSD extension lead, microSD male to microSD (or full SD) female, ~20-30 cm |
| 1 | panel-mount momentary push-button, 7 mm hole (wired to J4 with a 2-pin Dupont lead) |
| 12 | M3 x 12 screws (into the printed pilot holes from underneath) |
| 4 | rubber feet, up to 10 mm across |
| 1 | micro-USB OTG adapter, if you use USB gamepads, exactly as before |

## Assembly

1. **Diodes first,** flat on the board, with the band to the **square pad**
   (the left one, toward the row wire). All 61 face the same way.
2. The stabilisers, if they are screw-in, before the switches.
3. The switches, from the top. Solder one pin each, check they sit flat,
   then the rest. The key name and its matrix position (`R2C5`) are printed
   on the back beside each switch.
4. The electronics, as for the CoCo Nano board (`docs/build_guide.md`): the
   resistors and capacitors, C12 the right way round, the DIP socket, J3,
   J4, SW1, the two DIN sockets (**buzz them first**, as on the Nano board),
   then the female headers.
5. Flash the Pico with the new `coco_kbd.uf2` and plug both modules in, USB
   ends to the rear (the silkscreen says which end).
6. Plug the USB-C extension into the Nano and the microSD extension into the
   Nano's card slot. Wire the reset button to J4.

**Before the case:** power it from the extension's panel socket, check
that HDMI shows the menu, and press every key. Each one should do what its
legend says.

## The case

`case/`: four STLs. The case is 309 x 182 mm overall, 10.5 mm deep at the
front deck and 33 mm at the console, split at the middle (x = 151) so
each part fits a 220 x 220 mm bed.

| File | Print |
|---|---|
| `fullcoco_base_left.stl`, `fullcoco_base_right.stl` | floor down, as they are |
| `fullcoco_top_left.stl`, `fullcoco_top_right.stl` | already turned upside down, the console's top on the bed. The keyboard deck's frame is then 14 mm up: use **support from the build plate only**, under the deck frame |

PLA or PETG, 0.2 mm layers, 3-4 walls, 20% infill.

- **Joining the halves:** pins of 1.75 mm filament (16 mm long) in the
  blocks at the seam, plus glue along the seam. The board is screwed to
  both halves, either side of the seam, and is what really holds them
  together.
- **Screws:** twelve M3 x 12, from underneath, through the base, the board's
  mounting holes and into the top's bosses. Each one clamps base, board and
  top together.
- The base has a pillar under the board every key or two (40 of them, each
  placed clear of every solder joint), so the board doesn't flex when you
  type.
- The rear wall is labelled RESET, USB, PHONES, JOY L, JOY R, POWER and HDMI,
  and the right side is labelled SD.

**Measure your off-board parts.** Panel-mount USB-C and microSD extensions
are not standardised. Their sizes are parameters at the top of
`case/fullcoco_case.scad`: `USBC_W/H/SCREWS`, `RESET_D`, `SD_W/H`, `SD_Y_PCB`,
`SD_SCREWS`. Change them (or the same numbers in `gen_case.py`) and
re-render:

```bash
cd hardware/fullcoco/case
python3 gen_case.py          # rewrites the .scad and renders all four STLs
# or one part:
openscad -D 'PART="top_right"' -o fullcoco_top_right.stl fullcoco_case.scad
```

`case/preview_*.png` show the printed parts assembled. `PART="all"` in OpenSCAD's GUI shows the assembled case with the board in it.
