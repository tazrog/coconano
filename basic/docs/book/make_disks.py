#!/usr/bin/env python3
"""make_disks.py -- every program in the book on disks for the CoCo2 Nano.

    python3 make_disks.py          ->  ../../build/BOOK1.DSK, BOOK2.DSK

84 programs do not fit one disk: an RS-DOS disk has 68 granules and 72
directory entries, and even a one-line program takes a granule.  So the
chapters are shared out over as many disks as it takes, never splitting a
chapter, and each disk starts with CONTENTS, a program that lists what is
on it: the chapter, the file name and the program's title in the book.

The programs go on as the book prints them and come off as NANO BASIC
saved them: each is written to the disk as an ASCII file, then NANO BASIC
and NANO DOS (on tools/cocomini) LOAD it -- through the same tokeniser as
typing -- and SAVE it back as an ordinary program.  Then each is LOADed
again and LISTed, and the listing must be the book's, line for line (less the
indenting after the line numbers, which BASIC never keeps).

The disks are not in the repository (no disks are); this makes them.
"""
import html, os, re, subprocess, sys
import build_book as b

OUT = os.path.join(b.BASIC, 'build')
TRACKS, SECS = 35, 18
MAX_GRAN, MAX_FILES = 68, 72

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

# --- the book's programs ----------------------------------------------------------------
NEEDX = set()       # the programs that LOADM the XGFX library (disk="xgfx")

def programs():
    """(chapter number, file name, title, lines) for every <listing>, in order."""
    out, ch = [], 0
    for item in b.load_chapters():
        if item[0] != 'chapter':
            continue
        ch += 1
        for m in re.finditer(r'<listing([^>]*)>(.*?)</listing>', item[2], re.S):
            a = dict(b.ATTR.findall(m[1]))
            lines = [l.rstrip() for l in html.unescape(m[2].strip('\n')).split('\n') if l.strip()]
            out.append((ch, a['name'].upper(), html.unescape(a.get('title', '')), lines))
            if a.get('disk') == 'xgfx':
                NEEDX.add(a['name'].upper())
    names = [p[1] for p in out]
    dup = {n for n in names if names.count(n) > 1}
    if dup or any(len(n) > 8 for n in names):
        sys.exit('file names must be unique and 8 letters at most: %s' % (dup or names))
    return out

def contents(disk, progs):
    """A program listing what is on this disk, a screenful at a time."""
    first, last = progs[0][0], progs[-1][0]
    l = ['10 CLS:PRINT "BOOK DISK %d - CHAPTERS %d TO %d"' % (disk, first, last),
         '20 PRINT "CH FILE     PROGRAM":L=2',
         '30 READ C$,F$,T$:IF F$="" THEN END',
         '40 PRINT C$;TAB(3);F$;TAB(12);LEFT$(T$,20)',
         '50 L=L+1:IF L<14 THEN 30',
         '60 PRINT "PRESS A KEY FOR MORE";',
         '70 IF INKEY$="" THEN 70',
         '80 CLS:L=0:GOTO 30']
    n = 100
    for c, f, t, _ in progs:
        l.append('%d DATA "%d","%s","%s"' % (n, c, f, t.upper().replace('"', "'")))
        n += 10
    l.append('%d DATA "","",""' % n)
    return l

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
    r = subprocess.run([b.COCO, '-X', '-t', str(secs), '-C', b.chrout_addr() + ':' + tr,
                        '-c', b.NANODOS, '-D', dsk, '-k', keys, b.ROM],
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

def main():
    progs = programs()
    # chapters to disks: whole chapters, as many as fit with CONTENTS first
    disks, cur = [], []
    def size(ps):
        gr = sum(max(1, -(-len(ascii_of(p[3])) // 2304)) for p in ps)
        gr += max(1, -(-len(ascii_of(contents(1, ps))) // 2304))
        return gr, len(ps) + 1
    by_ch = {}
    for p in progs:
        by_ch.setdefault(p[0], []).append(p)
    for c in sorted(by_ch):
        g, f = size(cur + by_ch[c])
        if cur and (g > MAX_GRAN - 2 or f > MAX_FILES - 2):     # a little room spare
            disks.append(cur)
            cur = []
        cur += by_ch[c]
    disks.append(cur)

    for i, ps in enumerate(disks, 1):
        path = os.path.join(OUT, 'BOOK%d.DSK' % i)
        d = blank()
        allp = [(0, 'CONTENTS', 'What is on this disk', contents(i, ps))] + ps
        for _, f, _, lines in allp:
            put_file(d, f, 'BAS', ascii_of(lines))
        if NEEDX & {p[1] for p in ps}:           # the library its programs load
            put_file(d, 'XGFX', 'BIN', open(b.XGFX, 'rb').read(), ftype=2, ascii_=False)
        open(path, 'wb').write(d)
        for _, f, t, lines in allp:
            got = through_basic(path, f, lines)
            # BASIC drops the spaces after a line number, typed or loaded, so
            # the book's indenting inside IF and loop blocks is not kept
            want = [re.sub(r'^(\d+) +', r'\1 ', x) for x in lines]
            if got != want:
                for k in range(max(len(got), len(want))):
                    a = want[k] if k < len(want) else '(none)'
                    g = got[k] if k < len(got) else '(none)'
                    if a != g:
                        sys.exit('%s line %d:\n  book: %s\n  disk: %s' % (f, k + 1, a, g))
            print('  %-8s %3d lines  %s' % (f, len(lines), t))
        print('%s: chapters %d-%d, %d programs and CONTENTS%s' % (path, ps[0][0], ps[-1][0], len(ps),
              ' and XGFX.BIN' if NEEDX & {p[1] for p in ps} else ''))

if __name__ == '__main__':
    main()
