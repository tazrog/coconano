"""build2.py -- TOWER SPY's CoCo 2 edition, built (build.py calls it): its
pictures (art2.py) as data, its tunes and effects for its own sound loops,
the title, the game assembled, and the files for the disk.

    TSPY2L.BIN   boot2.asm at $2E00: the 64K check, the copying, the start
    TSPY2A.BIN   the game in parts of up to 20K, each LOADMed at $3000 and
    TSPY2B.BIN   copied up from there into the RAM under the ROMs ($8400 on)
"""
import os
import subprocess
import sys

import art2
import music

HERE = os.path.dirname(os.path.abspath(__file__))
BUILD = os.path.join(HERE, 'build')

CPU = 894886.0                  # a CoCo 2's 6809, cycles a second
SR_FX = CPU / 72                # snd2.asm idle: a sample each 72 cycles (as measured)
SR_MUS = 60 * (CPU / 60 - 250) / 84    # snd2.asm playmus: 84 cycles a sample (as measured),
                                       # less what each field's own work takes (~250)
FX_SCALE = 40.0 / 84            # music.py's volumes (0-84) to the DAC's (0-63)
LOADAT = 0x3000                 # where the loader LOADMs each part (above BASIC's
PART = 0x5000 - 4               # program and its four graphics pages); bytes a part


# ---------------------------------------------------------------------------
# the pictures

def hexb(bs):
    return ','.join('$%02X' % b for b in bs)


def emit_bytes(out, label, blob, per=16):
    if label:
        out.append(label)
    for i in range(0, len(blob), per):
        out.append('        fcb     ' + hexb(blob[i:i + per]))


