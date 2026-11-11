"""The Full CoCo keyboard: one table, used by everything.

    build_pcb.py      places a switch and a diode per key and wires the matrix
    gen_keymatrix()   writes tools/pico/keymatrix.h, the Pico's scan table
    case/gen_case.py  cuts the keyboard opening (via board_geometry.json)

The layout is the CoCo 2's own, 53 keys, row for row as on the 64K CoCo 2
(the diagram in M. David Johnson's "CoCo Key Codes and VIDRAM", bds-soft.com):

      1 2 3 4 5 6 7 8 9 0 : - BREAK
     UP Q W E R T Y U I O P @ LEFT RIGHT
     DOWN A S D F G H J K L ; ENTER CLEAR
     SHIFT Z X C V B N M , . / SHIFT
                 SPACE

Each key is (legend, width in units, HID usage, HID modifier bit, CLEAR
combination).  The Pico turns the matrix into an ordinary USB boot report, so
a key is the HID usage of the PC key that does that job on the CoCo Nano (see
NAT1 in tools/pico/coco_kbd.c).  There are no F keys: the menu, volume and
folder shortcuts are CLEAR held down plus a key (COMBO, below), which the Pico
turns into the F-key the FPGA already understands.  Nothing on the FPGA side
changes, and a USB keyboard still works beside the built-in one.
"""
import os

U = 19.05                       # one key unit, mm

def K(legend, w, usage=0, mod=0):
    return (legend, w, usage, mod)

# Each row: (offset of its first key in units, keys)
ROWS = [
    (0.5, [K('1', 1, 0x1E), K('2', 1, 0x1F), K('3', 1, 0x20), K('4', 1, 0x21),
           K('5', 1, 0x22), K('6', 1, 0x23), K('7', 1, 0x24), K('8', 1, 0x25),
           K('9', 1, 0x26), K('0', 1, 0x27),
           K(':', 1, 0x34),               # ' on a PC is the CoCo's : key (NAT1)
           K('-', 1, 0x2D),
           K('BREAK', 1.5, 0x29)]),       # Esc
    (0.0, [K('UP', 1, 0x52),
           K('Q', 1, 0x14), K('W', 1, 0x1A), K('E', 1, 0x08), K('R', 1, 0x15),
           K('T', 1, 0x17), K('Y', 1, 0x1C), K('U', 1, 0x18), K('I', 1, 0x0C),
           K('O', 1, 0x12), K('P', 1, 0x13),
           K('@', 1, 0x35),               # ` on a PC is the CoCo's @ key
           K('LEFT', 1, 0x50), K('RIGHT', 1, 0x4F)]),
    (0.0, [K('DOWN', 1.25, 0x51),
           K('A', 1, 0x04), K('S', 1, 0x16), K('D', 1, 0x07), K('F', 1, 0x09),
           K('G', 1, 0x0A), K('H', 1, 0x0B), K('J', 1, 0x0D), K('K', 1, 0x0E),
           K('L', 1, 0x0F), K(';', 1, 0x33),
           K('ENTER', 1.75, 0x28),
           K('CLEAR', 1, 0x4A)]),         # Home
    (0.0, [K('SHIFT', 1.75, 0, 0x02),
           K('Z', 1, 0x1D), K('X', 1, 0x1B), K('C', 1, 0x06), K('V', 1, 0x19),
           K('B', 1, 0x05), K('N', 1, 0x11), K('M', 1, 0x10), K(',', 1, 0x36),
           K('.', 1, 0x37), K('/', 1, 0x38),
           K('SHIFT', 2.25, 0, 0x20)]),   # right shift: the same CoCo key
    (3.875, [K('SPACE', 6.25, 0x2C)]),
]
WIDTH_U = 14.0
NCOLS = 14
NROWS = len(ROWS)
for off, r in ROWS:
    assert off + sum(k[1] for k in r) <= WIDTH_U + 1e-9, r

