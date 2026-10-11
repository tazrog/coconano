"""modes.py -- every MC6847/SAM screen mode a CoCo 2 game can use.

One table, used by the compiler (to set the mode and size the screen), the
sprite editor (which colours a mode allows, how its pixels are shaped), the
sprite encoder (how pixels become bytes) and the renderer the tests use to
look at a screen.  The colours are the CoCo2 Nano's own, from
coco2/src/video/mc6847.v, so what the editor shows is what the Nano shows.

Graphics modes (A/G=1) store pixels left to right from bit 7: one bit each
in the 2-colour modes, two bits each in the 4-colour ones.  The semigraphics
modes (A/G=0, a byte with bit 7 set) light 2 x 2 blocks of a character cell
(SG4) -- or, with the SAM's row counter stepping faster while the VDG still
counts its 12-line cells, 2 x 4, 2 x 6 and 2 x 12 (SG8, SG12, SG24): a byte
row then covers 3, 2 or 1 scan lines, and the VDG takes the top pair of
bits for the upper half of each cell and the bottom pair for the lower.
Every block in one byte shares its colour, bits 6-4.
"""

# --- the Nano's palette (mc6847.v) -------------------------------------------------------
GREEN, YELLOW, BLUE, RED = (0x07, 0xFF, 0x00), (0xFF, 0xFF, 0x00), (0x3B, 0x08, 0xFF), (0xCC, 0x00, 0x3B)
BUFF, CYAN, MAGENTA, ORANGE = (0xFF, 0xFF, 0xFF), (0x07, 0xE3, 0x99), (0xFF, 0x1C, 0xFF), (0xFF, 0x81, 0x00)
BLACK, DKGREEN, DKORANGE = (0, 0, 0), (0x00, 0x3F, 0x00), (0x91, 0x00, 0x00)
VDG8 = [GREEN, YELLOW, BLUE, RED, BUFF, CYAN, MAGENTA, ORANGE]
COLOUR_NAMES = {GREEN: 'green', YELLOW: 'yellow', BLUE: 'blue', RED: 'red', BUFF: 'buff',
                CYAN: 'cyan', MAGENTA: 'magenta', ORANGE: 'orange', BLACK: 'black',
                DKGREEN: 'dark green', DKORANGE: 'dark orange',
                (0x00, 0x80, 0xFF): 'artifact blue', (0xFF, 0x80, 0x00): 'artifact orange'}
# RG6 (PMODE 4) seen through NTSC artifacts: a pixel pair 00 black, 01 and 10
# the two artifact hues, 11 white.  Which hue is which depends on the
# machine's phase: A (the Nano's default) makes 01 blue, B makes it orange.
# These are the CoCo2 Nano's own colours: artifact_row() below is a copy of
# its filter (coco2/src/video/mc6847.v), and a solid field of each pair comes
# out of it as exactly these.
AZURE, ORANGE_A = (0x00, 0x80, 0xFF), (0xFF, 0x80, 0x00)
ARTIFACT_A = [BLACK, AZURE, ORANGE_A, BUFF]
ARTIFACT_B = [BLACK, ORANGE_A, AZURE, BUFF]
ARTIFACT = ARTIFACT_A


def artifact_row(bits, phase=0):
    """One scan line of RG6 dots (0/1, 256 of them) as the Nano's artifact
    filter shows it, phase 0 = A, 1 = B: a list of RGB.

    luma: the dot and its two neighbours, 1-2-1.  chroma: five dots,
    1-2-2-2-1 with alternating signs, its sign keyed to the dot's own parity
    (the subcarrier is fixed by burst, not by the window)."""
    n = len(bits)
    at = lambda i: bits[i] if 0 <= i < n else 0
    ytab = [0, 64, 128, 191, 255]
    out = []
    for x in range(n):
        d2, d1, on, p1, p2 = at(x - 2), at(x - 1), at(x), at(x + 1), at(x + 2)
        y = ytab[d1 + 2 * on + p1]
        t = (d2 + 2 * on + p2) - (2 * d1 + 2 * p1)
        flip = (x & 1) ^ (1 if phase == 0 else 0)
        a = -t if flip else t
        clamp = lambda v: 0 if v < 0 else 255 if v > 255 else v
        out.append((clamp(y - 32 * a), y, clamp(y + 32 * a)))
    return out