def gen2(font):
    """gen2.asm: the sprites, the pieces, the storeys, the title"""
    head = ['; gen2.asm -- made by build2.py from art2.py', '']
    pix = []                    # the pictures' bytes: gfxbeg-gfxend (swapped for the phase)
    parts = dict(art2.PARTS)
    # the parts: rows, then 8 variants (facing * 4 + shift), 6 bytes a line
    for name, rows in art2.PARTS:
        w = max(len(r) for r in rows)
        rows = [r.ljust(w, '.') for r in rows]
        labels = []
        for d in (0, 1):
            src = rows if d == 0 else art2.flip(rows)
            for s in range(4):
                lab = 'p_%s_%d%d' % (name, d, s)
                labels.append(lab)
                blob = b''
                for m, dd in art2.masked(src, s, 3):
                    blob += m + dd
                emit_bytes(pix, lab, blob, 18)
        head.append('pt_%-12s fcb     %d' % (name, len(rows)))
        head.append('        fdb     ' + ','.join(labels))
    # the frames: first line used, lines, parts, then (line, part) each
    names = []
    for name, f in art2.sprites():
        names.append(name)
        top = min(y for p, y in f)
        bot = max(y + len(parts[p]) for p, y in f)
        head.append('fr_%-12s fcb     %d,%d,%d' % (name, top, bot - top, len(f)))
        for p, y in f:
            head.append('        fcb     %d' % y)
            head.append('        fdb     pt_%s' % p)
    head.append('sprtab  fdb     ' + ','.join('fr_' + n for n in names))
    for i, n in enumerate(names):
        head.append('S_%-10s equ     %d' % (n.upper(), i))

    # the building's pieces: W, H, their lines (W masks, W dots each)
    def piece(label, rows):
        w = (max(len(r) for r in rows) + 3) // 4
        rows = [r.ljust(w * 4, '.') for r in rows]
        blob = b''
        for m, d in art2.masked(rows, 0, w):
            blob += m + d
        head.append('%-12s fcb     %d,%d' % (label, w, len(rows)))
        head.append('        fdb     %s_px' % label)
        emit_bytes(pix, label + '_px', blob)
    piece('i_door_b', art2.door('B'))
    piece('i_door_r', art2.door('O'))
    piece('i_door_o', art2.DOOR_OPEN)
    piece('i_lamp', art2.LAMP)
    piece('i_getaway', art2.GETAWAY)

    # a lift's lines, for each shift: what is not the shaft, then the car's
    # 32 lines and the empty shaft's, 4 bytes each, 0 outside the shaft
    labs = []
    for s in range(4):
        lab = 'lift%d' % s
        labs.append(lab)
        keep = art2.masked(['W' * art2.LIFT_W], s, 4)[0][0]
        blob = keep
        for r in art2.LIFT_CAR + [art2.SHAFT]:
            blob += art2.masked([r], s, 4)[0][1]
        emit_bytes(pix, lab, blob)
    head.append('liftp   fdb     ' + ','.join(labs))

    # the storeys: a pool of lines, each kind 32 of them
    pool, index = [], {}
    kindlns = []
    for name, fn in art2.KINDS:
        lines = fn()
        assert len(lines) == 32 and all(len(r) == 128 for r in lines), name
        for r in lines:
            b = art2.pack([r])[0]
            if b not in index:
                index[b] = len(pool)
                pool.append(b)
            kindlns.append(index[b])
    assert len(pool) < 256
    emit_bytes(pix, 'pool', b''.join(pool))
    head.append('; the kinds of storey: sky, roof, offices, garage, ground')
    head.append('kindtab fcb     ' + ','.join(str(k) for k in [0, 1] + [2] * 28 + [3, 4]))
    emit_bytes(head, 'kindlns', bytes(kindlns), 32)

    # the floor numbers: 2 bytes x 7 for each storey
    plates = b''
    for s in range(32):
        t = 'R' if s == 1 else str(30 - s) if 2 <= s <= 29 else 'B' if s == 30 else None
        rows = art2.plate(t) if t else ['K' * 8] * 7
        plates += b''.join(art2.pack(rows))
    emit_bytes(pix, 'plates', plates, 14)

    # the stars and the moon: colour dot, line
    st = []
    for x, y in art2.SKY_STARS:
        st += [x, y]
    for x, y in art2.ROOF_STARS:
        st += [x, 32 + y]
    for x, y in art2.MOON:
        st += [x, y]
    emit_bytes(head, 'stars', bytes(st + [0xFF]))

    # the title
    scr, hsx, hsy = title(font)
    rle = rle_pack(scr)
    assert rle_unpack(rle) == scr
    head.append('TT_HSX  equ     %d' % hsx)
    head.append('TT_HSY  equ     %d' % hsy)
    emit_bytes(head, 'ttitle', rle)

    out = head + ['', '; the pictures (blue and orange swapped together: swapgfx)', 'gfxbeg'] + pix + ['gfxend']
    return '\n'.join(out) + '\n', len(pool), len(rle)


def rle_pack(b):
    """runs: n (1-127) then a byte to repeat n times; 128 + n then n bytes as
    they are; 0 at the end"""
    out = bytearray()
    lit = bytearray()

    def flush():
        while lit:
            k = lit[:127]
            out.extend(bytes([128 + len(k)]) + k)
            del lit[:127]
    i = 0
    while i < len(b):
        j = i
        while j < len(b) and b[j] == b[i] and j - i < 127:
            j += 1
        if j - i >= 3:
            flush()
            out.extend(bytes([j - i, b[i]]))
        else:
            lit.extend(b[i:j])
        i = j
    flush()
    return bytes(out + b'\0')


def rle_unpack(r):
    out = bytearray()
    i = 0
    while r[i]:
        c = r[i]
        if c < 128:
            out += bytes([r[i + 1]]) * c
            i += 2
        else:
            out += r[i + 1:i + 1 + c - 128]
            i += 1 + c - 128
    return bytes(out)


