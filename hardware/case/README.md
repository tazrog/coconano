# Cases for the CoCo Nano board

## REV 6 (100 x 100 mm board): `gen_rev6_case.py`

**Two halves, top and bottom**, 105.8 x 105.8 x 32.1 mm closed, with a
close-fitting window for every connector: `rev6_case.stl` (the bottom half,
10.6 mm tall, 17.6 at the joystick tabs) and `rev6_lid.stl` (the top half,
21.5 mm, printed upside down as it comes). The walls are 2.5 mm thick, 0.4 mm
from the board's edges, and reach 22 mm over the board's top, clear of the
tallest parts (the DIN sockets, 19.5 mm; the Nano's HDMI, 18.6).

| Wall | Window | Size | Split |
|---|---|---|---|
| rear | Pico micro-USB (the keyboard's OTG plug) | 10 x 4.8 mm | whole in the top half |
| rear | **USB-C cable**, under the Pico | 6 x 6.5 mm | through it |
| rear | Tang Nano **HDMI** | 17 x 8 mm | whole in the top half |
| rear | **DISPLAY** button, under the HDMI | 5 mm round | through it |
| rear | **JOY LEFT**, **JOY RIGHT** | 15.6 mm round | steps up to their centres |
| right | **PHONES** | 7 mm round | through it |
| right | **microSD card**, in a finger dimple | 13 x 4 mm | through it |

**The split.** The halves meet in the middle of each port's window, so the
board, with everything that pokes into or through a wall (the DIN rings, the
headphone barrel, the DISPLAY button's plunger), drops into the bottom half with
those parts in the lower halves of their windows, and the top half comes down
over them. The line runs round the case 3 mm over the board's top (`SPLIT`),
which is the middle of PHONES and within 0.6 mm (`SNAP`) of the middle of the
USB-C cable slot, the microSD card and both buttons, so those are split on the
line itself. At each joystick socket it steps up to the ring's centre, 10 mm
over the board: the bottom half rises there as a **tab** with the lower half
of the ring cut in it, and the top half has a **notch** to match, 0.25 mm
(`FIT`) clear round the tab's sides and top. The flat of the line has no
gap: the halves sit on each other there.

The HDMI and the micro-USB are each stacked over a lower opening (DISPLAY, the
USB-C cable) in the same stretch of wall. One stretch can split at only one
height, and the lower opening has to be split for its part to go in, so those
two windows are whole in the top half. That works because neither socket
reaches into the wall (the modules stop at the board's edge; the script checks
it from their courtyards), so the top half comes down past them.

Where a plug has to reach a socket through the wall (HDMI, micro-USB, the
DINs) the wall is thinned from outside round the window to 1.2 mm, so the plug
seats; at the microSD card it is thinned to 1.2 mm too, as a dimple for a
finger.

**The button.** DISPLAY is a 6 x 6 mm right-angle tactile with a
round plunger long enough to reach out through the wall, as on the REV 3
case (RESET was the second, until 2026-11-25: the keyboard's Pause and End
reset now, and the front wall is plain): it has a plain 5 mm round hole on the plunger's axis, 3.5 mm above the
board, and no dimple. The split passes 0.5 mm under the hole's centre, which
the 4 mm plunger clears (checked). The board hangs the switch 1.3 mm past its
edge, so its body pokes 0.7 mm into the wall; a 1.1 mm pocket in the wall's
inside face takes it, through both halves.

**The USB-C cable.** The Nano's USB-C faces the front. Plug a USB-C cable
with a **90° plug** into it with the cable leaving to the **west** (toward the
Pico), lead it down in front of the Pico, back underneath it between its two
header rows (the Pico stands 8.5 mm up on them), and **lay it in the lower
half of its slot** in the rear wall under the Pico's micro-USB before the top
half goes on. A cable up to 5 mm thick fits. `../coconanopcb/renders/case_*.png`
show the route.

**Assembly.** The halves screw together from **underneath**, as a real
CoCo 2's do, so the top stays clean. Drop the board into the bottom half, lay
the USB-C cable in its slot, and put the top half on (its notches go over the
joystick tabs and its five posts come down onto the board's mounting
holes). Turn the case over and drive five
**M3 x 16 countersunk (flat-head, 90°) screws** (self-tapping, or machine
screws cutting their own thread) up through the floor: each goes through a
standoff and the board and 8.6 mm
into a 2.5 mm pilot in a top-half post, so each one holds the halves together and clamps
the board between standoff and post. The heads sit in 90° countersinks,
6.8 mm across and 0.2 mm below the underside, in bosses under the floor, so
the case stands flat. Print both
parts as they come, flat side down: PETG or PLA, 0.2 mm layers, no supports.

**Reinforcement**, for the places a print breaks:

- **Nothing thinner than three lines of a 0.4 mm nozzle** where the wall is
  thinned for a plug: 1.2 mm (`KEEP`; it was 1.0, and 0.8 at the card). The
  script fails if any is thinner.
- **The thinning stops at the edge of its own stretch of wall**, so the strips
  of wall between the windows on the rear keep their whole 2.5 mm.
- **The joystick tabs' top corners are rounded**, 1.5 mm (`SLOT_R`), and their
  feet are filleted into the split line by the same radius, so a crack has no
  sharp corner to start from; the top half's notches follow them. The script
  checks no window meets a rounded corner.
- **The top half's posts are as thick as their neighbours allow**, up to 8.5 mm
  (H1 and H2 8.5, H3 7.3, H4 and H5 7.5; they were all 7), for more plastic
  round each screw's pilot, and still flared into the top.
- **Webs tie the posts near a wall to that wall**: 2 mm thick, the full
  height under the top, from H1, H3, H4 and H5 to the side walls and from H3
  and H4 to the front, each clear of every part by 0.3 mm. A post is no longer
  a lone pillar.
- **The centre post (H2) is gusseted.** It has no wall near enough for a web,
  and a print snapped it where it meets the top. It now flares deeper and
  wider (6 mm down, 15 mm across, `LONE_FLARE_*`), and four tapered gussets,
  2 mm thick, run out from it under the top (`GUS_*`): 12 mm deep at the post,
  down to the rib depth at their ends. East and south go 13 mm out, west 9 mm
  (cut short by the Nano's USB-C plug), and north goes 15 mm on to the rib
  beside the vents, tying the post into the ribs. Any post with no web gets
  them, each arm cut short to clear every part by 0.3 mm. Print the top half
  with 4 or more perimeters as well as the 40% infill: a post's strength at
  its base is mostly in its walls.
- Also, as before: 2.5 mm walls and top, ribs under the top round the walls
  and beside the vents, a fillet inside the walls at the floor, and the
  standoffs flared into their bosses.

The weakest place left is the two horns of each joystick tab on the bottom
half, beside the ring: 2.5 mm wide, 7 mm tall and 1.2 mm thick, because the
plug's moulding needs the thinning and the strips of wall either side leave
no room for a wider tab. Handle the empty bottom half by its floor, not by
those horns.

**Vents.** Two groups of slots in the top toward the rear, one over each
half (`VENT_X`, with a 6 mm solid strip down the middle, `VENT_GAP`). The
slots run side to side, 1.8 mm wide on a 4 mm pitch, eight to a group,
covering the same 30 mm band (`VENT_Y`) the old front-to-back slots did. A
rib under the top runs either side of the band and down the strip between
the groups. The top carries no lettering.

**With the top half on, the Tang Nano's own S1 / S2 buttons cannot be reached.**
Use the keyboard: **F12** opens the menu. The **DISPLAY** button at the
rear, under the HDMI, steps through the four display modes without it.

```bash
cd hardware/case
python3 gen_rev6_case.py     # checks, then writes the .scad and .stl files
```

It reads `../coconanopcb/board_geometry.json`, so the windows follow the
parts if the board changes. Before writing anything it checks that every
part sits inside its window with 0.3 mm round it, that every part that
crosses a wall passes the split line both ways (so the board goes into the
bottom half and the top half comes down over it), that the HDMI and
micro-USB sockets stop at the board's edge, that the windows stay clear of
the floor and the top, that no strip of wall between two windows' stretches
is under 3 mm, that no standoff touches a pad, that the top half's posts miss
every part and the USB-C plug and its cable, that each screw bites 8 mm or
more into its post without reaching the pilot's end, and that the vents miss
the posts. Then `../coconanopcb/render.py`
renders the board in it, open (`case_*.png`), closed (`closed_*.png`) and
with the top half lifted off (`exploded_rear.png`). Without `openscad` it
still writes the `.scad` files, and exits 2.

## REV 1-5 (100 x 55 mm board)

The two cases below are for the earlier board and do not fit REV 6.

Two cases to print, both generated from the board's own footprint positions,
both in two halves with the board lying flat in the bottom one:

| Case | Closed | Made by | What it is |
|---|---|---|---|
| **Thin** | 107 × 61.1 × 23.5 mm | [`gen_case.py`](gen_case.py) | the length and thickness of a Color Computer Program Pak; the joystick and HDMI sockets stand up through the top; one screw |
| **Tall** | 121.2 × 61.1 × 30 mm | [`gen_tall_case.py`](gen_tall_case.py) | covers everything; a window round each plug; four corner screws |

PETG or PLA, 0.2 mm layers, no supports, for both. Each script runs its
checks first and writes nothing if one fails.

## The tall case

| File | What it is | Print it |
|---|---|---|
| `tall_case_base.stl` | the bottom half, 17 mm deep (18.6 with its lip), the board lies in it | floor down, as it comes |
| `tall_case_base.3mf` | the same bottom half, with its own Cura settings | open it in Cura instead of the STL: its Z seam is hidden (below) |
| `tall_case_lid.stl` | the top half, 13 mm | as it comes: it is written upside down, top on the bed |
| `tall_case_lid.3mf` | the same top half, with its own Cura settings | open it in Cura instead of the STL: its Z seam is hidden too |

**The base's seam, in Cura.** Every layer's outside wall starts and ends
somewhere, and lined up they leave a vertical seam. `tall_case_base.3mf`
carries the settings that put it on the curve of the back-left corner (the
joystick side's corner at the end away from the label), which faces away
in use and is not crossed by any opening: Z Seam Alignment **User
Specified**, **Z Seam Relative** on, Z Seam X **−61**, Z Seam Y **31** (from
the part's centre, +Y the back of the plate). They are the model's own
settings in Cura (per-model settings), so they go wherever it is moved on
the plate; keep it as it loads, joystick side to the back. With the STL, set
the same four by hand. A point aimed further off (Cura's own "Back Left")
puts the seam 30 mm along the back instead. Checked by slicing with Cura
5.13's own CuraEngine for an Ender-3 Pro: the seam is on the corner's curve
on every layer.

**The lid's seam** goes on the same corner, so the closed case has one seam
line, down the joystick side's corner at the end away from the label. The
lid prints upside down, turned over end to end, so in Cura that corner is
its **front** left: `tall_case_lid.3mf` carries Z Seam X **−61**, Z Seam Y
**−31**, the rest as the base's. Keep it as it loads, joystick side to the
front. Checked the same way: every layer of its walls starts on that
corner's curve (the other path ends are inside its openings).

The board sits exactly as in the thin case, on the same supports, against
the north side with its headphone jack at the east (label) end. What is
different:

- **Nothing stands out of it.** It is 30 mm tall, so the joystick sockets
  have 2.9 mm over them and the Tang Nano's HDMI socket 3.3 mm, under a
  closed top.
- **A window round each plug, closed all round**, sized to the plug with
  0.35 mm to spare: round holes for the two joystick plugs, a window for the
  HDMI plug (north), and for the keyboard's plug and the USB-C power plug
  (south). There are no notches open at the top for the cables. The HDMI
  window is 20.7 × 10.7 mm, for a plug moulding up to 20 × 10 mm
  (`HDMI_PLUG`; the thin case's notch takes 21 × 11).
- **The keyboard's window fits a micro-USB plug** (or a USB-C one, for a Pico
  that has USB-C): 11.7 × 7.7 mm, for a moulding up to 11 × 7 mm
  (`KEY_PLUG`). So use an **OTG cable** — a short lead with that plug on one
  end and a USB-A socket on the other — not the block-shaped OTG adapter,
  whose USB-A body will not go through. The plug's moulding has to come into
  the wall, because the Pico's socket is 3 mm in from the outside.
- **Split where nothing thin is left.** The halves meet at 17 mm, through the
  keyboard's and the HDMI's windows and near the middle of the joystick holes,
  with the reset hole wholly in the bottom half under 4 mm of wall (the
  headphone notch is open up to the seam, in the bottom half only).
- **A stepped joint.** The inner part of the bottom half's wall stands up
  1.6 mm as a 0.9 mm lip, and the top half's wall comes down outside it as a
  0.95 mm skirt, 0.15 mm clear, so neither wall is split thin.
- **Solid corners.** Each corner screw's boss is joined to its corner, and
  each screw head's counterbore has a foot round it, since it goes 1.4 mm up
  past the floor.
- **No screw at H1: a standoff holds the board.** A standoff comes down
  from the top onto the board's mounting hole (H1) and presses the board
  onto a post in the bottom half when the corner screws close the case. A
  2.8 mm pin on its end sits in the 3.2 mm hole, so the board cannot slide.
  The standoff is 22 mm long and prints as a pillar standing on the bed, so
  it is braced against snapping across its layers: a 12 mm cone at its root
  and three 1.6 mm fins down its east, north and south sides (the Tang Nano is under its west side), and is
  6 mm thick from just above the Nano's header up. All of it is widest at
  the top, so it prints without supports, and the script checks it stays
  0.5 mm clear of everything on the board.
- **Held still with crush points.** A print and a board are never exactly
  their drawings, so the board is not held by a nominal fit:
  - three pads 0.3 mm proud on the standoff's end press it down as the
    corner screws pull the halves together, and squash a little;
  - six ribs on the long walls (three a side) and four end stops (two an
    end) stand up from the floor round the board's edge, each wedge-tipped
    0.1 mm into the board's outline, so the board presses in snugly and the
    tips give.
  
  Their tops slope down to the tip, so the board's edge rides in. They stop
  under the board's top, clear of the joystick sockets that overhang its
  north edge, and away from the SD card's notch, the reset hole and the
  headphone notch. With the pin in H1 as well, the board cannot slide, turn
  or rattle.
- **The microSD card's slot** is in the south side: 30 mm wide at the Tang
  Nano's USB-C end, from the board's top up to just under the top, so the
  card goes in from the side. The top is closed over it but for vents, with
  a solid band 5.5 mm wide along the south wall over the slot.
- **The reset button** has a 7 mm round hole in the south side, right at its
  plunger: press it with a fingertip or a pen.
- **The Pico's BOOTSEL button** has a 2.5 mm hole in the top over it, and a
  tube down from the top to 1 mm over its plunger, so a straightened paper
  clip or a toothpick finds it: hold it down while plugging the Pico into a
  PC to update the keyboard's firmware, without opening the case. Its place
  comes from KiCad's 3D model of the Pico.
- **The headphone jack** is 5.7 mm in from the east end, through an 11 mm
  notch in the bottom half's wall: round under the jack and open right up
  through the top of the bottom half, so a fat moulding goes in. The top
  half's wall is whole and closes the notch over it.
- **Four corner screws**, M3 × 20 from underneath, their heads in
  counterbores, each up through a boss in the bottom half into a boss that
  comes down from the top. They sit past the board's two ends, which is why
  this case is 14 mm longer than the thin one. Its long sides stay where the
  thin case's are, 1 mm from the board's edges: the joystick plugs only seat
  with the wall that close to their sockets, and the same goes for the HDMI,
  the USB-C plug and the keyboard's plug. Those four are the only screws.
- **Vents**: one evenly spaced row of ten slots in the top over the Tang
  Nano, all 16 × 1.8 mm, from its FPGA to its USB-C end. The floor is solid: no vents under it.

![the tall case from above](tall_preview_top.svg)

![closed](tall_preview_closed.svg)

![from the south](tall_preview_south.svg)

Fitting it: put both modules on the board, lay it in the bottom half with
the joystick sockets against the north side and the headphone jack toward
its hole, and press it down past the ribs and stops until it sits on its
supports (a snug push). Put the top half on, with the standoff's pin into
the board's mounting hole, turn the case over and fit the four corner screws. Snug them
up and stop.

`gen_tall_case.py` checks everything `gen_case.py` checks (manifold, one
piece each, no overlap, the joint's clearance, nothing on the board
touching, every plug's and finger's way in, the supports, every screw's
head and thread), and also that the top is closed over the joystick and
HDMI sockets, that each corner boss meets its other half clear of the
board, that the seam either crosses each opening in a wall or is at least
2 mm from it, and that neither half has more than a trace of material
thinner than 0.85 mm (two lines of a 0.4 mm nozzle). That last one slices
each half into 0.2 mm cubes and measures the solid through each along x, y
and z; the rims of round faces read thin that way, which is the trace it
allows.

## The thin case

| File | What it is | Print it |
|---|---|---|
| `thin_case_base.stl` | the bottom half, 12.7 mm deep, the board lies in it | floor down, as it comes |
| `thin_case_lid.stl` | the top half, 10.8 mm | as it comes: it is written upside down, top on the bed |

Closed, it is **107 × 61.1 × 23.5
mm**: a real Program Pak's thickness, 1 mm shorter than its 108, and only as
wide as the board (the pak is 76).
The headphone jack's barrel ends in its hole in the label end's wall. The
board with both modules on it is taller than that inside, so the Tang
Nano's HDMI socket and the two joystick sockets stand up through openings in
the top: the HDMI socket 1.4 mm above it, the joystick sockets 1.8 mm. There is no cartridge connector and no
opening for one.

![closed](thin_preview_closed.svg)

### Where everything is

![from above](thin_preview_top.svg)

The board is 100 × 55 mm. It lies along the case, the way a Program Pak's
own board does, with its joystick end at the **label end**: the end that
stands out of the computer, with the game's name on it. The joystick sockets
and the power socket are on the board's two long edges, so the joysticks come
out of the long side, at the label end's corner.

| Where | What |
|---|---|
| **North side** (the board's north edge) | joysticks J2 and J1, nearest the label end, in one opening that runs up into the top; HDMI through a notch open at the top, because the plug is taller than the case |
| **Label end** (east) | the headphone jack |
| **South side**, 1 mm from the board's south edge | notches, open at the top, for the keyboard's OTG adapter, into the Pico's micro-USB, and for the USB-C power plug, into the Tang Nano; the microSD card's and the reset button's openings come down it too |
| **The top** | a wide opening (30 × 30 mm) over the Tang Nano's USB-C end, where the microSD card goes in under the Nano; it carries on through the south wall and down into the bottom half's wall, to the level of the board's top (`SD_NOTCH_Z`), so the card can be reached from the side as well as from above; an 11 mm one over the reset button, down the south wall to below its plunger (`RESET_NOTCH_Z`), which points straight out at the wall: press it from the side; 7 vent slots over the Nano's FPGA, where the top is thinned to 1 mm from below; an opening over the Nano's HDMI socket, which stands up through it; one over both joystick sockets; a slot over the OTG adapter |

The power plug and the OTG adapter reach only 3 mm in from the outside of
the case to their sockets, so any plug fits.

![the south side](thin_preview_opening.svg)

### How it goes together

- **The board lies on supports** in the bottom half: a ledge round its edge,
  ribs beside all four module header rows (pushing a module in is forty
  pins' worth of force), and round posts wherever the board would otherwise
  be more than 10 mm from a support. Every one is cut back clear of every
  solder joint. The underside is 2.8 mm off the floor, so trim the leads to
  2.5 mm or less.
- **One M3 × 12 screw from underneath,** its head in a counterbore, up
  through the board's mounting hole (H1) into a standoff that comes down from
  the top onto H1's ground pad. It clamps the board between the standoff and
  a boss in the bottom half, and it holds the halves together. It is the
  only screw: the case is as narrow as the board, with 0.5 and 2.4 mm beside
  it at the ends, so there is nowhere for another.
- **A tongue and groove** line the halves up: a 0.8 mm tongue along the bottom
  half's wall top, in a 1.1 mm groove in the top half's.

![section](thin_preview_section.svg)

Fitting it: put both modules on the board, lay it in the bottom half with
the joystick sockets against the north side and the headphone jack in its
hole in the label end, put the top half on, turn the case over and fit the
screw. Snug it up and stop. Self-tapping screws for plastic are best;
M3 machine screws cut their own thread. The bottom is flat: the screw's head
sits in its counterbore, flush.

### Height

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

### The checks

`gen_case.py` writes nothing unless all of these pass:

- both halves are closed manifold solids, at 107 mm long and the board's width, each
  in one piece, and they do not overlap; the tongue has its clearance in
  the groove;
- nothing on the board touches either half (a block model of every part,
  generous heights, the modules on their headers, the leads under the board);
- each plug has a clear way in: both DIN plugs, the HDMI plug, the OTG
  adapter, the headphone plug and the USB-C plug, and a finger at the
  microSD card and one at the reset button;
- no patch of the board is more than 10 mm from a support, and each module's
  header rows have ribs beside them;
- the screw's head sits in its counterbore and its shank ends in its pilot
  with at least 5 mm of thread, and the standoff lands on H1's pad.

## Pictures

`render_3d.sh` renders the board in the tall case with KiCad for the manual
(`docs/img/case_3d_cover.png`, the top see-through, and
`docs/img/case_3d_tall.png`, closed), and the closed tall case again
for the SD card program's icon (`docs/img/case_icon.png`, which it copies to
`sdcard/icon.png`; `./render_3d.sh icon` makes only that). It needs the
KiCad flatpak.

Needs the manifold3d package (`pip install manifold3d`).
