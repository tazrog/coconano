# Cases for the CoCo Nano board

## REV 7 (100 x 100 mm board): `gen_coconano_case.py`

REV 7 (2026-12-10) is REV 6 with the FujiNet ESP32-DevKitC in the board's
south-west corner (its micro-USB window, added then, was dropped on
2026-12-11); H3 moves to (61.5, 95.5), east of the DevKitC, and the
bottom's standoff with it.

**Three parts** (2026-12-18), 121.0 x 107.3 x 32.1 mm closed, snapped
together, one screw. It replaced the two halves (top and bottom, split
through the windows, four screws) of 2026-11 to 2026-12-14; those are in the
git history.

| File | Part | Print |
|---|---|---|
| `coconano_lid.stl` | **Top**: the top, the front, west and east walls, all the way down to the table. The PHONES and microSD windows, the microSD hood inside, one post down on to the board at H2 | as written, upside down |
| `coconano_back.stl` | **Back panel**: a flat plate, sunk 1.5 mm into the rear of the case. Every rear window, and the USB-C tunnel on its inside | as written, flat on its outside face |
| `coconano_case.stl` | **Bottom**: a 2 mm plate, the standoffs, and the fork behind the USB-C end | flat |

`coconano_lid_assembled.stl` and `coconano_case_assembled.stl` (the bottom
and back panel together) are the parts in place, for the renders.

