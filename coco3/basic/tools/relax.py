#!/usr/bin/env python3
# Copyright (C) 2026 tazrog.  MIT licence (see ../../LICENSE).
"""relax.py SRC_DIR OUT_DIR TOP.asm OUT.rom -- assemble with every long
branch that can be short made short.  The sources keep long branches
everywhere (so editing never breaks a range); this copies them to OUT_DIR
and shortens, reassembling until nothing more fits.  Shortening only
brings code closer together, so a branch made short stays in range."""
import os, re, shutil, subprocess, sys

src, out, top, rom = sys.argv[1:5]
extra = sys.argv[5:]
out = os.path.abspath(out); rom = os.path.abspath(os.path.join(out, rom))
shutil.rmtree(out, ignore_errors=True)
shutil.copytree(src, out)
lst = os.path.join(out, 'relax.lst')
LONG = re.compile(r'^(\s*\S*\s+)(lb(ra|sr|eq|ne|cc|cs|hs|lo|hi|ls|ge|gt|le|lt|mi|pl|vc|vs))(\s)', re.I)
def target_of(addr, code):
    if code.startswith('16') or code.startswith('17'):
        d = int(code[2:6], 16); n = 3
    elif code.startswith('10') and len(code) == 8:
        d = int(code[4:8], 16); n = 4
    elif code.startswith('20') and len(code) == 4:
        d = int(code[2:4], 16); d = d - 256 if d >= 128 else d
        return addr + 2 + d
    elif code.startswith('7E') and len(code) == 6:
        return int(code[2:6], 16)
    else:
        return None
    if d >= 0x8000:
        d -= 0x10000
    return addr + n + d

ISTRAMP = re.compile(r'^\s*[QT][0-9A-F]{4}\s')
NTRAMP = 0
def chain(lst, out):
    rows = []
    for line in open(lst):
        m = re.match(r'^([0-9A-F]{4}) ([0-9A-F]+)\s+\(\s*(\S+?)\):(\d+)\s(.*)$', line)
        if m:
            rows.append((int(m[1], 16), m[2], m[3], int(m[4]), m[5]))
    tramp = {}
    for addr, code, f, ln, text in rows:
        if re.match(r'^\s*\S*\s+(lbra|bra|jmp)\s', text, re.I) and not text.lstrip().lower().startswith('jmp'.ljust(4) + '['):
            t = target_of(addr, code)
            if t is not None and (code[:2] in ('16', '20', '7E')):
                tramp.setdefault(t, []).append((addr, f, ln))
    edits = []
    labels = {}
    used = set()
    for addr, code, f, ln, text in rows:
        if not LONG.match(text) or code.startswith('17') or (f, ln) in used or ISTRAMP.match(text):
            continue
        t = target_of(addr, code)
        if t is None:
            continue
        best = None
        for b, bf, bln in tramp.get(t, []):
            if (bf, bln) in used:
                continue                       # (it is being moved itself)
            if b != addr and -128 <= b - (addr + 2) <= 127 and (best is None or abs(b - addr) < abs(best[0] - addr)):
                best = (b, bf, bln)
        if best is None:
            continue
        used.add((f, ln))
        used.add((best[1], best[2]))           # a jump used stays a jump
        labels[(best[1], best[2])] = 'Q%04X' % best[0]
        edits.append((f, ln, (best[1], best[2])))
    if not edits:
        return False
    files = {}
    def lines_of(fn):
        if fn not in files:
            files[fn] = open(os.path.join(out, fn)).read().split('\n')
        return files[fn]
    names = {}
    for (fn, ln), lab in labels.items():           # a label on each jump used
        L = lines_of(fn)
        if L[ln - 1][:1].strip():
            names[(fn, ln)] = L[ln - 1].split()[0]
        else:
            names[(fn, ln)] = lab
            L[ln - 1] = lab + L[ln - 1][len(lab):] if len(L[ln - 1]) > len(lab) and not L[ln - 1][:len(lab)].strip() else lab + ' ' + L[ln - 1]
    for fn, ln, key in edits:
        L = lines_of(fn)
        m = re.match(r'^(\s*\S*\s+)l(b\w\w)(\s+)(\S+)(.*)$', L[ln - 1])
        if not m:
            continue
        L[ln - 1] = m[1] + m[2] + m[3] + ' ' + names[key] + m[5]
    for fn, L in files.items():
        open(os.path.join(out, fn), 'w').write('\n'.join(L))
    return True