class Mode:
    def __init__(self, name, kind, w, h, bpp, bpr, rows, gm, ag, sam_v, dots, palettes, note=''):
        self.name = name
        self.kind = kind            # 'bitmap', 'sg' (semigraphics) or 'text'
        self.w, self.h = w, h       # in pixels, blocks or characters
        self.bpp = bpp              # bitmap: bits a pixel
        self.bpr = bpr              # bytes a row of memory
        self.rows = rows            # rows of memory
        self.gm, self.ag = gm, ag   # VDG: GM2-0 and A/G, as PIA1 $FF22 bits 6-4 and 7
        self.sam_v = sam_v          # SAM V2-V0
        self.dots = dots            # one pixel on the 256 x 192 screen: (across, down)
        self.palettes = palettes    # [CSS 0 colours, CSS 1 colours]: index = colour number
        self.note = note

    @property
    def page_bytes(self):
        return self.bpr * self.rows

    @property
    def ppb(self):                  # bitmap: pixels a byte
        return 8 // self.bpp

    def ff22(self, css):
        """The value for PIA1 $FF22's bits 7-3 (the rest kept as they are)."""
        return (self.ag << 7) | (self.gm << 4) | (css << 3)

    def colours(self, css):
        return self.palettes[css]


def _pal4():
    return [[GREEN, YELLOW, BLUE, RED], [BUFF, CYAN, MAGENTA, ORANGE]]


def _pal2():
    return [[BLACK, GREEN], [BLACK, BUFF]]


_SG9 = [BLACK] + VDG8               # colour 0 is a block that is off

MODES = {}
for m in [
    Mode('TEXT', 'text', 32, 16, 0, 32, 16, 0, 0, 0, (8, 12), [[DKGREEN, GREEN], [DKORANGE, ORANGE]],
         'Characters, 32 x 16.  Colour 1 is the text, 0 the background.'),
    Mode('SG4', 'sg', 64, 32, 0, 32, 16, 0, 0, 0, (4, 6), [_SG9, _SG9],
         'Semigraphics 4: 64 x 32 blocks, 2 x 2 to a byte, all four one colour.'),
    Mode('SG6', 'sg', 64, 48, 0, 32, 16, 1, 0, 0, (4, 4), [[BLACK, BLUE, RED], [BLACK, MAGENTA, ORANGE]],
         'Semigraphics 6: 64 x 48 blocks, 2 x 3 to a byte.  The CoCo wires the VDG\'s A/S to '
         'bit 7, which is also the top colour bit, so only two colours and black.  NOT on the '
         'CoCo2 Nano or a CoCo 2 with the MC6847T1 (it shows SG4 there).'),
    Mode('SG8', 'sg', 64, 64, 0, 32, 64, 0, 0, 2, (4, 3), [_SG9, _SG9],
         'Semigraphics 8: 64 x 64 blocks, 2 x 1 to a byte; 2 KB.'),
    Mode('SG12', 'sg', 64, 96, 0, 32, 96, 0, 0, 4, (4, 2), [_SG9, _SG9],
         'Semigraphics 12: 64 x 96 blocks, 2 x 1 to a byte; 3 KB.'),
    Mode('SG24', 'sg', 64, 192, 0, 32, 192, 0, 0, 6, (4, 1), [_SG9, _SG9],
         'Semigraphics 24: 64 x 192 blocks, 2 x 1 to a byte; 6 KB.'),
    Mode('CG1', 'bitmap', 64, 64, 2, 16, 64, 0, 1, 1, (4, 3), _pal4(), '64 x 64, 4 colours; 1 KB.'),
    Mode('RG1', 'bitmap', 128, 64, 1, 16, 64, 1, 1, 1, (2, 3), _pal2(), '128 x 64, 2 colours; 1 KB.'),
    Mode('CG2', 'bitmap', 128, 64, 2, 32, 64, 2, 1, 2, (2, 3), _pal4(), '128 x 64, 4 colours; 2 KB.'),
    Mode('RG2', 'bitmap', 128, 96, 1, 16, 96, 3, 1, 3, (2, 2), _pal2(), '128 x 96, 2 colours; 1.5 KB (PMODE 0).'),
    Mode('CG3', 'bitmap', 128, 96, 2, 32, 96, 4, 1, 4, (2, 2), _pal4(), '128 x 96, 4 colours; 3 KB (PMODE 1).'),
    Mode('RG3', 'bitmap', 128, 192, 1, 16, 192, 5, 1, 5, (2, 1), _pal2(), '128 x 192, 2 colours; 3 KB (PMODE 2).'),
    Mode('CG6', 'bitmap', 128, 192, 2, 32, 192, 6, 1, 6, (2, 1), _pal4(), '128 x 192, 4 colours; 6 KB (PMODE 3).'),
    Mode('RG6', 'bitmap', 256, 192, 1, 32, 192, 7, 1, 6, (1, 1), _pal2(), '256 x 192, 2 colours; 6 KB (PMODE 4).'),
    Mode('RG6A', 'bitmap', 128, 192, 2, 32, 192, 7, 1, 6, (2, 1), [ARTIFACT_A, ARTIFACT_B],
         'PMODE 4 in artifact colours: RG6 seen as 128 x 192 in black, blue, orange and white, as a '
         'television (and the Nano, with artifact colours on) shows it.  Colour set 1 (MODE RG6A '
         'sets it).  The two hues swap on a machine of the other phase: ARTIFACT 1 swaps them back.  '
         'Edges between colours show the in-between shades a television makes.'),
]:
    MODES[m.name] = m