CLEAR_USAGE = 0x4A
# CLEAR held down, then one of these: the Pico sends the PC key on the right
# instead of either key, which is what the FPGA's menu already answers to.
# CLEAR tapped on its own is still CLEAR, and CLEAR held on its own for 0.4 s
# goes to the CoCo as CLEAR (a game that reads it held still sees it).
COMBO = {
    'M':     (0x45, 'menu, open / close (F12)'),
    'C':     (0x3A, 'CARTS folder (F1)'),
    'D':     (0x3B, 'DISKS folder (F2)'),
    'T':     (0x3C, 'TAPES folder (F3)'),
    'S':     (0x3D, 'SETTINGS (F4)'),
    '0':     (0x42, 'mute / un-mute (F9)'),
    ':':     (0x43, 'volume down (F10)'),
    '-':     (0x44, 'volume up (F11)'),
    'UP':    (0x4B, 'menu: a page up (Page Up)'),
    'DOWN':  (0x4E, 'menu: a page down (Page Down)'),
    'R':     (0x3F, 'TAPES: rewind the tape (F6)'),
    'W':     (0x41, 'TAPES: wind past the last recording (F8)'),
}

def stab_span(w):
    """Half the distance between a PCB-mount stabiliser's wire holes."""
    if w >= 6: return 50.0          # 6.25u spacebar
    if w >= 2: return 11.938        # 2u, 2.25u, 2.75u
    return None

def keys():
    """Every key as a dict: row, legend, width, centre in units from the
    keyboard's top-left corner, usage, modifier, and its matrix column.

    Columns: each row's keys take distinct columns, in order, chosen to sit
    as close as possible under row 0's 14 key centres (a small dynamic
    programme), so a column wire jogs as little as it can between rows."""
    ref = []
    off, longest = max(ROWS, key=lambda r: len(r[1]))
    x = off
    for k in longest:
        ref.append(x + k[1] / 2); x += k[1]
    assert len(ref) == NCOLS
    out = []
    for r, (off, row) in enumerate(ROWS):
        cx = []; x = off
        for k in row:
            cx.append(x + k[1] / 2); x += k[1]
        n = len(row)
        # best[i][j]: keys 0..i-1 placed in columns < j
        INF = 1e9
        best = [[INF] * (NCOLS + 1) for _ in range(n + 1)]
        pick = [[None] * (NCOLS + 1) for _ in range(n + 1)]
        for j in range(NCOLS + 1): best[0][j] = 0.0
        for i in range(1, n + 1):
            for j in range(1, NCOLS + 1):
                # key i-1 not in column j-1
                best[i][j] = best[i][j - 1]; pick[i][j] = pick[i][j - 1]
                c = best[i - 1][j - 1] + abs(cx[i - 1] - ref[j - 1])
                if c < best[i][j]:
                    best[i][j] = c; pick[i][j] = (i, j)
        cols = [0] * n
        i, j = n, NCOLS
        while i > 0:
            ii, jj = pick[i][j]
            cols[ii - 1] = jj - 1
            i, j = ii - 1, jj - 1
        for k, c, col in zip(row, cx, cols):
            out.append(dict(row=r, legend=k[0], w=k[1], cx=c, cy=r + 0.5,
                            usage=k[2], mod=k[3], col=col,
                            combo=COMBO.get(k[0], (0, ''))[0]))
    seen = set()
    for k in out:
        assert (k['row'], k['col']) not in seen
        seen.add((k['row'], k['col']))
    return out

# Pico GPIOs.  GP0 is the UART to the FPGA.  Rows on the west header row
# (pins 2, 4-7), columns 0-6 on the same row (pins 9-12, 14-16) and columns
# 7-13 on the east row (pins 21, 22, 24-27, 29): each wire meets the Pico on
# the side it comes from.
ROW_GPIO = [1, 2, 3, 4, 5]
COL_GPIO = [6, 7, 8, 9, 10, 11, 12, 16, 17, 18, 19, 20, 21, 22]
PICO_PIN = {0: 1, 1: 2, 2: 4, 3: 5, 4: 6, 5: 7, 6: 9, 7: 10, 8: 11, 9: 12,
            10: 14, 11: 15, 12: 16, 13: 17, 14: 19, 15: 20,
            16: 21, 17: 22, 18: 24, 19: 25, 20: 26, 21: 27, 22: 29,
            26: 31, 27: 32, 28: 34}

