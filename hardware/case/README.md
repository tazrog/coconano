# A printed case for the CoCo2 Nano board

Two parts, generated from the board's own footprint positions by
[`gen_case.py`](gen_case.py):

| File | What it is | Print it |
|---|---|---|
| `case_base.stl` | the tray the board drops into | floor down, as it comes |
| `case_lid.stl` | the cover, with every connector opening | **top down** — the file is already flipped |

Closed, the case is **108.5 × 64 × 34 mm**. **One M3 screw** holds it all
together: in from underneath, through the base, through the board's centre
hole and into a standoff that comes down from the lid. (Until 2026-09-28 the
lid snapped on with six tabs; they were taken out in favour of the screw.)

It is **plain** (since 2026-09-29; it was styled as a little CoCo 2 before):
a box with its four vertical corners rounded to 5.6 mm and its top and bottom
edges left sharp. On top there are five vents over the Tang Nano's FPGA (more
in the floor underneath) and an **icon over each connection** (since
2026-10-02). Every opening is cut close round what passes through it.

![closed](preview_closed.svg)

## The icons on top

![top](preview_top.svg)

| Icon | Where | Over |
|---|---|---|
| HDMI socket outline and "HDMI" | north | the HDMI window |
| J1, J2 | north | the two joystick DIN sockets |
| keyboard | south | the Pico's micro-USB: the keyboard's OTG adapter |
| lightning bolt | south | the Tang Nano's USB-C power slot |
| SD card | south, beside the bolt | the same slot: the microSD card goes in here, under the module |
| circular arrow | south | the reset slot |
| speaker | east | the headphone jack |

They are **sunk `ICON_D` = 0.6 mm into the top**, not raised. The lid prints
top down, so the top is the first layer. Raised icons would be printed first
and the lid would stand on them. Sunk ones are only gaps in the first three
layers, the fourth layer bridges over them, and the top lies flat on the bed
and prints evenly. The ceiling keeps 1.4 mm under them.

Every line is `ICON_W` = 1.0 mm wide, and filled shapes have their corners
rounded to the same pen. The script checks each icon every time:
- it is sunk in solid top, at least 1.5 mm from the vents and 2.5 mm from the
  edge;
- no line, and no land between two lines, is narrower than 0.9 mm. This is
  tested by opening and closing the shape, and the test does catch 0.85 mm.

If a slicer's elephant's foot closes them up, turn on its compensation. Paint
wiped across the top and off again fills them in a contrasting colour.

The letters are a small stroke font in `GLYPHS`, with only the seven letters
used. The icons are placed in the `ICONS` list, in board coordinates, so they
follow the board if it moves.

![exploded](preview_exploded.svg)

## Openings

| Side | Opening | For |
|---|---|---|
| North | two round holes, ⌀15.5 | the joystick DIN sockets, J1 (right) and J2 (left) |
| North | window, 21.7 × 11.7 mm | the Tang Nano's HDMI |
| South | slot, 14 mm wide, open up from the lid's edge | the Tang Nano's USB-C (power, and flashing the FPGA) **and its microSD card**, which goes in underneath the module at this end |
| South | window, 12.7 × 8.7 mm | the Pico's micro-USB: the keyboard's OTG adapter |
| South | round-topped slot, 5 mm, open up from the lid's edge | the **reset** button: press it with a pen tip or an opened paper clip -- the plunger is 4.7 mm in, at the board's edge; the slot lets the lid slide down over it |
| East | round-topped slot, 6.6 mm | the headphone jack's barrel |
| Top | five vents, 16 × 1.8 mm | over the Tang Nano's FPGA |
| Top | seven icons, sunk 0.6 mm | one over each connection: see below |
| Underneath | seven vents, and a counterbored hole in the centre | the FPGA again, and the M3 screw |

Each window is the outline of the plug that goes through it -- a 21 × 11 mm
HDMI moulding, a 12 × 8 mm OTG adapter -- plus
0.35 mm all round, and the clash check pushes each of those plugs in through
it every time the case is generated. The windows are closed all round: the lid
still drops straight on, because nothing but the headphone jack's barrel
stands out past the board edge. That one stays a slot up from the lid's bottom
edge, 0.3 mm clear of the barrel.

The other slot is the Tang Nano's USB-C end, kept the way it always was: the
microSD card goes in at that end, under the module, and the slot leaves room
for fingers as well as the plug.

## Assembly

1. Drop the board into the base. It rests on three kinds of support, all
   stopping short of every solder joint underneath:
   - **a ledge** around the board's edge;
   - **ribs** either side of all four female-header rows. Pushing a module
     into its headers is forty pins' worth of force, and the board needs
     holding right beside the pins;
   - **round posts**: one under the centre of each DIN socket, where a
     joystick plug pushes, and more wherever the board would otherwise go
     10 mm unsupported.
2. **Put the lid on.** Its skirt slides down over a band round the top of the
   base, which lines the two halves up. The lid's **standoff** comes down
   onto the board's round ground pad at the centre hole.
