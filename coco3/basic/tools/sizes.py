#!/usr/bin/env python3
# Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
"""sizes.py LISTING -- where the bytes go: per file, the most called
routines, long branches, and common instruction pairs (to find what a
shared routine would save)."""
import re, sys, collections
ins = []
rows = []
for l in open(sys.argv[1] if len(sys.argv) > 1 else 'build/nanobasic.lst'):
    m = re.match(r'^([0-9A-F]{4}) ([0-9A-F]+)\s+\(\s*(\S+?)\):\d+ (.*)$', l)
    if not m: continue
    rows.append((int(m[1], 16), len(m[2]) // 2, m[3], m[4]))
size = collections.Counter()
for i, (addr, n, f, src) in enumerate(rows):
    # a line's size is the distance to the next one (data lines list only
    # their first bytes); a jump in the addresses (org, padding) is not it
    if i + 1 < len(rows) and 0 <= rows[i + 1][0] - addr < 256 and f != 'nanobasic.asm':
        n = max(n, rows[i + 1][0] - addr)
    size[f] += n
    src = src.split(';')[0]
    if not src.strip(): continue
    toks = src.split()
    if not src[0].isspace(): toks = toks[1:]
    if not toks: continue
    op = toks[0].lower(); arg = toks[1] if len(toks) > 1 else ''
    ins.append((f, op, arg, n))
print('files', size.most_common(), 'total', sum(size.values()))
calls = collections.Counter(arg for f, op, arg, n in ins if op in ('lbsr', 'jsr', 'bsr'))
print('calls', calls.most_common(45))
lc = collections.Counter(arg for f, op, arg, n in ins if op.startswith('lb') and op not in ('lbsr', 'lbra') and n == 4)
print('long cond', sum(lc.values()), lc.most_common(20))
lb = collections.Counter(arg for f, op, arg, n in ins if op == 'lbra')
print('lbra', sum(lb.values()), lb.most_common(12))
pairs = collections.Counter()
for a, b in zip(ins, ins[1:]):
    if a[1] in ('lbsr', 'bsr', 'jsr') and b[1] in ('lbsr', 'bsr', 'jsr', 'lbra', 'bra', 'jmp'):
        pairs[(a[2], b[1], b[2])] += 1
print('pairs', pairs.most_common(30))