def gen_keymatrix(path):
    ks = keys()
    usage = [[0] * NCOLS for _ in range(NROWS)]
    mod = [[0] * NCOLS for _ in range(NROWS)]
    name = [['' ] * NCOLS for _ in range(NROWS)]
    combo = [[0] * NCOLS for _ in range(NROWS)]
    for k in ks:
        usage[k['row']][k['col']] = k['usage']
        mod[k['row']][k['col']] = k['mod']
        name[k['row']][k['col']] = k['legend']
        combo[k['row']][k['col']] = k['combo']
    L = []
    L.append('// keymatrix.h -- GENERATED by hardware/fullcoco/layout.py; do not edit.')
    L.append('// The Full CoCo board\'s built-in mechanical keyboard: which Pico GPIO')
    L.append('// drives each row, which reads each column, and what each switch is, as')
    L.append('// the HID usage (or modifier bit) of the PC key that does that job.')
    L.append('#pragma once')
    L.append('#define KM_ROWS %d' % NROWS)
    L.append('#define KM_COLS %d' % NCOLS)
    L.append('static const uint8_t KM_ROW_GPIO[KM_ROWS] = {%s};' % ', '.join(map(str, ROW_GPIO)))
    L.append('static const uint8_t KM_COL_GPIO[KM_COLS] = {%s};' % ', '.join(map(str, COL_GPIO)))
    L.append('static const uint8_t KM_USAGE[KM_ROWS][KM_COLS] = {')
    for r in range(NROWS):
        L.append('    {%s},  // %s' % (', '.join('0x%02X' % u for u in usage[r]),
                                   ' '.join(n or '.' for n in name[r])))
    L.append('};')
    L.append('static const uint8_t KM_MOD[KM_ROWS][KM_COLS] = {')
    for r in range(NROWS):
        L.append('    {%s},' % ', '.join('0x%02X' % m for m in mod[r]))
    L.append('};')
    L.append('// CLEAR held + this key: send this usage instead (0 = an ordinary key)')
    L.append('#define KM_CLEAR_USAGE 0x%02X' % CLEAR_USAGE)
    L.append('static const uint8_t KM_COMBO[KM_ROWS][KM_COLS] = {')
    for r in range(NROWS):
        L.append('    {%s},' % ', '.join('0x%02X' % m for m in combo[r]))
    L.append('};')
    open(path, 'w').write('\n'.join(L) + '\n')

if __name__ == '__main__':
    for k in keys():
        print('%d %-6s w=%.2f cx=%6.3f col=%2d usage=%02X mod=%02X' %
              (k['row'], k['legend'], k['w'], k['cx'], k['col'], k['usage'], k['mod']))
    here = os.path.dirname(os.path.abspath(__file__))
    p = os.path.join(here, '..', '..', 'tools', 'pico', 'keymatrix.h')
    gen_keymatrix(p); print('wrote', os.path.normpath(p))

# --- the board, shared with the case -----------------------------------------
BOARD_W, BOARD_H = 286.0, 175.0
KX0 = (BOARD_W - WIDTH_U * U) / 2      # the keyboard's left edge
KY0 = 70.0                             # and its rear edge (board y)
# Rear edge, x of each thing's centre (board mm, from the left seen from the front)
REAR = dict(RESET=17.0, PICO=95.0, J3=131.0, J2=155.0, J1=181.0, U3=168.0,
            USBC=205.0, NANO=230.0)
# The SD card module at the rear-right corner, its card slot at the right edge.
# A common 6-pin SPI microSD module (GND VCC MISO MOSI SCK CS), 42 x 24 mm,
# header at one short end and the card socket at the other.
SD_MOD_L, SD_MOD_W = 42.0, 24.0        # length (x) and width (y), mm
SD_HDR_IN = 2.5                        # header pins in from the module's end
SD_Y = 14.0                            # the card's centre line (board y)
SD_MOD_Z = 11.0                        # board top to the module's underside
                                       # (8.5 mm female header + 2.5 mm spacer)