3. **Turn the case over and fit the screw:** an **M3 × 12 pan head** (ISO
   7045, 5.6 mm head), up through the counterbored hole in the base, through
   the board's centre hole, into the standoff's 2.5 mm pilot. A self-tapping
   screw for plastic is best; an ordinary M3 machine screw also cuts its own
   thread in the pilot. Snug it up and stop: it clamps the board between the
   base's boss and the standoff, and the same screw holds the lid on. It
   engages about 7 mm; the pilot is 14 mm deep, so an M3 × 16 fits too.
   **To open it,** take the one screw out and lift the lid off.
4. Optional: four stick-on feet, up to ⌀8 mm, in the shallow recesses under
   the base.

![supports](preview_supports.svg)

The Tang Nano's own S1 and S2 buttons, and reflashing the Pico (which has to
come out of its socket), need the lid off.

## Checked, every time it is generated

`gen_case.py` builds a rough model of the board — the PCB, every part at a
generous height, both modules on their headers, and the solder tails
underneath. It also models the plug of every cable. It will not write a case
unless all of these hold:

- base and lid are closed, manifold solids that do not overlap;
- **nothing on the board touches either part**;
- every plug — both DIN plugs, HDMI, USB-C, the OTG adapter, the headphone
  plug — has a clear way in from outside;
- the supports under the board miss every solder joint, and no patch of
  board is more than 10 mm from one;
- all four header rows have a rib beside them;
- nothing in the lid touches a part — the four female headers are in the
  model too — and both halves really do meet the board;
- each icon on the top is sunk in solid top, clear of the vents and the edges,
  with no line or land under 0.9 mm;
- the screw: its head fits the counterbore without standing proud, an M3 × 12
  passes the base and the board's hole and ends inside the standoff's pilot,
  it engages at least 5 mm, the standoff lands on the board's pad, and nothing
  on the board stands within 3.2 mm of it.

## The screw

`SCREW_LEN`, `PILOT_R`, `PILOT_DEPTH`, `HEAD_R` and `STAND_R` are at the top
of `gen_case.py`. The standoff is 5.6 mm across where it lands, the width of
the board's ground pad round the hole, and flares to 9 mm at the ceiling. The
boss under the board widens to 8.4 mm below the level of any solder tail, so
the counterbore for the head has wall round it. If the self-tapping screw is
too tight in your printer's plastic, open `PILOT_R` by 0.05 mm. A brass
heat-set insert is not an option here: its ~4 mm hole would leave 0.7 mm of
wall, and the standoff cannot be made wider -- the Tang Nano's edge is 3.6 mm
from the hole centre.

## Measure these first

Four numbers could not be taken from the PCB files, because they belong to
the modules. They are parameters at the top of `gen_case.py`:

| Parameter | Default | What to measure |
|---|---|---|
| `FEMALE_H` | 8.5 mm | the height of your 2.54 mm **female** headers on the board. 8.5 mm is standard; low-profile ones are about 5 mm |
| `MALE_SPACER` | 2.5 mm | the plastic strip of the module's own **male** header, which sits on top of the female header |
| `JACK_Z` | 3.0 mm | the headphone barrel's centre above the board |
| `SW_Z` | 3.5 mm | the reset plunger's centre above the board |

The first two add up to `MODULE_Z`, the height of the modules' underside above
the board: 11.0 mm by default. The quickest check is to measure that directly,
with a module plugged in. The HDMI and micro-USB windows follow it, and
they are only 0.35 mm bigger than the plugs now, so **measure it**: a module
sitting 1 mm higher or lower than assumed puts the plug against the window's
edge.

## Regenerating

```bash
python3 hardware/case/gen_case.py
```

It needs the `manifold3d` package. `pip install manifold3d` is the usual way.
On a machine without pip — Pop!_OS and Ubuntu ship without it — a wheel is
just a zip, so it can be unpacked straight into your own Python library
folder, no sudo:

```bash
D="$(python3 -c 'import site; print(site.getusersitepackages())')"
mkdir -p "$D" && cd "$D"
curl -LO https://files.pythonhosted.org/packages/9e/04/91323ab10f23d185931b572622589673ec561a8106fa1ae0f2fc876fb960/manifold3d-3.5.4-cp312-cp312-manylinux_2_27_x86_64.manylinux_2_28_x86_64.whl
python3 -m zipfile -e manifold3d-*.whl . && rm manifold3d-*.whl
```

That wheel is for Python 3.12 on x86-64 Linux; for another Python, pick the
matching file from [PyPI](https://pypi.org/project/manifold3d/#files).

It prints its checks and ends with `FAILS 0`. If the board is ever changed,
re-export `board_geometry.json` first (see `tools/make_manual.sh`) — the case
follows it.

Suggested print: **PETG** (or PLA), 0.2 mm layers, 3 walls, 20% infill, **no
supports** for either part:

- **Base:** floor down, as it comes. The screw's counterbore opens on the
  bed; its ceiling is a short 6 mm bridge.
- **Lid:** top down; the file is already flipped. The top is the first
  layer, so it comes out flat.
  - The windows and DIN holes are in the walls, and their tops (bottoms, as
    it prints) are short bridges -- 22 mm for HDMI -- or arcs.
  - The icons are the first three layers. Check in the slicer's preview that
    their lines have not closed up, and if they have, turn on elephant's-foot
    compensation.
  - The reset slot's round top is a 5 mm arc and prints without support,
    like the headphone jack's.
