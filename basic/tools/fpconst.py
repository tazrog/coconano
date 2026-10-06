#!/usr/bin/env python3
"""fpconst.py VALUE... -- the CoCo 5-byte packed form of each value, as an
fcb line: exponent (excess 128), then the 32-bit mantissa with its top bit
replaced by the sign.  Rounded to nearest."""
import sys
from fractions import Fraction
from math import frexp

def pack(v):
    v = Fraction(v)
    if v == 0:
        return [0, 0, 0, 0, 0]
    sign = v < 0
    v = abs(v)
    e = 0
    while v >= 1: v /= 2; e += 1
    while v < Fraction(1, 2): v *= 2; e -= 1
    m = round(v * 2**32)
    if m == 2**32: m //= 2; e += 1
    return [e + 128, ((m >> 24) & 0x7f) | (0x80 if sign else 0), (m >> 16) & 255, (m >> 8) & 255, m & 255]

if __name__ == '__main__':
    for a in sys.argv[1:]:
        print('        fcb     ' + ','.join('$%02X' % b for b in pack(Fraction(a))) + '     ; ' + a)
