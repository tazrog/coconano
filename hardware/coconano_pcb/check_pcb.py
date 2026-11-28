"""Production check for the CoCo 2 joystick board.

Run with the system KiCad's Python (make_fab.sh does):
    python3 check_pcb.py

This deliberately does NOT duplicate DRC.  DRC is the authority on clearance,
shorts, hole spacing and connectivity, and it is independent of build_pcb.py.
What DRC cannot know is what was *intended*: it will pass a board happily with
a track to the wrong pin.  So this reads the finished .kicad_pcb back and
checks it against the net list declared in build_pcb.py, which is the one class
of error the rest of the flow cannot catch.

It also prints the fab-limit numbers -- smallest drill, thinnest annular ring,
narrowest track -- so they can be compared against a manufacturer's stated
capability before any money is spent.
"""
import sys, pcbnew

T = pcbnew.ToMM
BRD = 'coconano_pcb.kicad_pcb'
SRC = 'netlist.json'

# --- what build_pcb.py says the nets are -------------------------------------
# Read as DATA, written by build_pcb.py itself.  This used to be scraped out of
# that file with a regex, which cannot work: GND is assembled with list
# comprehensions, so the scrape saw a fraction of it and reported two dozen
# false failures on a board that was correct.
import json
declared = {k: {tuple(x) for x in v}
            for k, v in json.load(open('netlist.json')).items()}
print(f"declared nets: {len(declared)}")

# --- what the board actually has ---------------------------------------------
b = pcbnew.LoadBoard(BRD)
actual = {}
nonet = []
for fp in b.GetFootprints():
    for p in fp.Pads():
        ref, num = fp.GetReference(), p.GetNumber()
        n = p.GetNetname()
        if n:
            actual.setdefault(n, set()).add((ref, num))
        elif p.GetAttribute() != pcbnew.PAD_ATTRIB_NPTH:
            nonet.append((ref, num or '-'))

fails = []

# 1. netlist parity
for nm, want in sorted(declared.items()):
    have = actual.get(nm, set())
    if have != want:
        for x in sorted(want - have):
            fails.append(f"{nm}: {x[0]}.{x[1]} declared but NOT on the board")
        for x in sorted(have - want):
            fails.append(f"{nm}: {x[0]}.{x[1]} on the board but NOT declared")
for nm in sorted(set(actual) - set(declared)):
    fails.append(f"net {nm} exists on the board but is not declared")
print("net parity:", "OK" if not fails else f"{len(fails)} problem(s)")
for nm in sorted(declared):
    print(f"   {nm:9} {len(declared[nm]):2d} pads")

# 2. a net with one pad connects nothing
for nm, want in sorted(declared.items()):
    if len(want) < 2:
        fails.append(f"net {nm} has only {len(want)} pad - it connects nothing")

# 3. breaks: KiCad's own connectivity engine
conn = b.GetConnectivity()
conn.RecalculateRatsnest()
un = conn.GetUnconnectedCount(True)
print(f"\nunconnected items (breaks): {un}")
if un:
    fails.append(f"{un} unconnected item(s) - a net is broken")

# 4. pads carrying no net at all
print(f"pads with no net: {len(nonet)}")
if nonet:
    byref = {}
    for r, n in nonet:
        byref.setdefault(r, []).append(n)
    for r in sorted(byref):
        print(f"   {r}: {len(byref[r])} ({','.join(sorted(byref[r])[:8])}"
              f"{'...' if len(byref[r]) > 8 else ''})")

# 5. fab limits actually used
drills, rings, widths, vias = [], [], [], []
for fp in b.GetFootprints():
    for p in fp.Pads():
        d = min(T(p.GetDrillSize().x), T(p.GetDrillSize().y))
        if d > 0:
            drills.append(d)
            if p.GetAttribute() != pcbnew.PAD_ATTRIB_NPTH:
                ring = min(T(p.GetSize().x) - T(p.GetDrillSize().x),
                           T(p.GetSize().y) - T(p.GetDrillSize().y)) / 2.0
                rings.append((round(ring, 3), fp.GetReference(), p.GetNumber()))
for t in b.GetTracks():
    if t.Type() == pcbnew.PCB_TRACE_T:
        widths.append(T(t.GetWidth()))
    elif t.Type() == pcbnew.PCB_VIA_T:
        vias.append((T(t.GetDrill()), T(t.GetWidth())))
print(f"\nsmallest drill        {min(drills):.3f} mm")
rings.sort()
print(f"thinnest annular ring {rings[0][0]:.3f} mm  ({rings[0][1]}.{rings[0][2]})")
print(f"narrowest track       {min(widths):.3f} mm   ({len(widths)} tracks)")
if vias:
    print(f"smallest via          {min(v[0] for v in vias):.3f} mm drill / "
          f"{min(v[1] for v in vias):.3f} mm pad   ({len(vias)} vias)")
print(f"board outline         {T(b.GetBoardEdgesBoundingBox().GetWidth()):.2f}"
      f" x {T(b.GetBoardEdgesBoundingBox().GetHeight()):.2f} mm")

# 5b. how much material is left between a hole and the board edge.  Worth its
# own number because J3 sits ON the east edge: its two forward locating holes
# are the closest things on the board to falling off it, and a fab that wants
# more than this will either move them or break out.
bb = b.GetBoardEdgesBoundingBox()
x0, x1 = T(bb.GetLeft()), T(bb.GetRight())
y0, y1 = T(bb.GetTop()), T(bb.GetBottom())
worst = None
for fp in b.GetFootprints():
    for p in fp.Pads():
        dx, dy = T(p.GetDrillSize().x), T(p.GetDrillSize().y)
        if dx <= 0:
            continue
        cx, cy = T(p.GetPosition().x), T(p.GetPosition().y)
        gap = min(cx - dx/2 - x0, x1 - cx - dx/2,
                  cy - dy/2 - y0, y1 - cy - dy/2)
        if worst is None or gap < worst[0]:
            worst = (gap, fp.GetReference(), p.GetNumber() or 'NPTH')
print(f"hole to board edge    {worst[0]:.3f} mm  ({worst[1]}.{worst[2]})")
if worst[0] < 0.25:
    fails.append(f"{worst[1]}.{worst[2]} hole is only {worst[0]:.3f} mm from the "
                 f"board edge - most fabs want 0.25 mm or more")

# 6. zones filled
zs = [z for z in b.Zones() if not z.GetIsRuleArea()]   # keep-out areas never fill
unfilled = [z for z in zs if not z.IsFilled()]
print(f"zones {len(zs)}, unfilled {len(unfilled)}")
if unfilled:
    fails.append(f"{len(unfilled)} zone(s) not filled - the pour is not in the gerbers")

print()
if fails:
    for f in fails:
        print("FAIL:", f)
    sys.exit(1)
print("PASS: net list matches the source, nothing unconnected, zones filled")
