"""Read fullcoco.kicad_pcb back and compare every pad's net with netlist.json,
which build_pcb.py writes from its own net table.  DRC checks clearances and
connectivity; this checks that each wire goes to the pin it was meant to.
Also checks the key matrix against layout.py and prints fab-limit numbers."""
import json, os, sys
import pcbnew
HERE = os.path.dirname(os.path.abspath(__file__)); os.chdir(HERE); sys.path.insert(0, HERE)
import layout
T = pcbnew.ToMM
declared = {k: {tuple(x) for x in v} for k, v in json.load(open('netlist.json')).items()}
b = pcbnew.LoadBoard('fullcoco.kicad_pcb')
actual = {}; nonet = []
for fp in b.GetFootprints():
    for p in fp.Pads():
        n = p.GetNetname()
        if n: actual.setdefault(n, set()).add((fp.GetReference(), p.GetNumber()))
        elif p.GetAttribute() != pcbnew.PAD_ATTRIB_NPTH: nonet.append((fp.GetReference(), p.GetNumber()))
fails = []
for nm, want in declared.items():
    have = actual.get(nm, set())
    for x in sorted(want - have): fails.append('%s: %s.%s declared, not on board' % (nm, *x))
    for x in sorted(have - want): fails.append('%s: %s.%s on board, not declared' % (nm, *x))
for nm in set(actual) - set(declared): fails.append('undeclared net ' + nm)
# MCP3008/ Nano connectivity spot checks, unchanged from the CoCo Nano board
for net, pins in {'KBD_TX': {('U1', '14'), ('U2', '1')}, '+5V': {('U1', '21'), ('U2', '40'), ('J5', '2')},
                  'SD_CS': {('U1', '8'), ('J5', '6')}, 'SD_MISO': {('U1', '11'), ('J5', '3')},
                  'AUD_RAW': {('U1', '33'), ('R10', '1')}, 'RESET_N': {('U1', '32')}}.items():
    if not pins <= actual.get(net, set()): fails.append('spot check ' + net)
# the matrix: every switch is in its key's column, every diode on its key's row
keys = layout.keys()
by_val = {}
sw = sorted([f for f in b.GetFootprints() if f.GetReference().startswith('SW') and f.GetReference() != 'SW1'],
            key=lambda f: int(f.GetReference()[2:]))
if len(sw) != len(keys): fails.append('switch count %d != %d' % (len(sw), len(keys)))
for k, f in zip(keys, sw):
    col = [p for p in f.Pads() if p.GetNumber() == '1'][0].GetNetname()
    if col != 'COL%d' % k['col'] or f.GetValue() != k['legend']:
        fails.append('key %s: pin 1 on %s, want COL%d' % (k['legend'], col, k['col']))
    d = b.FindFootprintByReference('D' + f.GetReference()[2:])
    row = [p for p in d.Pads() if p.GetNumber() == '1'][0].GetNetname()
    if row != 'ROW%d' % k['row']: fails.append('key %s: diode on %s' % (k['legend'], row))
for r in range(layout.NROWS):
    pin = str(layout.PICO_PIN[layout.ROW_GPIO[r]])
    if ('U2', pin) not in actual.get('ROW%d' % r, ()): fails.append('ROW%d not on Pico pin %s' % (r, pin))
for c in range(layout.NCOLS):
    pin = str(layout.PICO_PIN[layout.COL_GPIO[c]])
    if ('U2', pin) not in actual.get('COL%d' % c, ()): fails.append('COL%d not on Pico pin %s' % (c, pin))
smd = [f.GetReference() for f in b.GetFootprints() for p in f.Pads() if p.GetAttribute() == pcbnew.PAD_ATTRIB_SMD]
if smd: fails.append('SMD pads on ' + ', '.join(sorted(set(smd))))
tr = [t for t in b.GetTracks() if t.Type() == pcbnew.PCB_TRACE_T]
drills = [T(p.GetDrillSize().x) for f in b.GetFootprints() for p in f.Pads() if p.GetDrillSize().x]
print('nets declared %d, pads checked %d' % (len(declared), sum(len(v) for v in declared.values())))
print('smallest drill %.2f mm, narrowest track %.2f mm, %d tracks, %d vias, SMD pads: %d'
      % (min(drills), min(T(t.GetWidth()) for t in tr), len(tr),
         len([t for t in b.GetTracks() if t.Type() == pcbnew.PCB_VIA_T]), len(smd)))
for f in fails: print('FAIL', f)
print('check_pcb:', 'OK' if not fails else '%d FAILURES' % len(fails))
sys.exit(1 if fails else 0)
