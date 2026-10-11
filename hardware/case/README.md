# A cartridge case for the CoCo2 Nano board

Two halves the length and width of a Color Computer **Program Pak**, generated
from the board's own footprint positions by [`gen_case.py`](gen_case.py):

| File | What it is | Print it |
|---|---|---|
| `case_base.stl` | the bottom half, 12.7 mm deep, the board lies in it | floor down, as it comes |
| `case_lid.stl` | the top half, 10.8 mm | as it comes: it is written upside down, top on the bed |

PETG or PLA, 0.2 mm layers, no supports. Closed, it is **108 × 76 × 23.5
mm**, a real Program Pak's size, measured by the owner (2026-10-11). The
board with both modules on it is taller than that inside, so the Tang
Nano's HDMI socket and the two joystick sockets stand up through openings in
the top: the HDMI socket 1.4 mm above it, the joystick sockets 1.8 mm. There is no cartridge connector and no
opening for one.

![closed](preview_closed.svg)

## Where everything is

![from above](preview_top.svg)

The board is 100 × 55 mm. It lies along the case, the way a Program Pak's
own board does, with its joystick end at the **label end**: the end that
stands out of the computer, with the game's name on it. The joystick sockets
and the power socket are on the board's two long edges, so the joysticks come
out of the long side, at the label end's corner.

| Where | What |
|---|---|
| **North side** (the board's north edge) | joysticks J2 and J1, nearest the label end, in one opening that runs up into the top; HDMI through a notch open at the top, because the plug is taller than the case |
| **Label end** (east) | the headphone jack |
| **South side**, 16 mm from the board's south edge | notches, open at the top, for the keyboard's OTG adapter, into the Pico's micro-USB, and for the USB-C power plug, into the Tang Nano |
| **The top** | a wide opening (30 × 30 mm) over the Tang Nano's USB-C end, where the microSD card goes in under the Nano; 7 vent slots over the Nano's FPGA, where the top is thinned to 1 mm from below; an opening over the Nano's HDMI socket, which stands up through it; one over both joystick sockets; a slot over the OTG adapter; a small one over the reset button, whose plunger points out of the board's edge |
| **Under the Tang Nano** | 11 vent slots in the floor |

The power plug and the OTG adapter reach 17 mm in from the outside of the
case to their sockets. A USB-C plug's moulding is usually long enough. A
short, stubby one may not be, so check yours.

![the south side](preview_opening.svg)

## How it goes together

- **The board lies on supports** in the bottom half: a ledge round its edge,
  ribs beside all four module header rows (pushing a module in is forty
  pins' worth of force), and round posts wherever the board would otherwise
  be more than 10 mm from a support. Every one is cut back clear of every
  solder joint. The underside is 2.8 mm off the floor, so trim the leads to
  2.5 mm or less.
- **Four M3 screws from underneath,** each head in a counterbore:
  - **M3 × 12** up through the board's mounting hole (H1) into a standoff
    that comes down from the top onto H1's ground pad. The board is clamped
    between it and a boss in the bottom half.
  - **M3 × 10** at three places along the south side, clear of the board,
    each into a boss in the top half.
- **A tongue and groove** line the halves up: a 0.8 mm tongue along the bottom
  half's wall top, in a 1.1 mm groove in the top half's.

![section](preview_section.svg)

Fitting it: put both modules on the board, lay it in the bottom half with
the joystick sockets against the north side and the headphone jack in its
hole in the label end, put the top half on, turn the case over and fit the
four screws. Snug them up and stop. Self-tapping screws for plastic are best;
M3 machine screws cut their own thread. There are four recesses underneath
for stick-on feet up to 8 mm across.

## Height

The inside is 20.7 mm from floor to top. From the floor: 2.8 mm under the
board, the 1.6 mm board, 11 mm to the modules' underside (`MODULE_Z`: 8.5 mm
female headers plus the modules' 2.5 mm header plastic). The Pico's top is
then **1.3 mm** under the top. Over the Tang Nano the top is thinned to 1 mm,
which leaves **0.8 mm** over its parts, taking the tallest of them, the USB-C
socket, as 3.3 mm. Only its HDMI socket (6.5 mm) is taller: it stands 1.4 mm
above the case, and the DIN sockets (19.5 mm tall) 1.8 mm, both through
their openings. If a part on your Nano is taller than 3.3 mm, change
`NANO_PARTS`. `MODULE_Z` is the one
number to measure before printing. If yours differ, change it and run
`gen_case.py` again: it refuses to write the STLs if anything would touch.

## The checks

`gen_case.py` writes nothing unless all of these pass:

- both halves are closed manifold solids, at the pak's outside size, each
  in one piece, and they do not overlap; the tongue has its clearance in
  the groove;
- nothing on the board touches either half (a block model of every part,
  generous heights, the modules on their headers, the leads under the board);
- each plug has a clear way in: both DIN plugs, the HDMI plug, the OTG
  adapter, the headphone plug and the USB-C plug, and a finger at the
  microSD card and one at the reset button;
- no patch of the board is more than 10 mm from a support, and each module's
  header rows have ribs beside them;
- each of the four screws' heads sits in its counterbore and its shank ends
  in its pilot with at least 5 mm of thread, and the standoff lands on H1's
  pad.

## Pictures

`render_3d.sh` renders the board in the case with KiCad for the manual
(`docs/img/case_3d_cover.png`, the top see-through) and the closed case for
the SD card program's icon (`docs/img/case_icon.png`; copy it to
`coco2_sdcard/icon.png`). It needs the KiCad flatpak.

Needs the manifold3d package (`pip install manifold3d`).