DATA = re.compile(r'^\s*(fcb|fdb|fcc|fcs|zmb|rmb|fill|equ|include|org|if|else|endc|error|pragma|setdp)\b', re.I)
def trampolines(lst, out, margin=124):
    """Put a jump where the code never falls through to (after an rts or a
    jump), near a crowd of long branches to one place, and send them to it
    with short ones: a 3-byte jump buys a byte for each call made short and
    two for each conditional branch."""
    rows = []
    for line in open(lst):
        m = re.match(r'^([0-9A-F]{4}) ([0-9A-F]+)\s+\(\s*(\S+?)\):(\d+)\s(.*)$', line)
        if m:
            rows.append((int(m[1], 16), m[2], m[3], int(m[4]), m[5]))
    files = {}
    def lines_of(fn):
        if fn not in files:
            files[fn] = open(os.path.join(out, fn)).read().split('\n')
        return files[fn]
    # where a jump can go: after an unconditional transfer, before a label or
    # an instruction (never inside a table)
    spots = []
    for i, (addr, code, f, ln, text) in enumerate(rows):
        t = text.split(';')[0]
        if not re.match(r'^\s*\S*\s+(rts|rti|lbra|bra|jmp|puls\s+\S*pc)\b', t, re.I) or f == 'nanobasic.asm':
            continue
        L = lines_of(f)
        if ln >= len(L):
            continue
        nxt = L[ln]
        # only before a label: a line after a jump with no label is either
        # dead or part of an image copied as data (the RAM vectors' JMPs)
        if not nxt[:1].strip() or nxt.startswith(';'):
            continue
        if DATA.match(' ' + ' '.join(nxt.split()[1:2])):
            continue
        spots.append((addr + len(code) // 2, f, ln))
    rts_at = set(a for a, c, f, ln, text in rows if re.match(r'^\s*\S*\s+rts\b', text.split(';')[0], re.I))
    sites = {}
    for addr, code, f, ln, text in rows:
        if not LONG.match(text) or ISTRAMP.match(text):
            continue
        t = target_of(addr, code)
        if t is None:
            continue
        gain = 1 if code[:2] in ('16', '17') else 2
        name = text.split(';')[0].split()[-1]
        sites.setdefault((t, name), []).append((addr, f, ln, gain))
    plan = []
    taken = set()
    for (t, name), ss in sites.items():
        if name.startswith('[') or ',' in name:
            continue
        for sp, sf, sln in spots:
            near = [s for s in ss if abs(sp - (s[0] + 2)) <= margin and (s[1], s[2]) not in taken]
            g = sum(s[3] for s in near) - 3
            if g > 0:
                plan.append((g, t, name, sp, sf, sln, near))
    plan.sort(key=lambda p: -p[0])
    done = 0; usedspot = set()
    for g, t, name, sp, sf, sln, near in plan:
        near = [s for s in near if (s[1], s[2]) not in taken]
        if sum(s[3] for s in near) - 3 <= 0 or (sf, sln) in usedspot:
            continue
        global NTRAMP
        NTRAMP += 1
        lab = 'T%04d' % NTRAMP
        usedspot.add((sf, sln))
        L = lines_of(sf)
        # a jump to an RTS might as well be the RTS: 1 byte, not 3
        ins = 'rts' if t in rts_at else 'lbra    %s' % name
        L.insert(sln, '%-8s%s' % (lab, ins))           # after the transfer
        # (line numbers below it in that file move by one: fix the sites)
        for s in near:
            taken.add((s[1], s[2]))
            LL = lines_of(s[1])
            k = s[2] - 1 + (1 if s[1] == sf and s[2] > sln else 0)
            m = re.match(r'^(\s*\S*\s+)l(b\w\w)(\s+)(\S+)(.*)$', LL[k])
            if m:
                LL[k] = m[1] + m[2] + m[3] + ' ' + lab + m[5]
        done += 1
        break                                  # one at a time: lines move
    for fn, L in files.items():
        open(os.path.join(out, fn), 'w').write('\n'.join(L))
    return done > 0

for rnd in range(400):
    # the halves apart while relaxing (NOCHK), so that a half that only fits
    # once its branches are short does not stop it
    r = subprocess.run(['lwasm', '--format=raw', '-o', rom, '--list=' + lst,
                        '--symbols', '-DNOCHK'] + [top], cwd=out, capture_output=True, text=True)
    if r.returncode:
        sys.exit(r.stdout + r.stderr)
    edits = {}
    for line in open(lst):
        m = re.match(r'^([0-9A-F]{4}) ([0-9A-F]+)\s+\(\s*(\S+?)\):(\d+)\s(.*)$', line)
        if not m:
            continue
        addr, code, fname, ln, text = int(m[1], 16), m[2], m[3], int(m[4]), m[5]
        if not LONG.match(text):
            continue
        if code.startswith('16') or code.startswith('17'):     # lbra / lbsr
            disp = int(code[2:6], 16)
        elif code.startswith('10'):
            disp = int(code[4:8], 16)
        else:
            continue
        if disp >= 0x8000:
            disp -= 0x10000
        target = addr + len(code) // 2 + disp
        short = target - (addr + 2)
        if -128 <= short <= 127:
            edits.setdefault(fname, set()).add(ln)
    if not edits:
        # nothing more to shorten: point a long branch at a nearby jump to
        # the same place instead (most go to the error routines) -- a short
        # branch there is 2 bytes, not 4 (or 3)
        if not chain(lst, out) and not trampolines(lst, out):
            break
        continue
    for fname, lines in edits.items():
        p = os.path.join(out, fname)
        L = open(p).read().split('\n')
        for ln in lines:
            L[ln - 1] = LONG.sub(lambda m: m[1] + m[2][1:] + ' ' + m[4], L[ln - 1], count=1)
        open(p, 'w').write('\n'.join(L))

# --- pins: the code that must be at one address (pins.asm) --------------------
# Once the ROM is laid out, each block in pins.asm goes in at its address:
# before the last routine that starts at or below it (a labelled line after
# an RTS or a jump, so nothing falls into the gap), with the gap filled.
# Everything after it moves up, so a short branch across it may no longer
# reach: those are made long again.  A pin the code before it has run past
# (a branch made long) is put in again further back.
ROWRE = re.compile(r'^([0-9A-F]{4}) ([0-9A-F]+)\s+\(\s*(\S+?)\):(\d+)\s(.*)$')
PINRE = re.compile(r'^;@PIN \$([0-9A-F]{4})\s*$', re.I)
def read_pins():
    p = os.path.join(out, 'pins.asm')
    if not os.path.exists(p):
        return []
    pins, cur = [], None
    for line in open(p).read().split('\n'):
        m = PINRE.match(line)
        if m:
            cur = [int(m[1], 16), []]
            pins.append(cur)
        elif cur is not None and line.strip() and not line.lstrip().startswith(';'):
            cur[1].append(line)
    return sorted(pins)

TRANSFER = re.compile(r'^\s*\S*\s+(rts|rti|lbra|bra|jmp|puls\s+\S*pc)\b', re.I)
def pin_spots(rows):
    """(address, file, line): where a block may go in, before line `line`"""
    spots = []
    files = {}
    def lines_of(fn):
        if fn not in files:
            files[fn] = open(os.path.join(out, fn)).read().split('\n')
        return files[fn]
    code = [r for r in rows if not re.match(r'^\s*\S*\s+(zmb|rmb|fill)\b', r[4].split(';')[0], re.I)]
    for i in range(1, len(code)):
        pa, pc_, pf, pln, pt = code[i - 1]
        a, c, f, ln, text = code[i]
        if a != pa + len(pc_) // 2:            # (a gap: org, padding)
            continue
        if not TRANSFER.match(pt.split(';')[0]) or f == 'boot3.asm':
            continue
        L = lines_of(f)
        line = L[ln - 1]
        if not line[:1].strip() or line.startswith(';') or line.startswith('*'):
            continue
        if DATA.match(' ' + ' '.join(line.split()[1:2])):
            continue
        spots.append((a, f, ln))
    return spots

def assemble_final():
    return subprocess.run(['lwasm', '--format=raw', '-o', rom, '--list=' + lst,
                           '--symbols', top], cwd=out, capture_output=True, text=True)

def read_rows():
    rows = []
    for line in open(lst):
        m = ROWRE.match(line)
        if m:
            rows.append((int(m[1], 16), m[2], m[3], int(m[4]), m[5]))
    return rows

PINTAG = '; @PINNED $%04X'
def insert_pin(addr, body, spots):
    best = None
    for a, f, ln in spots:
        if a <= addr and (best is None or a > best[0]):
            best = (a, f, ln)
    if best is None or addr - best[0] > 0x2000:
        sys.exit('pin $%04X: no place for it' % addr)
    a, f, ln = best
    p = os.path.join(out, f)
    L = open(p).read().split('\n')
    block = [PINTAG % addr,
             '        ifgt    *-$%04X' % addr,
             '        error   "pin $%04X: the code before it has run past it"' % addr,
             '        endc',
             '        zmb     $%04X-*' % addr] + body + [PINTAG % addr + ' end']
    L[ln - 1:ln - 1] = block
    open(p, 'w').write('\n'.join(L))

def remove_pin(addr):
    for fn in os.listdir(out):
        if not fn.endswith('.asm'):
            continue
        p = os.path.join(out, fn)
        L = open(p).read().split('\n')
        if PINTAG % addr not in L:
            continue
        i = L.index(PINTAG % addr)
        j = L.index(PINTAG % addr + ' end')
        del L[i:j + 1]
        open(p, 'w').write('\n'.join(L))

OVF = re.compile(r'^(\S+?)\((\d+)\) : ERROR : Byte overflow', re.M)
PASS = re.compile(r'pin \$([0-9A-F]{4}): the code before it has run past it')
def fix_errors(text):
    """make long the short branches that no longer reach; take out the pins
    that were run past.  False if there was nothing to be done."""
    did = False
    for fn, ln in set(OVF.findall(text)):
        p = os.path.join(out, fn)
        L = open(p).read().split('\n')
        m = re.match(r'^(\s*\S*\s+)(b(ra|sr|eq|ne|cc|cs|hs|lo|hi|ls|ge|gt|le|lt|mi|pl|vc|vs))(\s.*)$', L[int(ln) - 1], re.I)
        if m:
            L[int(ln) - 1] = m[1] + 'l' + m[2] + m[4]
            open(p, 'w').write('\n'.join(L))
            did = True
    for a in set(PASS.findall(text)):
        remove_pin(int(a, 16))
        did = True
    return did

if not extra:                          # the real thing, halves in place
    pins = read_pins()
    for rnd in range(2000):
        r = assemble_final()
        if r.returncode:
            if not fix_errors(r.stdout + r.stderr):
                sys.exit(r.stdout + r.stderr)
            continue
        placed = set()
        for fn in os.listdir(out):
            if fn.endswith('.asm'):
                for m in re.finditer(r'^; @PINNED \$([0-9A-F]{4})$', open(os.path.join(out, fn)).read(), re.M):
                    placed.add(int(m[1], 16))
        todo = [p for p in pins if p[0] not in placed]
        if not todo:
            break
        insert_pin(todo[0][0], todo[0][1], pin_spots(read_rows()))
    else:
        sys.exit('pins: no layout found')
shutil.copy(lst, os.path.splitext(rom)[0] + '.lst')