PLA, 0.2 mm layers, no supports: every overhang is 45 degrees or a short
bridge (the tunnel's roof, the groove under the back panel), and the snaps
bend along their layers, or across them only a little.

**The joints, all inside**, so from outside the case is smooth, with seams
only round the back panel and under the plate:
- **Bottom in the top.** The walls' foot is thinned from inside by 1.2 mm
  over the plate's 2 mm (`RECESS`), so the plate's top edge stops against the
  step and its underside is flush with the walls'. Ridges on the plate's
  edge, 0.3 mm proud and 45 degrees both ways (`PR_*`), push the walls out
  0.2 mm going past and click into grooves in them, three on each wall: the
  walls flex, so it is snug and still pulls apart.
- **Back panel, sunk** (2026-12-19). The top's walls and roof run 1.5 mm
  (`SUNK`) past the panel's outside face, and the rear corners are rounded
  1 mm (`R_REAR`) so the rim round the panel keeps a face. The walls are
  rebated 1.2 mm from inside (`RAB`, the same as the foot's recess). The
  panel is that much wider each side, and it stops on the rebate's
  shoulders. It goes on from behind, over the rear connectors, 1.25 mm low
  (`P_SLIDE`), and then slides up: its top edge goes into a 1 mm groove
  under the roof, behind the **top's lip** (the roof's rim, 0.85 mm over the
  edge). The DISPLAY hole is a slot 1.25 mm taller, and the inside face is
  cleared 0.4 mm round the DIN barrels, so it can slide past them.
- **Bottom's lip.** The plate runs to the rear face, and a lip 1.2 mm tall
  (`P_BL`), flush with the rear face, stands behind the panel's bottom
  edge. Its rib (`RIB_LOCK_*`) sits in a groove under the panel. With the
  bottom on, the panel is held between the two lips and cannot come out.
- **Snaps, more secure** (2026-12-19). The plate's ridges are 0.45 mm proud
  (0.35 mm into the walls, was 0.2) and run longer. They keep a 45 degree
  lead-in on top, but the catch underneath is steep (`PR_CATCH`, 66 degrees
  off the wall), so it clicks on easily and takes real force to pull off.

**The screw.** One M3 x 16 countersunk, up through the bottom at H2, the
board's centre hole, through the board, 8.6 mm into a 2.5 mm pilot in the
top's post. The post is 8.5 mm thick, flared into the top and with four
gussets under it. H1, H3, H4 and H5 are plain standoffs.

**The USB-C power port.** The 90 degree extension as before (see *The west
bay* below): its right-angle end in the Nano's USB-C, the cable west into the
bay. Its female end (measured 11.2 x 5.6 mm, a flat oval, 16 mm long, its
flat collar 7.6 x 3.8) slides into a **tunnel** on the back panel's inside
from inside, socket first, 0.25 mm clear all round (11.7 x 6.1, `TUN_*`),
until its face stops on a **lip** 0.8 mm thick at the outside. The lip's
opening, 9.8 x 4.2, holds 0.7 mm of the face all round and leaves a plug's
metal shell (8.34 x 2.56) 0.7 mm round it. A plug whose moulding is bigger
than the opening stops 0.8 mm short of the socket, which still makes contact.
When the bottom goes on, its **fork** stands behind the female end, a slot
round the collar (8.8 mm wide, 2026-12-19: 0.4 mm wider), its prongs on the end's back either side, braced back
along the floor, so pushing a plug in cannot push the end back. The end's
centre is 8.5 mm up (`ZC`), the tunnel on a foot down to the plate.

**Going in.** The PHONES barrel pokes 3.5 mm past the board's east edge, into
the east wall, so the board goes into the (upside-down) top 3.5 mm west of
its place, in the room the west bay gives, and slides east: the barrel into
its hole, the microSD socket under the hood (its roof is over the socket at
both ends of the slide). The script checks that nothing else hangs in the
board's path: the post and its gussets are clear of every part all the way.

**The microSD window and hood**: 0.5 mm higher than before (`SD_RAISE`,
2026-12-18), and 0.3 mm north, toward the joysticks (`SD_NORTH`, 2026-12-19), the window 1.3-5.2 mm over the board and the hood's roof 4.25,
0.7 mm over the socket.

**Assembly.**
1. The extension's right-angle end into the Nano, cable leaving west.
2. The top upside down; the board in, parts down, 3.5 mm west; slide it east.
3. The female end into the back panel's tunnel from inside, until it stops.
4. The back panel on from behind, held low, until it stops on the shoulders,
   then slid up behind the top's lip; the cable along the bay.
5. The bottom pressed on until it clicks.
6. The screw, from below, at the middle.

To open: the screw out, the bottom off (a fingernail notch under its rear
edge), the back panel slid down and off, the board slid west and lifted out.

**The west bay** (2026-12-11). The case runs 0.6 in (15.2 mm) further west
than the board, for the USB-C power port: a 90 degree USB-C extension, 0.66
ft (right-angle male to straight female). The right-angle end plugs into the
Nano's USB-C with the cable leaving west; the cable runs west in front of the
Pico into the bay, and back along its floor to the female end at the bay's
rear. The DevKitC's micro-USB has no window: it isn't needed.

**The windows**, left to right from the front:
- back panel: USB-C power (the lip, in the bay), Pico micro-USB (10 x 4.8),
  Tang Nano HDMI (17 x 8), DISPLAY's 5.5 mm hole under it, JOY LEFT and JOY
  RIGHT (15.6 mm round). The panel is flush round all of them, its full
  2.5 mm (2026-12-18: no outside thinning, at the owner's word); DISPLAY's
  body sits in a pocket in the panel's inside face.
- east wall: PHONES (7.5 mm round), the microSD card (13 x 3.9, thinned
  round it).
- west and front: none.

**Vents.** Two groups of side-to-side slots in the top toward the rear, with
ribs under the top either side of the band, between the groups and along the
walls.

**With the case closed, the Tang Nano's own S1 / S2 buttons cannot be reached.**
Use the keyboard: **F12** opens the menu. The **DISPLAY** button at the
rear, under the HDMI, steps through the four display modes without it.

```bash
cd hardware/coconano_case
python3 gen_coconano_case.py     # checks, then writes the .scad and .stl files
```

It reads `../coconano_pcb/board_geometry.json`, so the windows follow the
parts if the board changes. Before writing anything it checks that every
part sits inside its window with 0.3 mm round it, that the HDMI and
micro-USB sockets stop at the board's edge, that the windows stay clear of
the plate and the top and of each other, that no standoff touches a pad,
the board's way in, that the post and its gussets and flare miss every part
and the USB-C plug all along it, the screw's bite, the tunnel, lip and fork
(and the fork's root stress in PLA), the snaps' strain and the wall left at
their grooves, and the hood. Then `../coconano_pcb/render.py` renders the
board in it, open (`case_*.png`), closed (`closed_*.png`) and with the top
lifted off (`exploded_rear.png`). Without `openscad` it still writes the
`.scad` files, and exits 2.

## Pictures

The case's pictures come from `../coconano_pcb/render.py`:
`render.py manual` draws the manuals' (`docs/img/case_3d_cover.png`,
`case_3d_closed.png`, `case_3d_exploded.png`), and `render.py icon` the SD
card program's icon, the closed case (`docs/img/case_icon.png`, copied to
`sdcard/icon.png`).
