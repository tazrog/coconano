"""rsdisk.py -- an RS-DOS disk image written directly, and programs passed
through NANO BASIC and NANO DOS on tools/cocomini.  For make_disk.py and
test_xgfx.py."""
import os, re, subprocess, sys

BASIC = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
COCO = os.path.join(BASIC, 'tools', 'cocomini')
ROM = os.path.join(BASIC, 'build', 'nanobasic.rom')
NANODOS = os.path.join(BASIC, 'build', 'disknano.rom')
LST = os.path.join(BASIC, 'build', 'nanobasic.lst')
TRACKS, SECS = 35, 18
MAX_GRAN = 68

# --- an RS-DOS disk, written directly --------------------------------------------------
def blank():
    return bytearray(b'\xff' * (TRACKS * SECS * 256))

def sec_off(t, s):
    return (t * SECS + s - 1) * 256

def gran_ts(g):
    t = g // 2
    return t + (t >= 17), 1 + 9 * (g & 1)

def put_file(d, name, ext, data, ftype=0, ascii_=True):
    """name.ext with data, in the first free entry and granules."""
    fat = d[sec_off(17, 2):sec_off(17, 2) + MAX_GRAN]
    free = [g for g in range(MAX_GRAN) if fat[g] == 0xFF]
    n = max(1, -(-len(data) // 256))                    # sectors
    grans = -(-n // 9)
    if grans > len(free):
        sys.exit('%s: the disk is full' % name)
    chain = free[:grans]
    for i, g in enumerate(chain):
        t, s0 = gran_ts(g)
        part = data[i * 2304:(i + 1) * 2304]
        for k in range(0, len(part), 256):
            o = sec_off(t, s0 + k // 256)
            d[o:o + 256] = part[k:k + 256].ljust(256, b'\0')
        last = n - 9 * (grans - 1)
        d[sec_off(17, 2) + g] = chain[i + 1] if i + 1 < grans else 0xC0 + last
    lastbytes = len(data) - 256 * (n - 1) if data else 0
    for s in range(3, 12):
        for o in range(sec_off(17, s), sec_off(17, s) + 256, 32):
            if d[o] in (0, 0xFF):
                d[o:o + 32] = (name.ljust(8).encode() + ext.ljust(3).encode() +
                               bytes([ftype, 0xFF if ascii_ else 0, chain[0]]) +
                               lastbytes.to_bytes(2, 'big') + bytes(16))
                return
    sys.exit('%s: the directory is full' % name)

def chrout_addr():
    for l in open(LST):
        m = re.match(r'^\[ G\] CHROUT\s+([0-9A-F]{4})', l)
        if m:
            return m[1]
    sys.exit('CHROUT not in ' + LST)

def ascii_of(lines):
    return ''.join(x + '\r' for x in lines).encode('latin-1')

# --- through NANO BASIC -----------------------------------------------------------------
def through_basic(dsk, name, lines):
    """LOAD the ASCII file, SAVE it as a program, LOAD that and LIST it.
    Returns the listing as BASIC printed it."""
    wait = '\\w' * (3 + len(lines) // 8)
    keys = ('LOAD "%s"\\r%sSAVE "%s"\\r%sNEW\\rLOAD "%s"\\r%sCLS:PRINT "@@@"\\rLIST\\r'
            % (name, wait, name, wait, name, wait))
    tr = dsk + '.tr'
    secs = 5 + 3 * keys.count('\\w') // 2 + len(lines)
    r = subprocess.run([COCO, '-X', '-t', str(secs), '-C', chrout_addr() + ':' + tr,
                        '-c', NANODOS, '-D', dsk, '-k', keys, ROM],
                       capture_output=True, text=True, timeout=600)
    t = open(tr, 'rb').read().decode('latin-1')
    os.remove(tr)
    errs = re.findall(r'\?[A-Z/][A-Z0-9] ERROR', t)
    if errs:
        sys.exit('%s: %s\n%s' % (name, errs[0], t))
    got = t[t.rfind('@@@\r') + 4:].split('\r')
    while got and got[0] in ('', 'OK'):                 # the prompt before LIST
        got.pop(0)
    while got and got[-1] in ('', 'OK'):
        got.pop()
    return got
