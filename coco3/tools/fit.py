#!/usr/bin/env python3
"""fit.py [BASE]: how full the last build is and how fast it runs -- the CLS
line from impl/pnr/BASE.rpt.txt and pclk's Fmax from BASE_tr_content.html.
BASE is coco3 (the standard edition) or coco3_6309."""
import html, os, re, sys
base = sys.argv[1] if len(sys.argv) > 1 else 'coco3'
pnr = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'impl', 'pnr')
rpt = os.path.join(pnr, base + '.rpt.txt')
if not os.path.exists(rpt):
    sys.exit('no %s: build first (make)' % rpt)
for line in open(rpt):
    if re.match(r'\s*(Logic|CLS|Register|BSRAM)\s+\|', line):
        print(' '.join(line.split()))
tr = os.path.join(pnr, base + '_tr_content.html')
t = re.sub(r'\s+', ' ', html.unescape(re.sub(r'<[^>]+>', ' ', open(tr).read())))
m = re.search(r'pclk ([\d.]+)\(MHz\) ([\d.]+)\(MHz\)', t)
if m:
    need, got = float(m[1]), float(m[2])
    print('pclk Fmax %.3f MHz (needs %.3f): %s' % (got, need, 'OK' if got >= need else 'TOO SLOW'))
print('built', os.path.getmtime(rpt) and __import__('time').ctime(os.path.getmtime(rpt)))
