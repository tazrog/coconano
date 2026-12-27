#!/usr/bin/env python3
"""make_disk.py -- build/XGFX.DSK: the XGFX library and its two demos.

    make build/xgfx.bin && python3 xgfx/make_disk.py

XGFX.BIN goes on as LOADM reads it; CITY.BAS and XBENCH.BAS, beside this
script, are written as ASCII and then LOADed and SAVEd by NANO BASIC itself,
so they are stored as if typed in.  Disks are
never in the repository; this makes the disk.
"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import rsdisk as m

BUILD = os.path.join(HERE, '..', 'build')
out = os.path.join(BUILD, 'XGFX.DSK')
d = m.blank()
m.put_file(d, 'XGFX', 'BIN', open(os.path.join(BUILD, 'xgfx.bin'), 'rb').read(), ftype=2, ascii_=False)
progs = ['CITY', 'XBENCH']
lines = {}
for name in progs:
    lines[name] = open(os.path.join(HERE, name + '.BAS')).read().splitlines()
    m.put_file(d, name, 'BAS', m.ascii_of(lines[name]))
open(out, 'wb').write(d)
for name in progs:
    got = m.through_basic(out, name, lines[name])
    want = [m.re.sub(r'^(\d+) +', r'\1 ', x) for x in lines[name]]
    if got != want:
        sys.exit('%s did not list back as written' % name)
    print('  %-8s %d lines' % (name, len(lines[name])))
print(out)