ALIASES = {'PMODE0': 'RG2', 'PMODE1': 'CG3', 'PMODE2': 'RG3', 'PMODE3': 'CG6', 'PMODE4': 'RG6',
           'PMODE4A': 'RG6A', 'SG4TEXT': 'SG4', 'ALPHA': 'TEXT'}
PMODE = {'RG2': 0, 'CG3': 1, 'RG3': 2, 'CG6': 3, 'RG6': 4, 'RG6A': 4}


def label(name):
    """A mode's name as the menus show it: with its PMODE, if it has one."""
    m = MODES[name]
    p = PMODE.get(name)
    extra = ' (PMODE %d%s)' % (p, ', artifact colours' if name == 'RG6A' else '') if p is not None else ''
    kind = {'text': 'text', 'sg': 'blocks'}.get(m.kind, '%d colours' % len(m.colours(0)))
    return '%s%s — %d × %d, %s' % (name, extra, m.w, m.h, kind)


def set_names(name):
    """What the colour-set choice means for a mode."""
    if name == 'RG6A':
        return ['phase A (1 blue, 2 orange)', 'phase B (1 orange, 2 blue)']
    return ['colour set 0', 'colour set 1']


def get(name):
    n = name.upper()
    return MODES[ALIASES.get(n, n)]


# --- pixels <-> screen bytes (one page) -----------------------------------------------------
def sg_cell(mode, bx, by):
    """Semigraphics: (byte offset, bit) for block (bx, by)."""
    if mode.name == 'SG6':
        col, row = bx >> 1, by // 3
        return row * 32 + col, 5 - ((by % 3) * 2 + (bx & 1))
    if mode.name == 'SG4':
        row, half = by >> 1, by & 1
    else:                                   # SG8/12/24: a byte row a block row
        per = {'SG8': 4, 'SG12': 6, 'SG24': 12}[mode.name]
        row, half = by, 1 if (by % per) >= per // 2 else 0
    return row * 32 + (bx >> 1), 3 - (half * 2 + (bx & 1))


def set_pixel(mode, page, x, y, c):
    """Set pixel/block (x, y) of a page (a bytearray) to colour c, as the
    hardware would: a semigraphics block takes its whole byte's colour."""
    if mode.kind == 'bitmap':
        off = y * mode.bpr + x // mode.ppb
        sh = (mode.ppb - 1 - x % mode.ppb) * mode.bpp
        m = ((1 << mode.bpp) - 1) << sh
        page[off] = (page[off] & ~m) | ((c << sh) & m)
    elif mode.kind == 'sg':
        off, bit = sg_cell(mode, x, y)
        b = page[off] if page[off] & 0x80 else 0x80
        if c == 0:
            b &= ~(1 << bit)
        elif mode.name == 'SG6':             # bit 7 always (A/S); bit 6 the colour
            b = 0xC0 if c == 2 else 0x80
            b |= (page[off] & 0x3F if page[off] & 0x80 else 0) | (1 << bit)
        else:
            b = 0x80 | ((c - 1) & 7) << 4 | (b & 0x0F) | (1 << bit)
        page[off] = b & 0xFF


def get_pixel(mode, page, x, y):
    if mode.kind == 'bitmap':
        b = page[y * mode.bpr + x // mode.ppb]
        return (b >> ((mode.ppb - 1 - x % mode.ppb) * mode.bpp)) & ((1 << mode.bpp) - 1)
    if mode.kind == 'sg':
        off, bit = sg_cell(mode, x, y)
        b = page[off]
        if not b & 0x80 or not b & (1 << bit):
            return 0
        return 1 + ((b >> 6) & 1 if mode.name == 'SG6' else (b >> 4) & 7)
    return 0


def render(mode, page, css=0):
    """The page as the VDG would draw it: rows of RGB tuples, 256 x 192 (text:
    its character cells as solid blocks of their colour, which is enough to
    test with).  RG6A: through the artifact filter, css the phase."""
    pal = mode.colours(css)
    if mode.name == 'RG6A':
        return [artifact_row([(page[y * 32 + x // 8] >> (7 - x % 8)) & 1 for x in range(256)], css)
                for y in range(192)]
    out = []
    for vy in range(192):
        row = []
        for vx in range(256):
            if mode.kind == 'text':
                b = page[(vy // 12) * 32 + vx // 8]
                row.append(pal[1] if b & 0x80 == 0 else pal[0])
                continue
            x, y = vx // mode.dots[0], vy // mode.dots[1]
            row.append(pal[get_pixel(mode, page, x, y)])
        out.append(row)
    return out
