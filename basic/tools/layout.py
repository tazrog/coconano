#!/usr/bin/env python3
"""layout.py -- share the source files between the ROM's two halves
($8002-$9FFF and $A02A-$BFEF) by their relaxed sizes (tools/measure.sh),
largest first into whichever half has the room, and rewrite the two
include blocks in src/nanobasic.asm.  Run it when a half overflows."""
import re, subprocess, sys
out = subprocess.run(['tools/measure.sh'], capture_output=True, text=True).stdout
sizes = {f: int(n) for f, n in re.findall(r'(\S+\.asm) (\d+)', out)
         if f not in ('nanobasic.asm', 'defs.asm', 'stubs.asm')}
if not sizes:
    sys.exit('measure failed:\n' + out)
room = {'low': 0x2000 - 2 - 24, 'high': 0xBFF0 - 0xA02A - 24}   # a little slack
first = ['init.asm']                                  # stays where it is
# the low half as full as it can be (a subset sum), the rest high
rest = [f for f in sorted(sizes) if f not in first]
cap = room['low'] - sum(sizes[f] for f in first)
best = {0: []}
for f in rest:
    for t, fs in list(best.items()):
        u = t + sizes[f]
        if u <= cap and u not in best:
            best[u] = fs + [f]
low = best[max(best)]
high = [f for f in rest if f not in low]
room['low'] = cap - sum(sizes[f] for f in low)
room['high'] -= sum(sizes[f] for f in high)
if room['high'] < 0:
    sys.exit('it does not fit: %d bytes over' % -room['high'])
halves = {'low': first + sorted(low, key=lambda f: -sizes[f]), 'high': sorted(high, key=lambda f: -sizes[f])}
p = 'src/nanobasic.asm'
s = open(p).read()
def block(files):
    return ''.join('        include "%s"\n' % f for f in files)
s = re.sub(r'(fcc     "EX"[^\n]*\n\n)(?:        include "[^"]+"\n)+', lambda m: m[1] + block(halves['low']), s)
s = re.sub(r'(jmp     RESET[^\n]*\n\n)(?:        include "[^"]+"\n)+', lambda m: m[1] + block(halves['high'] + ['stubs.asm']), s)
open(p, 'w').write(s)
print('low  %5d free' % room['low']); print('high %5d free' % room['high'])
