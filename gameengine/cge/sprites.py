"""sprites.py -- sprites and pictures: the file the editor writes, and the
bytes the runtime's rt_sprite draws.

A sprite file (JSON):

  {"sprites": [{"name": "SHIP", "mode": "CG6", "w": 8, "h": 6,
                "align": "pixel",          # or "byte": whole bytes only, less memory
                "frames": [[[-1,1,1,...], ...], ...]}]}   # frames of rows of colours

Colours are the mode's colour numbers (modes.py), and -1 is see-through: the
screen shows there.  See-through is not one of the colours -- a sprite has a
mask of its own -- so every colour of the mode can be used as well.  (Older
files named a colour as "transparent" instead; migrate() turns those pixels
into -1.)  In the semigraphics modes
w and h are in blocks and must be whole character cells (2 x 2 for SG4, 2 x 3
SG6, 2 x 4 SG8, 2 x 6 SG12, 2 x 12 SG24), because a byte's blocks share one
colour and its pair of bits depends on where in its cell it falls; such a
sprite is placed in cells.  A bitmap sprite is placed in pixels: it is stored
once for each pixel offset within a byte ("pixel"), or once ("byte"), when it
snaps to whole bytes."""
import json
from . import modes

CELL = {'SG4': (2, 2), 'SG6': (2, 3), 'SG8': (2, 4), 'SG12': (2, 6), 'SG24': (2, 12), 'TEXT': (2, 2)}


class SpriteError(Exception):
    pass


SEE = -1


def migrate(sp):
    """An older sprite, whose "transparent" was one of the colours: those
    pixels become see-through, and the colour is free again."""
    t = sp.get('transparent')
    if t is not None:
        for f in sp['frames']:
            for row in f:
                for x, c in enumerate(row):
                    if c == t:
                        row[x] = SEE
    sp['transparent'] = None
    return sp


def load(path):
    with open(path) as f:
        return [migrate(s) for s in json.load(f).get('sprites', [])]


def save(path, sprites):
    with open(path, 'w') as f:
        json.dump({'sprites': sprites}, f, indent=1)


def blank(name, mode, w, h, frames=1):
    return {'name': name, 'mode': mode, 'w': w, 'h': h, 'transparent': None, 'align': 'pixel',
            'frames': [[[SEE] * w for _ in range(h)] for _ in range(frames)]}


def family(mode):
    """What a sprite needs of the screen: bitmap sprites the same bits a
    pixel and bytes a row, semigraphics the same mode."""
    m = modes.get(mode)
    if m.kind == 'bitmap':
        return ('bitmap', m.bpp, m.bpr)
    return ('sg', 'SG4' if m.name == 'TEXT' else m.name)


def check(sp):
    m = modes.get(sp['mode'])
    w, h = sp['w'], sp['h']
    if w < 1 or h < 1:
        raise SpriteError('%s: no size' % sp['name'])
    if m.kind != 'bitmap':
        cw, ch = CELL[m.name]
        if w % cw or h % ch:
            raise SpriteError('%s: in %s a sprite is whole cells of %d x %d blocks' % (sp['name'], m.name, cw, ch))
    for f in sp['frames']:
        if len(f) != h or any(len(r) != w for r in f):
            raise SpriteError('%s: a frame is not %d x %d' % (sp['name'], w, h))
    return m


def encode(sp):
    """(kind, shifts, bytes a row, rows, x units, rows a y unit, [copies]),
    each copy a list of bytes, frame by frame and shift by shift."""
    m = check(sp)
    t = sp.get('transparent')                  # (an older file's)
    see = lambda c: c < 0 or (t is not None and c == t)
    w, h = sp['w'], sp['h']
    if m.kind == 'bitmap':
        ppb = m.ppb
        nsh = ppb if sp.get('align', 'pixel') == 'pixel' else 1
        wb = -(-w // ppb) + (1 if nsh > 1 else 0)
        plain = not any(see(c) for f in sp['frames'] for row in f for c in row) and nsh == 1 and w % ppb == 0
        copies = []
        for f in sp['frames']:
            for s in range(nsh):
                out = []
                for y in range(h):
                    mask, data = [0xFF] * wb, [0] * wb
                    for x in range(w):
                        c = f[y][x]
                        if see(c):
                            continue
                        px = s + x
                        sh = (ppb - 1 - px % ppb) * m.bpp
                        bits = ((1 << m.bpp) - 1) << sh
                        mask[px // ppb] &= ~bits & 0xFF
                        data[px // ppb] |= (c << sh) & bits
                    for j in range(wb):
                        out += [data[j]] if plain else [mask[j], data[j]]
                copies.append(out)
        return (1 if plain else 0, nsh, wb, h, 0, 1, copies)
    # semigraphics: cells; draw the blocks into a little page of their own
    cw, ch = CELL[m.name]
    mm = modes.get('SG4' if m.name == 'TEXT' else m.name)
    wb = w // cw
    if mm.name in ('SG4', 'SG6'):
        rows, ymul = h // ch, 1
    else:
        rows, ymul = h, ch                 # a byte row a block row; y in cells
    copies = []
    for f in sp['frames']:
        page = bytearray([0x80] * (rows * 32))
        shown = [[False] * wb for _ in range(rows)]   # a byte not wholly see-through
        for y in range(h):
            for x in range(w):
                c = f[y][x]
                off, _ = modes.sg_cell(mm, x, y)
                if not see(c):
                    shown[off // 32][off % 32] = True
                if c > 0 and not see(c):
                    modes.set_pixel(mm, page, x, y, c)
        out = []
        for r in range(rows):
            for j in range(wb):
                b = page[r * 32 + j]
                if not shown[r][j]:
                    out += [0xFF, 0]           # all see-through: the screen shows
                else:
                    out += [0, b]
        copies.append(out)
    return (0, 1, wb, rows, 1, ymul, copies)


def asm(sp, label):
    """The sprite as rt_sprite's record, in lwasm source."""
    kind, nsh, wb, rows, xu, ymul, copies = encode(sp)
    lines = ['%s fcb %d,%d,%d,%d,%d,%d,%d' % (label, kind, nsh, wb, rows, len(sp['frames']), xu, ymul)]
    lines.append('         fdb    ' + ','.join('%s_%d' % (label, i) for i in range(len(copies))))
    for i, c in enumerate(copies):
        lines.append('%s_%d' % (label, i))
        for k in range(0, len(c), 16):
            lines.append('         fcb    ' + ','.join('$%02X' % b for b in c[k:k + 16]))
    return '\n'.join(lines) + '\n', sum(len(c) for c in copies) + 7 + 2 * len(copies)
