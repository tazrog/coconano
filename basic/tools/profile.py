#!/usr/bin/env python3
"""profile.py PROFILE [N] -- where the time went, from cocomini -p.

Each instruction's cycles are put under the label it follows in
build/nanobasic.lst: once under the nearest global label (a routine, by
this source's habit of upper-case names), and once under the nearest
label of any kind.  The top N of each (default 25), with the share of the
whole.  RAM addresses (CHRGET in the direct page, the hooks) are named
too."""
import re, sys, os, collections
here = os.path.dirname(os.path.abspath(__file__))
lst = os.path.join(here, '..', 'build', 'nanobasic.lst')
labs = []
for l in open(lst):
    m = re.match(r'^([0-9A-F]{4}) [0-9A-F]*\s+\(\s*\S+\):\d+ {9}(\w+)', l)
    if m:
        labs.append((int(m[1], 16), m[2]))
labs.sort()
ram = {0x9F: 'GETNCH (RAM)', 0xA5: 'GETCCH (RAM)'}
prof = [(int(a, 16), int(c)) for a, c in (l.split() for l in open(sys.argv[1]))]
n = int(sys.argv[2]) if len(sys.argv) > 2 else 25
total = sum(c for _, c in prof)
import bisect
keys = [a for a, _ in labs]
def name(a, glob):
    if a < 0x8000:
        for base, nm in ram.items():
            if base <= a < base + 6: return nm
        return 'RAM $%04X' % a if a >= 0x100 else 'direct page'
    i = bisect.bisect_right(keys, a) - 1
    while i >= 0 and ((glob and not labs[i][1][0].isupper()) or re.match(r'[TQ][0-9A-F]{4}$', labs[i][1])):
        i -= 1
    return labs[i][1] if i >= 0 else '?'
for glob, title in ((True, 'routines'), (False, 'labels')):
    agg = collections.Counter()
    for a, c in prof:
        agg[name(a, glob)] += c
    print('--- by %s (%d cycles)' % (title, total))
    for k, c in agg.most_common(n):
        print('%6.2f%%  %10d  %s' % (100.0 * c / total, c, k))