def title(font):
    """the title screen, 128 x 192 colour dots -> 6144 bytes; and where the
    high score's figures go (colour dot, line)"""
    W, H = 128, 192
    scr = [['K'] * W for _ in range(H)]

    def put(x, y, c):
        if 0 <= x < W and 0 <= y < H:
            scr[y][x] = c

    def text(s, x, y, c, sx=1, sy=1):
        for ch in s:
            g = font.get(ch, font['?'] if ch != ' ' else [])
            for r, row in enumerate(g):
                for k, b in enumerate(row):
                    if b == '1':
                        for a in range(sx):
                            for e in range(sy):
                                put(x + k * sx + a, y + r * sy + e, c)
            x += 6 * sx
        return x

    def centre(s, y, c, sx=1, sy=1):
        x = (W - 6 * sx * len(s) + sx) // 2
        text(s, x, y, c, sx, sy)
        return x

    # the night sky
    for k in range(40):
        put((k * 37 + 11) % 126 + 1, (k * 53 + 7) % 186, 'W')
    # TOWER SPY, big, in orange with a blue shadow
    x0 = centre('TOWER SPY', 8, 'B', 2, 3)
    text('TOWER SPY', x0 - 1, 7, 'O', 2, 3)
    for y in range(32, 192):
        for x in range(W):
            if scr[y][x] == 'W' and y > 30:
                scr[y][x] = 'K' if (x + y) % 3 else 'W'
    lines = [
        ('TAKE THE SECRET FILES', 'W'), ('FROM THE RED DOORS,', 'W'),
        ('THEN AWAY IN THE CAR', 'W'), None,
        ('LEFT/RIGHT: WALK', 'B'), ('UP: JUMP  DOWN: DUCK', 'B'),
        ('SPACE OR X: FIRE', 'B'), ('UP AT A RED DOOR: IN', 'B'),
        ('IN A LIFT: UP/DOWN', 'B'), ('Z: JUMP   P: PAUSE', 'B'),
    ]
    y = 38
    for ln in lines:
        if ln:
            centre(ln[0], y, ln[1])
        y += 10 if ln else 6
    hs = 'HIGH SCORE 000000'
    hx = centre('HIGH SCORE', 144, 'W') if False else (W - 6 * len(hs) + 1) // 2
    text('HIGH SCORE', hx, 144, 'W')
    hsx = hx + 6 * len('HIGH SCORE ')
    centre('PRESS SPACE OR FIRE', 158, 'O')
    # a red door, and what to do if it is not red
    door = art2.door('O')
    for r, row in enumerate(door):
        for k, c in enumerate(row):
            put(6 + k, 168 + r, c)
    text('NOT RED? PRESS C', 20, 176, 'W')
    rows = [''.join(r) for r in scr]
    return b''.join(art2.pack(rows)), hsx, 144


# ---------------------------------------------------------------------------
# the tunes and the effects, for snd2's loops

def music2():
    music.check_lengths()
    # the notes the tunes use, NOTE0 up (a rest, 0, is the player's own)
    NOTE0, NNOTES = 36, 60
    used = set()
    for name, mel, bass, unit, loop in music.TUNES:
        for txt in (mel, bass):
            used |= set(music.track(txt, unit)[0::2])
    used.discard(0)
    assert min(used) >= NOTE0 and max(used) < NOTE0 + NNOTES, (min(used), max(used))
    out = ['; music2.asm -- made by build2.py from music.py, for snd2.asm', '',
           'NOTE0   equ     %d' % NOTE0, 'notetab']
    t = [min(65535, int(round(440.0 * 2 ** ((m - 69) / 12.0) * 65536 / SR_MUS)))
         for m in range(NOTE0, NOTE0 + NNOTES)]
    for i in range(0, NNOTES, 8):
        out.append('        fdb     ' + ','.join('$%04X' % v for v in t[i:i + 8]))
    for name, mel, bass, unit, loop in music.TUNES:
        out.append('%s       fdb     %s_m,%s_b' % (name, name, name))
        for suf, txt in (('_m', mel), ('_b', bass)):
            b = music.track(txt, unit) + [0xFF if loop else 0xFE]
            out.append(name + suf)
            for i in range(0, len(b), 16):
                out.append('        fcb     ' + ','.join(str(v) for v in b[i:i + 16]))

    def st(hz):
        return max(1, min(65535, int(round(hz * 65536 / SR_FX))))

    out.append('; tones: step, its change a field, volume, volume off, fields, next')
    for name, (hz, dhz, vol, dv, n, nxt) in music.TONES.items():
        out.append('%-9s fdb     %d,%d' % (name, st(hz), int(round(dhz * 65536 / SR_FX))))
        out.append('          fcb     %d,%d,%d' % (round(vol * FX_SCALE), max(0, round(dv * FX_SCALE)) if dv else 0, n))
        out.append('          fdb     %s' % (nxt or 0))
    out.append('; noises: step, its change a field, volume, volume off, fields')
    for name, (hz, dhz, vol, dv, n) in music.NOISES.items():
        out.append('%-9s fdb     %d,%d' % (name, st(hz), int(round(dhz * 65536 / SR_FX))))
        out.append('          fcb     %d,%d,%d' % (round(vol * FX_SCALE), max(0, round(dv * FX_SCALE)) if dv else 0, n))
    return '\n'.join(out) + '\n'


