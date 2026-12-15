# Cases for the CoCo Nano board

## REV 7 (100 x 100 mm board): `gen_coconano_case.py`

REV 7 (2026-12-10) is REV 6 with the FujiNet ESP32-DevKitC in the board's
south-west corner (its micro-USB window, added then, was dropped on
2026-12-11), and the lid post over H3 moves with the hole, to (61.5, 95.5),
east of the DevKitC. Everything below is otherwise as it was for REV 6.

**2026-12-14:**
- **A snug, oval USB-C pocket.** The extension's female end was 0.5 mm loose
  all round in a 12 x 6.5 mm rectangle, and it pulled out when a plug was
  pulled. The pocket is now cut to the owner's measured housing: a flat oval
  (a stadium, ends fully rounded), 11.2 x 5.6 mm and 16 mm long, with a
  flat grooved collar behind it, 7.6 x 3.8 mm, in a channel cut to it, so
  the body's back stands against a step on all four sides. It is 0.1 mm clear, and its crush ribs
  bite 0.25 mm. The window through the rear wall is the same oval, with a
  0.6 mm lead-in at its mouth.
- **No screws through H1, H2 (the centre) or H3** (mid-way along the
  south edge). The floor is flat under them, with no countersinks; a plain
  standoff inside still holds the board up at each, and the top half has no
  post over them (so H2's gusseted centre post is gone).
- **A screw along the west wall instead (W)**, level with H1: a 7.6 mm
  pillar in the west bay standing against the west wall and braced into it,
  like SW, holding the halves together. It leaves 8.3 mm between itself and
  the board's edge for the cable to run north up the bay. Four screws now:
  H4, H5, W and SW.
- **A snap clip at the board's north-west corner**, in the west bay just
  south of the USB-C clamp (`CLIP_*`). A 1 mm arm, 6 mm wide, stands 0.25 mm
  off the board's west edge. Its hook reaches 0.5 mm over the board's top,
  0.1 mm above it, and slopes back above that, so the board pushes it aside
  going in and it snaps over the edge. The arm's root is sunk into a slot in
  the floor (0.6 mm of floor left under it) for 7.1 mm of free length, so it
  bends about 2.2% going past. To lift the board out, ease the arm west.

**The west bay** (2026-12-11). The case runs **0.6 in (15.2 mm) further
west** than the board, 121.0 x 105.8 x 32.1 mm closed, for the USB-C power
port: a **90° USB-C extension, 0.66 ft** (right-angle male to straight
female). The right-angle end plugs into the Nano's USB-C with the cable
leaving **west**; the cable runs west between the H1 hole and the
DevKitC (an 8.4 mm corridor), drops into the bay, and runs north along the
bay's floor to the **female end**, which
lies at the bay's rear with its port **flush in the rear wall**, in line with
the other connectors. The female end is **clamped between the halves**: its
centre is on the split, so the bottom half has a solid block under it (5.2 mm
of plastic to the floor) and the top half a block over it, each with half the
pocket (0.1 mm clear round an oval 11.2 x 5.6 x 16 mm housing), two crush ribs biting
0.25 mm into the housing, walls beside it 2.0 mm on the east and, in the top half, 1.0 mm on the west (clear of the bottom half's lip; the bottom half's is solid to the wall), and a 6.6 mm
shoulder behind it, with a channel for the flat 7.6 x 3.8 mm collar, so a plug
pushed in pushes the housing against the shoulder. **Measure your extension's
female end** (`EXT_FEM_*` in the script) before printing. The slack (about
10 cm) loops in the bay between the clamp and the SW post.

The old round cable hole under the Pico's micro-USB, and the cradle under
the Pico before it, are gone, and so are its files, `coconano_usbc_cradle.*`.

**No window for the DevKitC's micro-USB** (2026-12-11): it isn't needed,
so the west wall is plain (the lip runs its whole length). To reflash the
DevKitC or reach its console, open the case.

**Two halves, top and bottom**, 121.0 x 105.8 x 32.1 mm closed (105.8 wide before the west bay), with a
close-fitting window for every connector: `coconano_case.stl` (the bottom half,
10.6 mm tall, 17.6 at the joystick tab) and `coconano_lid.stl` (the top half,
21.5 mm, printed upside down as it comes). The walls are 2.5 mm thick, 0.4 mm
from the board's edges, and reach 22 mm over the board's top, clear of the
tallest parts (the DIN sockets, 19.5 mm; the Nano's HDMI, 18.6).

| Wall | Window | Size | Split |
|---|---|---|---|
| rear | Pico micro-USB (the keyboard's OTG plug) | 10 x 4.8 mm | whole in the top half |
| rear | **USB-C power**, the extension's female end, in the west bay | 11.4 x 5.8 mm oval | through it (the housing is clamped) |
| rear | Tang Nano **HDMI** | 17 x 8 mm | whole in the top half |
| rear | **DISPLAY** button, under the HDMI | 5.5 mm round | through it |
| rear | **JOY LEFT**, **JOY RIGHT** | 15.6 mm round | steps up to their centres |
| right | **PHONES** | 7.5 mm round | through it |
| right | **microSD card**, in a finger dimple, a hood over its socket inside | 13 x 3.9 mm | through it |

**The split.** The halves meet in the middle of each port's window, so the
board, with everything that pokes into or through a wall (the DIN rings, the
headphone barrel, the DISPLAY button's plunger), drops into the bottom half with
those parts in the lower halves of their windows, and the top half comes down
over them. The line runs round the case 3 mm over the board's top (`SPLIT`),
which is within 0.2 mm of the middle of PHONES (its hole is 3.2 mm up, raised
0.2 mm on 2026-12-05) and within 0.6 mm (`SNAP`) of the middle of the
USB-C cable slot, the microSD card and both buttons, so those are split on the
line itself. At the joystick sockets it steps up to the rings' centres, 10 mm
over the board: the bottom half rises there as one **tab** across both
sockets, with the lower half of each ring cut in it, and the top half has a
**notch** to match, 0.1 mm (`TAB_FIT`) clear at the tab's sides and sitting on
its top, so no gap shows round it (it was 0.25 all round). Between the two
rings the line is level (2026-12-05; two steps at the same height less than
`STEP_JOIN`, 8 mm, apart become one): the top half used to have a 4.9 mm
tongue dropping between two tabs there. The flat of the line has no
gap: the halves sit on each other there.

The HDMI is stacked over a lower opening (DISPLAY) in the same stretch of
wall. One stretch can split at only one height, and the lower opening has to
be split for its part to go in, so the HDMI window is whole in the top half.
The Pico's micro-USB had the USB-C cable hole under it until 2026-12-11; it
is kept whole in the top half too, rather than stepping the split up to it. That works because neither socket
reaches into the wall (the modules stop at the board's edge; the script checks
it from their courtyards), so the top half comes down past them.

Where a plug has to reach a socket through the wall (HDMI, micro-USB, the
DINs) the wall is thinned from outside round the window to 1.2 mm, so the plug
seats; at the microSD card it is thinned to 1.2 mm too, as a dimple for a
finger.

**The microSD hood** (2026-12-13, inside). The card socket sits about 1 mm
in from the right wall, and its top is about 1 mm under the window's top
edge, so a card pushed in a little high could ride over the socket into the
case. The top half carries a small hood inside the wall over the socket's
mouth: a roof 0.2 mm above the socket, 5 mm in from the wall and 14 mm wide,
and a lead-in that slopes from the window's top edge down to the roof, so a
high card is steered down into the socket. The roof's top slopes at 45
degrees up into the wall, so the top half still prints top down with no
support. The hood is wholly above the split, and nothing changes outside the
case: the dimple is as it was.

**The button.** DISPLAY is a 6 x 6 mm right-angle tactile with a
round plunger long enough to reach out through the wall, as on the REV 3
case (RESET was the second, until 2026-11-25: the keyboard's Pause and End
reset now, and the front wall is plain): it has a plain 5.5 mm round hole on the plunger's axis, 3.5 mm above the
board, and no dimple. The split passes 0.5 mm under the hole's centre, which
the 4 mm plunger clears (checked). The board hangs the switch 1.3 mm past its
edge, so its body pokes 0.7 mm into the wall; a 1.1 mm pocket in the wall's
inside face takes it, through both halves.

**The USB-C cable.** See *The west bay* above. Plug the extension's
right-angle end into the Nano with the cable leaving west (if yours turns up
instead, let it rise and curve west under the top), run it west south of the
H1 hole, down into the bay and north along its floor, and press the female
end into its pocket at the bay's rear, port to the rear wall, before the top
half goes on. `../coconano_pcb/renders/case_*.png` show the route.

**Assembly.** The halves screw together from **underneath**, as a real
CoCo 2's do, so the top stays clean. Drop the board into the bottom half (the
clip at its north-west corner snaps over its edge), press
the USB-C extension's female end into its pocket and lay the cable, and put the top half on (its notches go over the
joystick tab, its wall goes down outside the bottom half's lip, and its four
posts come down, two onto the board's mounting holes and two into the bay,
one against its west wall and one in its south-west corner). Turn the case over and drive
four **M3 x 16 countersunk (flat-head, 90°) screws** (self-tapping, or machine
screws cutting their own thread) up through the floor and 8.6 mm into a
2.5 mm pilot in a top-half post. Two (H4, H5) go through a standoff and the
board, so they also clamp the board between standoff and post; the other two
(W and SW) go up pillars in the bay and only hold the halves together. The heads sit in 90° countersinks, 6.8 mm across and 0.2 mm below the
underside, in bosses under the floor, so the case stands flat. Print both
parts as they come, flat side down: PETG or PLA, 0.2 mm layers, no supports.

**The overlap** (`LIP_*` in the script). The join is stepped, not a plain
butt joint, so no gap shows through it. The inner 1.15 mm of the bottom
half's wall carries on 6.4 mm up past the split as a **lip**, and the top
half's wall is cut back from inside over it to a 1.2 mm **skirt**, 0.15 mm
clear, rounded at the corners so the skirt is 1.2 mm there too. The lip's top
edge is chamfered both sides, so the top half finds it. It lines the halves
up and takes any sideways knock. It runs everywhere a window's slot does not
cross the wall: it stops 0.5 mm short of each slot, and 2 mm short of a
joystick tab's or the microSD card's (whose wall is cut through, or thinned
from outside for the dimple), so the top half keeps 1.5 mm of full wall
between that and the cut-back, not a thin link. A stretch under 6 mm, between two slots or into a corner,
is left out, so there is none on the rear wall; there the joystick tab in
its notch, 0.1 mm clear at the sides and sitting on top, does the same job.

**The snap catches** (`SNAP_*`, 2026-12-05). No screw is within 57 mm of the
rear wall and it has no lip, so the rear corners (by the joysticks and PHONES)
could be pushed shut but sprang open again. Near each rear corner, on the
left and right walls (12 mm long, from 1.5 mm in from the rear), the bottom
half's lip carries a ridge on its outside face, 0.45 mm proud with 45° faces
above and below and a 0.4 mm flat crest, 3.2 mm over the split. The top half's
skirt has a groove to match, 0.1 mm bigger all round (the skirt is 0.8 mm
there). As the top half goes on, the lip's free end, cut off at the rear wall,
flexes in 0.3 mm and the ridge **clicks** into the groove, so the case stays
shut with or without the screws. Both faces are 45°, so with the screws out
the halves still **pull apart** by hand: grip the rear and lift the top half
straight off. No supports: the ridge and the groove are 45° overhangs at most.

**Reinforcement**, for the places a print breaks:

- **Nothing thinner than three lines of a 0.4 mm nozzle** where the wall is
  thinned for a plug: 1.2 mm (`KEEP`; it was 1.0, and 0.8 at the card). The
  script fails if any is thinner.
- **The thinning stops at the edge of its own stretch of wall**, so the strips
  of wall between the windows on the rear keep their whole 2.5 mm.
- **The joystick tab's top corners are rounded**, 1.5 mm (`SLOT_R`), and their
  feet are filleted into the split line by the same radius, so a crack has no
  sharp corner to start from; the top half's notch follows them. The script
  checks no window meets a rounded corner.
- **The south-west post** (2026-12-11, `SW_IN`). The mid-west post over H1
  is gone, and a post in the west bay's south-west corner, 5 mm in from the
  west and front walls, holds that side instead (the DevKitC fills the
  board's own south-west corner, so the board has no hole there). Its screw
  goes up an 8.5 mm pillar from the floor to the board's top, then into the
  post. H1 kept a plain standoff under the board, with no screw or post,
  and since 2026-12-14 so do H2 and H3; W, against the west wall level with
  H1, has the screw on that side.
- **The top half's posts are as thick as their neighbours allow**, up to 8.5 mm
  (SW 8.5, W 7.6, H4 and H5 7.5; they were all 7), for more plastic
  round each screw's pilot, and still flared into the top.
- **The four outer posts are moulded into the walls** (2026-11-29; they were
  tied to them by 2 mm webs). Each has a brace as wide as the post running
  from it to its wall, the full height under the top: SW to the left wall
  and the front, filling the corner,
  H5 to the right, H4 to the right wall and the front, filling the corner,
  and H3 (in its REV 7 place, east of the DevKitC) to the front, until H3's
  post went on 2026-12-14. Below the top of the bottom half's lip the brace stops 0.25 mm short
  of the wall, so the lip still rises past it; above, it runs 1 mm into the
  wall itself. SW is 8.5 mm wide; H4 and H5 are narrowed to 6.9 mm to
  stay 0.3 mm clear of the microSD module, as every brace is of every part.
- **A post with no wall near enough for a web is gusseted** (the centre post over H2 was, until H2's screw went on 2026-12-14; none is now). The centre post had no wall near enough for a web,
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

The weakest place left is the two outer horns of the joystick tab on the
bottom half, beside each ring: 2.5 mm wide, 7 mm tall and 1.2 mm thick,
because the plug's moulding needs the thinning and the strips of wall either
side leave no room for a wider tab. (Between the rings the tab is now one
piece, level at the top.) Handle the empty bottom half by its floor, not by
those horns.

**Vents.** Two groups of slots in the top toward the rear, one over each
half (`VENT_X`, with a 6 mm solid strip down the middle, `VENT_GAP`). The
slots run side to side, 1.8 mm wide on a 4 mm pitch, eight to a group,
covering the same 30 mm band (`VENT_Y`) the old front-to-back slots did.
They run the whole width of the top, west bay included, 5.4 mm in from the
inside of each side wall (`VENT_MARGIN`). Over the USB-C clamp at the bay's
rear, the west group's three rearmost slots, and part of the fourth, stop 1 mm into the clamp. From
outside they look the same as the rest. A
rib under the top runs either side of the band and down the strip between
the groups. The top carries no lettering.

**With the top half on, the Tang Nano's own S1 / S2 buttons cannot be reached.**
Use the keyboard: **F12** opens the menu. The **DISPLAY** button at the
rear, under the HDMI, steps through the four display modes without it.

```bash
cd hardware/coconano_case
python3 gen_coconano_case.py     # checks, then writes the .scad and .stl files
```

It reads `../coconano_pcb/board_geometry.json`, so the windows follow the
parts if the board changes. Before writing anything it checks that every
part sits inside its window with 0.3 mm round it, that every part that
crosses a wall passes the split line both ways (so the board goes into the
bottom half and the top half comes down over it), that the HDMI and
micro-USB sockets stop at the board's edge, that the windows stay clear of
the floor and the top, that no strip of wall between two windows' stretches
is under 3 mm, that no standoff touches a pad, that the top half's posts miss
every part and the USB-C plug and its cable, that each screw bites 8 mm or
more into its post without reaching the pilot's end, that the vents miss
the posts, and that the overlap
works: the lip 1.0 mm or more, the skirt 1.2 mm or more, and the braces from
the posts clear of the lip. Then `../coconano_pcb/render.py`
renders the board in it, open (`case_*.png`), closed (`closed_*.png`) and
with the top half lifted off (`exploded_rear.png`). Without `openscad` it
still writes the `.scad` files, and exits 2.

## Pictures

The REV 6 case's pictures come from `../coconano_pcb/render.py`:
`render.py manual` draws the manuals' (`docs/img/case_3d_cover.png`,
`case_3d_closed.png`, `case_3d_exploded.png`), and `render.py icon` the SD
card program's icon, the closed case (`docs/img/case_icon.png`, copied to
`sdcard/icon.png`).
