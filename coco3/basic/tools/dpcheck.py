#!/usr/bin/env python3
# Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
"""dpcheck.py [LISTING] -- fail if an instruction reaches the direct page ($00xx) with
extended addressing.  That happens when the variable is defined in a file
assembled later (a forward reference), costs a byte and a cycle each time,
and is invisible in the source: write the operand as <NAME.  An operand
written >NAME is deliberate (the CHRGET image's) and is left alone."""
import re, sys, os
lst = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'build', 'scnbasic.lst')
bad = []
for l in open(lst):
    m = re.match(r'^([0-9A-F]{4}) ([0-9A-F]+)\s+\(\s*(\S+)\):(\d+) {9}\S*\s+(\w+)\s+(\S+)', l)
    if not m:
        continue
    hx, op, arg = m[2], m[5], m[6]
    if op.lower() in ('fcb', 'fcc', 'fdb', 'fcs', 'zmb', 'rmb', 'fill', 'equ'):
        continue                        # data, not an instruction
    if arg.startswith(('#', '[', '<', '>')) or ',' in arg or op in ('jsr', 'jmp') or op.startswith('lb'):
        continue
    if len(hx) in (6, 8) and hx[-4:-2] == '00':
        bad.append('%s:%s  %s %s  -- write <%s' % (m[3], m[4], op, arg, arg))
if bad:
    sys.exit('direct-page variables reached with extended addressing:\n  ' + '\n  '.join(bad))