# ---------------------------------------------------------------------------

def assemble(lwasm, src, name):
    r = subprocess.run([lwasm, '--format=decb', '-o', os.path.join(BUILD, name + '.bin'),
                        '--list=' + os.path.join(BUILD, name + '.lst'),
                        '--symbol-dump=' + os.path.join(BUILD, name + '.sym'), src],
                       cwd=HERE, capture_output=True, text=True)
    if r.returncode:
        print(r.stdout[-8000:], r.stderr[-8000:])
        sys.exit(1)
    return open(os.path.join(BUILD, name + '.bin'), 'rb').read()


def build(lwasm, font, decb_segments, decb_file, syms):
    """-> [(name, file bytes)] for the disk, and the loader's lines from 200"""
    g, npool, nrle = gen2(font)
    open(os.path.join(HERE, 'gen2.asm'), 'w').write(g)
    open(os.path.join(HERE, 'music2.asm'), 'w').write(music2())
    binf = assemble(lwasm, 'tspy2.asm', 'tspy2')
    sym = syms(os.path.join(BUILD, 'tspy2.sym'))
    segs, start = decb_segments(binf)
    assert start == 0x8400
    mem = {}
    for a, data in segs:
        for k, v in enumerate(data):
            mem[a + k] = v
    lo, hi = min(mem), max(mem) + 1
    assert lo == 0x8400 and hi <= 0xF000, 'the CoCo 2 code and data: $%04X-$%04X (to $EFFF)' % (lo, hi)
    image = bytes(mem.get(a, 0) for a in range(lo, hi))
    files = []
    for k in range(0, len(image), PART):
        chunk = image[k:k + PART]
        body = (lo + k).to_bytes(2, 'big') + len(chunk).to_bytes(2, 'big') + chunk
        files.append(('TSPY2' + 'ABCDEFG'[k // PART], decb_file([(LOADAT, body)], LOADAT)))
    boot = assemble(lwasm, 'boot2.asm', 'boot2')
    bsegs, bstart = decb_segments(boot)
    files.insert(0, ('TSPY2L', decb_file(bsegs, 0x2E00)))
    lines = ['200 LOADM"TSPY2L":EXEC&H2E00',
             '210 IF PEEK(&H2E10)<>1 THEN PRINT"TOWER SPY NEEDS 64K":END']
    n = 220
    for name, f in files[1:]:
        lines.append('%d LOADM"%s":EXEC&H2E03' % (n, name))
        n += 10
    lines.append('%d EXEC&H2E06' % n)
    print('CoCo 2: code and data $8400-$%04X (to $EFFF), %d storey lines, title %d bytes, %d parts' % (
        hi - 1, npool, nrle, len(files) - 1))
    print('CoCo 2 variables end $%04X' % sym.get('VAREND', 0))
    return files, lines
